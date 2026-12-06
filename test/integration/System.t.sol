// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import { IERC20 } from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import { IPancakeV2Pair, IPancakeV2Router } from "../../contracts/interfaces/IPancakeV2.sol";
import { BscAddresses } from "../../contracts/libraries/BscAddresses.sol";
import { TimeLockedVault } from "../../contracts/locks/TimeLockedVault.sol";
import { FixedSupplyToken } from "../../contracts/token/FixedSupplyToken.sol";
import { DeploySystem } from "../../script/DeploySystem.s.sol";
import { DeployTreasury } from "../../script/DeployTreasury.s.sol";
import { VerifyContracts } from "../../script/VerifyContracts.s.sol";
import { ChainFixtures } from "../utils/ChainFixtures.sol";

/// @notice End-to-end system on official Safe bytecode and a real V2 AMM at the PancakeSwap
///         testnet addresses: fixed-supply token, DOLR/USD pool, 12-month LP lock, locked reserve.
contract SystemTest is ChainFixtures {
    uint256 private constant START = 1_800_000_000;
    uint256 private constant SUPPLY = 10_000_000_000 ether;
    uint256 private constant POOL_TOKENS = 2_000_000_000 ether;
    uint256 private constant POOL_USD = 100 ether;
    uint256 private constant RESERVE = 500 ether;
    address private constant DEPLOYER = address(0xDE91);
    address private constant TRADER = address(0x7EAD);

    DeploySystem private systemDeployer;
    VerifyContracts private verifier;
    address private treasury;
    DeploySystem.Deployment private d;

    function setUp() public {
        vm.warp(START);
        _installChain();
        _makeOwners(5);

        DeployTreasury.Config memory safeConfig;
        safeConfig.label = "treasury";
        safeConfig.owners = owners;
        safeConfig.threshold = 3;
        safeConfig.saltNonce = 1;
        treasury = new DeployTreasury().deploy(safeConfig);

        systemDeployer = new DeploySystem();
        verifier = new VerifyContracts();
        d = systemDeployer.deploy(_config(), DEPLOYER);
    }

    // ---------------------------------------------------------------- deployed state

    function testTokenIsFixedAndDistributed() public view {
        _eq(d.token.totalSupply(), SUPPLY);
        _eq(d.token.balanceOf(treasury), SUPPLY - POOL_TOKENS);
        _eq(d.token.balanceOf(DEPLOYER), 0);
        _true(d.testReserveAsset);
    }

    function testPoolHoldsConfiguredLiquidity() public view {
        (uint256 tokenReserve, uint256 usdReserve) = _poolReserves();
        _eq(tokenReserve, POOL_TOKENS);
        _eq(usdReserve, POOL_USD);
    }

    function testAllLiquidityIsLockedAndNobodyHoldsLp() public view {
        IPancakeV2Pair pair = IPancakeV2Pair(d.pair);
        _eq(d.liquidityLock.lockedBalance(), pair.totalSupply() - BscAddresses.MINIMUM_LIQUIDITY);
        _eq(pair.balanceOf(address(0)), BscAddresses.MINIMUM_LIQUIDITY);
        _eq(pair.balanceOf(DEPLOYER), 0);
        _eq(pair.balanceOf(treasury), 0);
        _eq(d.liquidityLock.releaseTime(), START + 365 days);
        _eq(d.liquidityLock.beneficiary(), treasury);
    }

    function testReserveIsLockedAndReported() public view {
        (
            uint256 reserve,
            uint256 minimum,
            bool meets,
            uint256 supply,
            uint256 perToken,
            uint64 unlocks
        ) = d.reserveVault.report();
        _eq(reserve, RESERVE);
        _eq(minimum, RESERVE);
        _true(meets);
        _eq(supply, SUPPLY);
        _eq(perToken, 5e10); // 500 / 10,000,000,000 = 0.00000005 per token
        _eq(unlocks, START + 365 days);
    }

    // ---------------------------------------------------------------- liquidity cannot leave

    function testLiquidityCannotBeReleasedForTwelveMonths() public {
        vm.warp(START + 365 days - 1);
        vm.expectRevert(
            abi.encodeWithSelector(
                TimeLockedVault.StillLocked.selector, START + 365 days - 1, START + 365 days
            )
        );
        d.liquidityLock.release();
    }

    function testNobodyCanRemoveLiquidityThroughRouter() public {
        vm.prank(DEPLOYER);
        vm.expectRevert();
        IPancakeV2Router(BscAddresses.PANCAKE_V2_ROUTER_TESTNET)
            .removeLiquidity(
                address(d.token), address(d.reserveAsset), 1, 0, 0, DEPLOYER, block.timestamp
            );
    }

    function testAfterTwelveMonthsLpGoesOnlyToTreasury() public {
        uint256 locked = d.liquidityLock.lockedBalance();
        vm.warp(START + 365 days);
        vm.prank(TRADER);
        d.liquidityLock.release();
        _eq(IPancakeV2Pair(d.pair).balanceOf(treasury), locked);
        _eq(IPancakeV2Pair(d.pair).balanceOf(TRADER), 0);
    }

    function testReserveCannotBeWithdrawnEarly() public {
        vm.warp(START + 364 days);
        vm.expectRevert();
        d.reserveVault.release();
        _eq(d.reserveVault.reserveBalance(), RESERVE);
    }

    // ---------------------------------------------------------------- trading and treasury

    function testTradingWorksWithNoTokenFee() public {
        _true(IERC20(address(d.reserveAsset)).balanceOf(DEPLOYER) > 1 ether);
        vm.prank(DEPLOYER);
        IERC20(address(d.reserveAsset)).transfer(TRADER, 1 ether);

        vm.prank(TRADER);
        IERC20(address(d.reserveAsset)).approve(BscAddresses.PANCAKE_V2_ROUTER_TESTNET, 1 ether);
        address[] memory path = new address[](2);
        path[0] = address(d.reserveAsset);
        path[1] = address(d.token);
        vm.prank(TRADER);
        uint256[] memory out = IPancakeV2Router(BscAddresses.PANCAKE_V2_ROUTER_TESTNET)
            .swapExactTokensForTokens(1 ether, 1, path, TRADER, block.timestamp);

        // The trader receives exactly what the pool paid out: the token takes nothing.
        _eq(d.token.balanceOf(TRADER), out[1]);
        _eq(d.token.totalSupply(), SUPPLY);
    }

    function testTreasuryTokensMoveOnlyWithThreeOfFive() public {
        bytes memory transfer = abi.encodeCall(IERC20.transfer, (TRADER, 1_000 ether));
        bytes memory twoSigs = _sign(treasury, address(d.token), 0, transfer, _keys(_idx(0, 1)));
        vm.expectRevert(bytes("GS020"));
        _execWith(treasury, address(d.token), 0, transfer, twoSigs);

        _true(_exec(treasury, address(d.token), 0, transfer, _keys(_idx(1, 3, 4))));
        _eq(d.token.balanceOf(TRADER), 1_000 ether);
    }

    // ---------------------------------------------------------------- deploy-time rejections

    function testRejectsLiquidityAllocationNotBelowSupply() public {
        DeploySystem.Config memory config = _config();
        config.liquidityTokenAmount = SUPPLY;
        vm.expectRevert(
            abi.encodeWithSelector(DeploySystem.InvalidAllocation.selector, SUPPLY, SUPPLY)
        );
        systemDeployer.deploy(config, DEPLOYER);
    }

    function testRejectsDepositBelowMinimum() public {
        DeploySystem.Config memory config = _config();
        config.reserveDepositUnits = 499;
        vm.expectRevert(abi.encodeWithSelector(DeploySystem.DepositBelowMinimum.selector, 499, 500));
        systemDeployer.deploy(config, DEPLOYER);
    }

    function testRejectsSupplyAboveTenBillion() public {
        DeploySystem.Config memory config = _config();
        config.totalSupply = SUPPLY + 1;
        vm.expectRevert(
            abi.encodeWithSelector(FixedSupplyToken.SupplyAboveMaximum.selector, SUPPLY + 1, SUPPLY)
        );
        systemDeployer.deploy(config, DEPLOYER);
    }

    function testRejectsWrongRouter() public {
        DeploySystem.Config memory config = _config();
        config.router = address(0xBEEF);
        vm.expectRevert(
            abi.encodeWithSelector(
                DeploySystem.UnexpectedRouter.selector,
                address(0xBEEF),
                BscAddresses.PANCAKE_V2_ROUTER_TESTNET
            )
        );
        systemDeployer.deploy(config, DEPLOYER);
    }

    // ---------------------------------------------------------------- VerifyContracts

    function testVerifierPassesAndReportsTruth() public view {
        VerifyContracts.Report memory r = verifier.verify(_verifyConfig());
        _eq(r.totalSupply, SUPPLY);
        _eq(r.treasuryThreshold, 3);
        _eq(r.treasuryOwners, 5);
        _eq(r.reserve, RESERVE);
        _eq(r.backingPerToken, 5e10);
        _eq(r.poolToken, POOL_TOKENS);
        _eq(r.poolReserveAsset, POOL_USD);
        _true(r.lockedLpShareBps >= 9_999);
    }

    function testVerifierRejectsLoweredThreshold() public {
        bytes memory lower = abi.encodeWithSignature("changeThreshold(uint256)", 2);
        _true(_exec(treasury, treasury, 0, lower, _keys(_idx(0, 1, 2))));
        vm.expectRevert();
        verifier.verify(_verifyConfig());
    }

    function testVerifierRejectsUnlockedLiquidity() public {
        vm.warp(START + 365 days);
        vm.expectRevert(
            abi.encodeWithSelector(VerifyContracts.LiquidityUnlocked.selector, START + 365 days)
        );
        verifier.verify(_verifyConfig());
    }

    function testVerifierRejectsTokenWithExtraCode() public {
        VerifyContracts.Config memory config = _verifyConfig();
        config.token = FixedSupplyToken(address(d.reserveVault));
        vm.expectRevert();
        verifier.verify(config);
    }

    function testVerifierRejectsWrongPair() public {
        VerifyContracts.Config memory config = _verifyConfig();
        config.pair = address(0x1234);
        vm.expectRevert(
            abi.encodeWithSelector(VerifyContracts.PairMismatch.selector, d.pair, address(0x1234))
        );
        verifier.verify(config);
    }

    // ---------------------------------------------------------------- helpers

    function _config() private view returns (DeploySystem.Config memory config) {
        config.name = "DOLR";
        config.symbol = "DOLR";
        config.totalSupply = SUPPLY;
        config.treasury = treasury;
        config.reserveAsset = address(0); // testnet: deploy the labelled test stablecoin
        config.reserveMinimumUnits = 500;
        config.reserveDepositUnits = 500;
        config.reserveLockDays = 365;
        config.liquidityTokenAmount = POOL_TOKENS;
        config.liquidityReserveUnits = 100;
        config.liquidityLockDays = 365;
        config.router = BscAddresses.PANCAKE_V2_ROUTER_TESTNET;
    }

    function _verifyConfig() private view returns (VerifyContracts.Config memory config) {
        config.treasury = treasury;
        config.token = d.token;
        config.reserveAsset = address(d.reserveAsset);
        config.factory = d.factory;
        config.pair = d.pair;
        config.liquidityLock = d.liquidityLock;
        config.reserveVault = d.reserveVault;
        config.expectedName = "DOLR";
        config.expectedSymbol = "DOLR";
        config.expectedSupply = SUPPLY;
        config.minThreshold = 3;
        config.expectedOwnerCount = 5;
    }

    function _poolReserves() private view returns (uint256 tokenReserve, uint256 usdReserve) {
        IPancakeV2Pair pair = IPancakeV2Pair(d.pair);
        (uint112 r0, uint112 r1,) = pair.getReserves();
        (tokenReserve, usdReserve) = pair.token0() == address(d.token) ? (r0, r1) : (r1, r0);
    }
}
