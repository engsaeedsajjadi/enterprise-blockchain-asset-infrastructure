// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import { IERC20 } from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import { IERC20Metadata } from "@openzeppelin/contracts/token/ERC20/extensions/IERC20Metadata.sol";
import { SafeERC20 } from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {
    IPancakeV2Factory,
    IPancakeV2Pair,
    IPancakeV2Router
} from "../contracts/interfaces/IPancakeV2.sol";
import { BscAddresses } from "../contracts/libraries/BscAddresses.sol";
import { SafeV141 } from "../contracts/libraries/SafeV141.sol";
import { LiquidityLock } from "../contracts/locks/LiquidityLock.sol";
import { ReserveVault } from "../contracts/locks/ReserveVault.sol";
import { FixedSupplyToken } from "../contracts/token/FixedSupplyToken.sol";
import { CheatAddresses, Cheats, Console, ForgeContext } from "./utils/Cheats.sol";
import { DeployConfig } from "./utils/DeployConfig.sol";
import { SafeChecks } from "./utils/SafeChecks.sol";

/// @notice Deploys the token, its PancakeSwap V2 pool, the 12-month liquidity lock and the
///         locked reserve, in one run, after the treasury Safe exists.
/// @dev Sequence (all from the deployer, who ends holding none of the new token and no LP):
///        1. testnet without a configured reserve asset: deploy "Test USD (testnet only)";
///        2. token: the liquidity allocation to the deployer, the rest to the treasury Safe;
///        3. create the TOKEN/RESERVE pair (refuses a pair that already has liquidity);
///        4. LiquidityLock for the pair's LP token, beneficiary the treasury Safe;
///        5. addLiquidity with `to` = the lock, so LP tokens are minted straight into it;
///        6. ReserveVault, then deposit the reserve into it.
///      Settings come from config/bsc-testnet.json or config/bsc-mainnet.json; the treasury
///      Safe from deployments/<chainId>/safe-treasury.json (or TREASURY_SAFE). The signer is
///      chosen on the command line (--account, --ledger, --trezor, or --private-key locally).
contract DeploySystem {
    using SafeERC20 for IERC20;

    Cheats private constant vm = CheatAddresses.VM;

    uint256 private constant TEST_STABLECOIN_SUPPLY = 1_000_000 ether;

    error InvalidAllocation(uint256 liquidityTokens, uint256 totalSupply);
    error ZeroAmount(string field);
    error DepositBelowMinimum(uint256 deposit, uint256 minimum);
    error ReserveAssetRequired();
    error UnexpectedReserveAsset(address asset);
    error UnsupportedDecimals(uint8 decimals);
    error UnexpectedRouter(address router, address expected);
    error UnexpectedFactory(address factory, address expected);
    error PoolAlreadyHasLiquidity(address pair);
    error PostCheckFailed(string check);

    struct Config {
        string name;
        string symbol;
        uint256 totalSupply;
        address treasury;
        address reserveAsset;
        uint256 reserveMinimumUnits;
        uint256 reserveDepositUnits;
        uint256 reserveLockDays;
        uint256 liquidityTokenAmount;
        uint256 liquidityReserveUnits;
        uint256 liquidityLockDays;
        address router;
    }

    struct Deployment {
        FixedSupplyToken token;
        IERC20Metadata reserveAsset;
        bool testReserveAsset;
        address factory;
        address pair;
        LiquidityLock liquidityLock;
        ReserveVault reserveVault;
        uint256 lpLocked;
        uint256 reserveDeposit;
        uint256 liquidityReserveAmount;
    }

    function run() external returns (Deployment memory deployment) {
        Config memory config = readConfig();
        deployment = deploy(config, msg.sender);
        if (vm.isContext(ForgeContext.SCRIPT_BROADCAST) || vm.isContext(ForgeContext.SCRIPT_RESUME))
        {
            _writeManifest(config, deployment);
        }
    }

    function readConfig() public view returns (Config memory config) {
        DeployConfig.TokenParams memory tokenParams = DeployConfig.token();
        DeployConfig.SystemParams memory sys = DeployConfig.system();
        config.name = tokenParams.name;
        config.symbol = tokenParams.symbol;
        config.totalSupply = tokenParams.totalSupply;
        config.treasury = DeployConfig.deployedAddress("TREASURY_SAFE", "safe-treasury", ".address");
        config.reserveAsset = sys.reserveAsset;
        config.reserveMinimumUnits = sys.reserveMinimumUnits;
        config.reserveDepositUnits = sys.reserveDepositUnits;
        config.reserveLockDays = sys.reserveLockDays;
        config.liquidityTokenAmount = sys.liquidityTokenAmount;
        config.liquidityReserveUnits = sys.liquidityReserveUnits;
        config.liquidityLockDays = sys.liquidityLockDays;
        config.router = BscAddresses.pancakeRouter();
    }

    /// @notice Validates, deploys and re-checks. Separate from run() so tests pass configuration
    ///         and the deployer directly instead of through environment variables.
    function deploy(Config memory config, address deployer) public returns (Deployment memory d) {
        _validate(config);

        vm.startBroadcast(deployer);
        d.reserveAsset = _reserveAsset(config, deployer);
        d.testReserveAsset = config.reserveAsset == address(0);
        uint256 unit = 10 ** uint256(d.reserveAsset.decimals());
        d.reserveDeposit = config.reserveDepositUnits * unit;
        d.liquidityReserveAmount = config.liquidityReserveUnits * unit;

        d.token = _deployToken(config, deployer);
        d.factory = IPancakeV2Router(config.router).factory();
        d.pair = _createPair(d.factory, address(d.token), address(d.reserveAsset));
        d.liquidityLock = new LiquidityLock(
            IERC20(d.pair), config.treasury, _releaseTime(config.liquidityLockDays)
        );
        _addLiquidity(config, d);

        d.reserveVault = new ReserveVault(
            IERC20(address(d.reserveAsset)),
            IERC20Metadata(address(d.token)),
            config.reserveMinimumUnits * unit,
            config.treasury,
            _releaseTime(config.reserveLockDays)
        );
        IERC20(address(d.reserveAsset)).safeTransfer(address(d.reserveVault), d.reserveDeposit);
        vm.stopBroadcast();

        _postCheck(config, d, deployer);
        Console.log("Token:", address(d.token));
        Console.log("Pair:", d.pair);
        Console.log("LiquidityLock:", address(d.liquidityLock));
        Console.log("ReserveVault:", address(d.reserveVault));
        Console.log("Reserve asset:", address(d.reserveAsset));
    }

    // ---------------------------------------------------------------- steps

    function _validate(Config memory config) private view {
        DeployConfig.requireDeployableChain();
        SafeChecks.checkInfrastructure();
        SafeChecks.checkSafe(config.treasury, SafeV141.MIN_THRESHOLD);

        if (config.liquidityTokenAmount == 0 || config.liquidityTokenAmount >= config.totalSupply) {
            revert InvalidAllocation(config.liquidityTokenAmount, config.totalSupply);
        }
        if (config.liquidityReserveUnits == 0) revert ZeroAmount("liquidity reserve amount");
        if (config.reserveMinimumUnits == 0) revert ZeroAmount("minimum reserve");
        if (config.reserveDepositUnits < config.reserveMinimumUnits) {
            revert DepositBelowMinimum(config.reserveDepositUnits, config.reserveMinimumUnits);
        }

        if (block.chainid == BscAddresses.MAINNET) {
            if (config.reserveAsset != BscAddresses.USDT_MAINNET) {
                revert UnexpectedReserveAsset(config.reserveAsset);
            }
        }
        if (block.chainid == BscAddresses.MAINNET || block.chainid == BscAddresses.TESTNET) {
            address expectedRouter = BscAddresses.pancakeRouter();
            if (config.router != expectedRouter) {
                revert UnexpectedRouter(config.router, expectedRouter);
            }
            address factory = IPancakeV2Router(config.router).factory();
            address expectedFactory = BscAddresses.pancakeFactory();
            if (factory != expectedFactory) revert UnexpectedFactory(factory, expectedFactory);
        }
    }

    function _reserveAsset(Config memory config, address deployer)
        private
        returns (IERC20Metadata asset)
    {
        if (config.reserveAsset != address(0)) {
            asset = IERC20Metadata(config.reserveAsset);
        } else {
            if (block.chainid != BscAddresses.TESTNET) revert ReserveAssetRequired();
            address[] memory to = new address[](1);
            to[0] = deployer;
            uint256[] memory amount = new uint256[](1);
            amount[0] = TEST_STABLECOIN_SUPPLY;
            asset = IERC20Metadata(
                address(new FixedSupplyToken("Test USD (testnet only)", "tUSD", to, amount))
            );
        }
        uint8 decimals = asset.decimals();
        if (decimals > 18) revert UnsupportedDecimals(decimals);
    }

    function _deployToken(Config memory config, address deployer)
        private
        returns (FixedSupplyToken)
    {
        address[] memory recipients = new address[](2);
        recipients[0] = config.treasury;
        recipients[1] = deployer;
        uint256[] memory amounts = new uint256[](2);
        amounts[0] = config.totalSupply - config.liquidityTokenAmount;
        amounts[1] = config.liquidityTokenAmount;
        return new FixedSupplyToken(config.name, config.symbol, recipients, amounts);
    }

    /// @dev A pair that already has liquidity would let someone else set the starting price, so
    ///      the script refuses it. An empty pair created by anyone else is fine to reuse.
    function _createPair(address factory, address token, address asset)
        private
        returns (address pair)
    {
        pair = IPancakeV2Factory(factory).getPair(token, asset);
        if (pair == address(0)) {
            pair = IPancakeV2Factory(factory).createPair(token, asset);
        } else if (IPancakeV2Pair(pair).totalSupply() != 0) {
            revert PoolAlreadyHasLiquidity(pair);
        }
    }

    function _addLiquidity(Config memory config, Deployment memory d) private {
        IERC20(address(d.token)).forceApprove(config.router, config.liquidityTokenAmount);
        IERC20(address(d.reserveAsset)).forceApprove(config.router, d.liquidityReserveAmount);
        (,, d.lpLocked) = IPancakeV2Router(config.router)
            .addLiquidity(
                address(d.token),
                address(d.reserveAsset),
                config.liquidityTokenAmount,
                d.liquidityReserveAmount,
                config.liquidityTokenAmount,
                d.liquidityReserveAmount,
                address(d.liquidityLock),
                block.timestamp + 15 minutes
            );
    }

    function _postCheck(Config memory config, Deployment memory d, address deployer) private view {
        if (d.token.totalSupply() != config.totalSupply) revert PostCheckFailed("total supply");
        if (d.token.balanceOf(deployer) != 0) revert PostCheckFailed("deployer keeps tokens");
        if (IPancakeV2Pair(d.pair).balanceOf(deployer) != 0) revert PostCheckFailed("deployer LP");

        uint256 lpSupply = IPancakeV2Pair(d.pair).totalSupply();
        if (d.liquidityLock.lockedBalance() != lpSupply - BscAddresses.MINIMUM_LIQUIDITY) {
            revert PostCheckFailed("LP not fully locked");
        }
        if (!d.reserveVault.meetsMinimumReserve()) revert PostCheckFailed("reserve below minimum");
        if (d.reserveVault.reserveBalance() != d.reserveDeposit) revert PostCheckFailed("reserve");
    }

    function _releaseTime(uint256 lockDays) private view returns (uint64) {
        if (lockDays == 0) revert ZeroAmount("lock days");
        return uint64(block.timestamp + lockDays * 1 days);
    }

    // ---------------------------------------------------------------- manifest

    function _writeManifest(Config memory config, Deployment memory d) private {
        vm.createDir(DeployConfig.manifestDir(), true);
        string memory key = "system";
        vm.serializeString(key, "kind", "system");
        vm.serializeUint(key, "chainId", block.chainid);
        vm.serializeAddress(key, "treasury", config.treasury);
        vm.serializeAddress(key, "token", address(d.token));
        vm.serializeString(key, "name", config.name);
        vm.serializeString(key, "symbol", config.symbol);
        vm.serializeUint(key, "totalSupply", config.totalSupply);
        vm.serializeAddress(key, "reserveAsset", address(d.reserveAsset));
        vm.serializeString(key, "testReserveAsset", d.testReserveAsset ? "true" : "false");
        vm.serializeAddress(key, "router", config.router);
        vm.serializeAddress(key, "factory", d.factory);
        vm.serializeAddress(key, "pair", d.pair);
        vm.serializeAddress(key, "liquidityLock", address(d.liquidityLock));
        vm.serializeUint(key, "liquidityTokenAmount", config.liquidityTokenAmount);
        vm.serializeUint(key, "liquidityReserveAmount", d.liquidityReserveAmount);
        vm.serializeUint(key, "lpLocked", d.lpLocked);
        vm.serializeUint(key, "liquidityReleaseTime", d.liquidityLock.releaseTime());
        vm.serializeAddress(key, "reserveVault", address(d.reserveVault));
        vm.serializeUint(key, "reserveMinimum", d.reserveVault.minimumReserve());
        vm.serializeUint(key, "reserveDeposit", d.reserveDeposit);
        vm.serializeUint(key, "reserveReleaseTime", d.reserveVault.releaseTime());
        vm.serializeString(
            key, "transactions", "see broadcast/DeploySystem.s.sol/<chainId>/run-latest.json"
        );
        string memory json = vm.serializeUint(key, "recordedAtUnixMs", vm.unixTime());
        vm.writeJson(json, DeployConfig.manifestPath("system"));
    }
}
