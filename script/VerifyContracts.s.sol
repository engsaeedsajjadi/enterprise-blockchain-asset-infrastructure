// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import { IPancakeV2Factory, IPancakeV2Pair } from "../contracts/interfaces/IPancakeV2.sol";
import { BscAddresses } from "../contracts/libraries/BscAddresses.sol";
import { LiquidityLock } from "../contracts/locks/LiquidityLock.sol";
import { ReserveVault } from "../contracts/locks/ReserveVault.sol";
import { FixedSupplyToken } from "../contracts/token/FixedSupplyToken.sol";
import { CheatAddresses, Cheats, Console } from "./utils/Cheats.sol";
import { DeployConfig } from "./utils/DeployConfig.sol";
import { SafeChecks } from "./utils/SafeChecks.sol";

/// @notice Read-only verification of a deployed system against the configuration.
/// @dev Sends no transactions. Reverts at the first failed check; success means all passed.
///      Addresses default to deployments/<chainId>/{safe-treasury,system}.json and expected
///      values to the chain's config file. This is on-chain evidence, not an audit and not
///      explorer source verification (see DEPLOYMENT.md).
contract VerifyContracts {
    Cheats private constant vm = CheatAddresses.VM;

    error NoCode(string what, address target);
    error TokenCodeMismatch(bytes32 expected, bytes32 actual);
    error MetadataMismatch(string field);
    error SupplyMismatch(uint256 expected, uint256 actual);
    error WrongReserveAsset(address asset);
    error PairMismatch(address expected, address actual);
    error PairTokensMismatch();
    error LockMismatch(string what);
    error LiquidityUnlocked(uint256 releaseTime);
    error NoLockedLiquidity();
    error ReserveUnlocked(uint256 releaseTime);
    error ReserveBelowMinimum(uint256 reserve, uint256 minimum);
    error OwnerCountMismatch(uint256 expected, uint256 actual);

    struct Config {
        address treasury;
        FixedSupplyToken token;
        address reserveAsset;
        address factory;
        address pair;
        LiquidityLock liquidityLock;
        ReserveVault reserveVault;
        string expectedName;
        string expectedSymbol;
        uint256 expectedSupply;
        uint256 minThreshold;
        uint256 expectedOwnerCount;
    }

    struct Report {
        uint256 totalSupply;
        uint256 treasuryTokens;
        uint256 treasuryThreshold;
        uint256 treasuryOwners;
        uint256 reserve;
        uint256 reserveMinimum;
        uint256 backingPerToken;
        uint256 reserveReleaseTime;
        uint256 poolToken;
        uint256 poolReserveAsset;
        uint256 lockedLpShareBps;
        uint256 liquidityReleaseTime;
    }

    function run() external view returns (Report memory report) {
        report = verify(readConfig());
        Console.log("All verification checks passed.");
        Console.log("Total supply (base units):", report.totalSupply);
        Console.log("Treasury token balance:", report.treasuryTokens);
        Console.log("Treasury threshold:", report.treasuryThreshold);
        Console.log("Treasury owners:", report.treasuryOwners);
        Console.log("Locked reserve (base units):", report.reserve);
        Console.log("Declared minimum reserve:", report.reserveMinimum);
        Console.log("Backing per whole token (reserve base units):", report.backingPerToken);
        Console.log("Reserve unlocks at (unix):", report.reserveReleaseTime);
        Console.log("Pool token reserve:", report.poolToken);
        Console.log("Pool reserve-asset reserve:", report.poolReserveAsset);
        Console.log("LP locked (basis points of LP supply):", report.lockedLpShareBps);
        Console.log("Liquidity unlocks at (unix):", report.liquidityReleaseTime);
    }

    function readConfig() public view returns (Config memory config) {
        string memory system = DeployConfig.readManifest("system");
        config.treasury = DeployConfig.deployedAddress("TREASURY_SAFE", "safe-treasury", ".address");
        config.token = FixedSupplyToken(vm.parseJsonAddress(system, ".token"));
        config.reserveAsset = vm.parseJsonAddress(system, ".reserveAsset");
        config.factory = vm.parseJsonAddress(system, ".factory");
        config.pair = vm.parseJsonAddress(system, ".pair");
        config.liquidityLock = LiquidityLock(vm.parseJsonAddress(system, ".liquidityLock"));
        config.reserveVault = ReserveVault(vm.parseJsonAddress(system, ".reserveVault"));

        DeployConfig.TokenParams memory expected = DeployConfig.token();
        config.expectedName = expected.name;
        config.expectedSymbol = expected.symbol;
        config.expectedSupply = expected.totalSupply;
        config.minThreshold = DeployConfig.configuredThreshold();
        config.expectedOwnerCount = 0; // owners may differ per run; count checked when > 0
    }

    function verify(Config memory config) public view returns (Report memory report) {
        _checkToken(config, report);
        _checkTreasury(config, report);
        _checkPool(config, report);
        _checkLiquidityLock(config, report);
        _checkReserve(config, report);
    }

    function _checkToken(Config memory config, Report memory report) private view {
        FixedSupplyToken token = config.token;
        if (address(token).code.length == 0) revert NoCode("token", address(token));
        // FixedSupplyToken has no immutables, so every deployment has identical runtime code:
        // a match proves there is no extra function (no mint, fee, pause or owner).
        bytes32 expectedCode = keccak256(type(FixedSupplyToken).runtimeCode);
        if (address(token).codehash != expectedCode) {
            revert TokenCodeMismatch(expectedCode, address(token).codehash);
        }
        if (keccak256(bytes(token.name())) != keccak256(bytes(config.expectedName))) {
            revert MetadataMismatch("name");
        }
        if (keccak256(bytes(token.symbol())) != keccak256(bytes(config.expectedSymbol))) {
            revert MetadataMismatch("symbol");
        }
        if (token.decimals() != 18) revert MetadataMismatch("decimals");
        report.totalSupply = token.totalSupply();
        if (report.totalSupply != config.expectedSupply || report.totalSupply > token.MAX_SUPPLY())
        {
            revert SupplyMismatch(config.expectedSupply, report.totalSupply);
        }
        report.treasuryTokens = token.balanceOf(config.treasury);

        if (
            block.chainid == BscAddresses.MAINNET
                && config.reserveAsset != BscAddresses.USDT_MAINNET
        ) {
            revert WrongReserveAsset(config.reserveAsset);
        }
    }

    function _checkTreasury(Config memory config, Report memory report) private view {
        SafeChecks.checkInfrastructure();
        SafeChecks.SafeState memory state =
            SafeChecks.checkSafe(config.treasury, config.minThreshold);
        report.treasuryThreshold = state.threshold;
        report.treasuryOwners = state.owners.length;
        if (config.expectedOwnerCount != 0 && state.owners.length != config.expectedOwnerCount) {
            revert OwnerCountMismatch(config.expectedOwnerCount, state.owners.length);
        }
    }

    function _checkPool(Config memory config, Report memory report) private view {
        if (block.chainid == BscAddresses.MAINNET || block.chainid == BscAddresses.TESTNET) {
            if (config.factory != BscAddresses.pancakeFactory()) {
                revert PairMismatch(BscAddresses.pancakeFactory(), config.factory);
            }
        }
        address registered =
            IPancakeV2Factory(config.factory).getPair(address(config.token), config.reserveAsset);
        if (registered != config.pair) revert PairMismatch(registered, config.pair);

        IPancakeV2Pair pair = IPancakeV2Pair(config.pair);
        (uint112 r0, uint112 r1,) = pair.getReserves();
        if (pair.token0() == address(config.token) && pair.token1() == config.reserveAsset) {
            (report.poolToken, report.poolReserveAsset) = (r0, r1);
        } else if (pair.token1() == address(config.token) && pair.token0() == config.reserveAsset) {
            (report.poolToken, report.poolReserveAsset) = (r1, r0);
        } else {
            revert PairTokensMismatch();
        }
    }

    function _checkLiquidityLock(Config memory config, Report memory report) private view {
        LiquidityLock lock = config.liquidityLock;
        if (address(lock).code.length == 0) revert NoCode("liquidity lock", address(lock));
        if (address(lock.lockedToken()) != config.pair) revert LockMismatch("LP token");
        if (lock.beneficiary() != config.treasury) revert LockMismatch("liquidity beneficiary");
        report.liquidityReleaseTime = lock.releaseTime();
        if (lock.isReleasable()) revert LiquidityUnlocked(report.liquidityReleaseTime);

        uint256 locked = lock.lockedBalance();
        if (locked == 0) revert NoLockedLiquidity();
        report.lockedLpShareBps = (locked * 10_000) / IPancakeV2Pair(config.pair).totalSupply();
    }

    function _checkReserve(Config memory config, Report memory report) private view {
        ReserveVault vault = config.reserveVault;
        if (address(vault).code.length == 0) revert NoCode("reserve vault", address(vault));
        if (address(vault.lockedToken()) != config.reserveAsset) {
            revert LockMismatch("reserve asset");
        }
        if (address(vault.backedToken()) != address(config.token)) {
            revert LockMismatch("backed token");
        }
        if (vault.beneficiary() != config.treasury) revert LockMismatch("reserve beneficiary");
        report.reserveReleaseTime = vault.releaseTime();
        if (vault.isReleasable()) revert ReserveUnlocked(report.reserveReleaseTime);

        report.reserve = vault.reserveBalance();
        report.reserveMinimum = vault.minimumReserve();
        if (!vault.meetsMinimumReserve()) {
            revert ReserveBelowMinimum(report.reserve, report.reserveMinimum);
        }
        report.backingPerToken = vault.backingPerToken();
    }
}
