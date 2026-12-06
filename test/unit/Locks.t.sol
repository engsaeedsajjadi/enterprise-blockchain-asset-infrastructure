// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import { IERC20 } from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import { IERC20Metadata } from "@openzeppelin/contracts/token/ERC20/extensions/IERC20Metadata.sol";
import { LiquidityLock } from "../../contracts/locks/LiquidityLock.sol";
import { ReserveVault } from "../../contracts/locks/ReserveVault.sol";
import { TimeLockedVault } from "../../contracts/locks/TimeLockedVault.sol";
import { FixedSupplyToken } from "../../contracts/token/FixedSupplyToken.sol";
import { CheatAddresses, Cheats } from "../../script/utils/Cheats.sol";

contract LocksTest {
    Cheats private constant vm = CheatAddresses.VM;

    uint256 private constant START = 1_800_000_000;
    uint64 private constant ONE_YEAR = 365 days;
    address private constant TREASURY = address(0x7EA5);
    address private constant STRANGER = address(0xBAD);

    FixedSupplyToken private usdt; // stand-in 18-decimal reserve asset
    FixedSupplyToken private dolr;
    FixedSupplyToken private lp; // stand-in LP token
    ReserveVault private reserve;
    LiquidityLock private liquidity;

    function setUp() public {
        vm.warp(START);
        usdt = _token("Test USD", 1_000_000 ether);
        dolr = _token("DOLR", 10_000_000_000 ether);
        lp = _token("LP", 1_000 ether);

        uint64 release = uint64(START) + ONE_YEAR;
        reserve = new ReserveVault(
            IERC20(address(usdt)), IERC20Metadata(address(dolr)), 500 ether, TREASURY, release
        );
        liquidity = new LiquidityLock(IERC20(address(lp)), TREASURY, release);
    }

    // ---------------------------------------------------------------- construction

    function testRejectsZeroAddresses() public {
        vm.expectRevert(TimeLockedVault.ZeroAddress.selector);
        new LiquidityLock(IERC20(address(0)), TREASURY, uint64(START + 1));
        vm.expectRevert(TimeLockedVault.ZeroAddress.selector);
        new LiquidityLock(IERC20(address(lp)), address(0), uint64(START + 1));
        vm.expectRevert(TimeLockedVault.ZeroAddress.selector);
        new ReserveVault(
            IERC20(address(usdt)), IERC20Metadata(address(0)), 1, TREASURY, uint64(START + 1)
        );
    }

    function testRejectsReleaseTimeNotInFuture() public {
        uint256 maxRelease = START + 3650 days;
        vm.expectRevert(
            abi.encodeWithSelector(
                TimeLockedVault.InvalidReleaseTime.selector, START, START, maxRelease
            )
        );
        new LiquidityLock(IERC20(address(lp)), TREASURY, uint64(START));
    }

    function testRejectsReleaseTimeInMillisecondsOrTooFar() public {
        uint64 millis = uint64(START + ONE_YEAR) * 1000;
        vm.expectRevert(
            abi.encodeWithSelector(
                TimeLockedVault.InvalidReleaseTime.selector, millis, START, START + 3650 days
            )
        );
        new LiquidityLock(IERC20(address(lp)), TREASURY, millis);
    }

    function testRejectsZeroMinimumReserve() public {
        vm.expectRevert(ReserveVault.ZeroMinimumReserve.selector);
        new ReserveVault(
            IERC20(address(usdt)), IERC20Metadata(address(dolr)), 0, TREASURY, uint64(START + 1)
        );
    }

    // ---------------------------------------------------------------- lock behaviour

    function testFuzzCannotReleaseBeforeReleaseTime(uint256 elapsed) public {
        _fund(liquidity, lp, 100 ether);
        elapsed = elapsed % ONE_YEAR;
        vm.warp(START + elapsed);
        vm.expectRevert(
            abi.encodeWithSelector(
                TimeLockedVault.StillLocked.selector, START + elapsed, START + ONE_YEAR
            )
        );
        liquidity.release();
        _eq(liquidity.lockedBalance(), 100 ether);
    }

    function testAnyoneCanReleaseToBeneficiaryAfterTime() public {
        _fund(liquidity, lp, 100 ether);
        vm.warp(START + ONE_YEAR);
        _true(liquidity.isReleasable());
        _eq(liquidity.secondsUntilRelease(), 0);
        vm.prank(STRANGER);
        liquidity.release();
        _eq(lp.balanceOf(TREASURY), 100 ether);
        _eq(lp.balanceOf(STRANGER), 0);
        _eq(liquidity.lockedBalance(), 0);
    }

    function testReleaseWithNothingLockedReverts() public {
        vm.warp(START + ONE_YEAR);
        vm.expectRevert(TimeLockedVault.NothingToRelease.selector);
        liquidity.release();
    }

    function testSecondsUntilReleaseCountsDown() public {
        _eq(liquidity.secondsUntilRelease(), ONE_YEAR);
        vm.warp(START + 100 days);
        _eq(liquidity.secondsUntilRelease(), ONE_YEAR - 100 days);
    }

    function testCannotSweepLockedToken() public {
        _fund(liquidity, lp, 1 ether);
        vm.expectRevert(TimeLockedVault.CannotSweepLockedToken.selector);
        liquidity.sweep(IERC20(address(lp)));
    }

    function testSweepsOtherTokensToBeneficiaryOnly() public {
        _fund(liquidity, usdt, 5 ether);
        vm.prank(STRANGER);
        liquidity.sweep(IERC20(address(usdt)));
        _eq(usdt.balanceOf(TREASURY), 5 ether);
        vm.expectRevert(TimeLockedVault.NothingToSweep.selector);
        liquidity.sweep(IERC20(address(usdt)));
    }

    function testRejectsNativeCoin() public {
        vm.deal(address(this), 1 ether);
        (bool ok,) = address(liquidity).call{ value: 1 ether }("");
        _true(!ok);
    }

    // ---------------------------------------------------------------- reserve report

    function testReserveReportForFiveHundredDollarsAgainstTenBillionTokens() public {
        _fund(reserve, usdt, 500 ether);
        (
            uint256 balance,
            uint256 minimum,
            bool meets,
            uint256 supply,
            uint256 perToken,
            uint64 unlocksAt
        ) = reserve.report();
        _eq(balance, 500 ether);
        _eq(minimum, 500 ether);
        _true(meets);
        _eq(supply, 10_000_000_000 ether);
        // 500 USDT / 10,000,000,000 tokens = 0.00000005 USDT = 5e10 base units per token.
        _eq(perToken, 5e10);
        _eq(unlocksAt, START + ONE_YEAR);
    }

    function testMinimumReserveFlag() public {
        _fund(reserve, usdt, 499 ether);
        _true(!reserve.meetsMinimumReserve());
        _fund(reserve, usdt, 1 ether);
        _true(reserve.meetsMinimumReserve());
    }

    function testReserveCannotLeaveBeforeReleaseAndOnlyGoesToTreasury() public {
        _fund(reserve, usdt, 600 ether);
        vm.warp(START + ONE_YEAR - 1);
        vm.expectRevert();
        reserve.release();
        vm.warp(START + ONE_YEAR);
        reserve.release();
        _eq(usdt.balanceOf(TREASURY), 600 ether);
        _true(!reserve.meetsMinimumReserve());
    }

    // ---------------------------------------------------------------- helpers

    function _token(string memory name, uint256 supply) private returns (FixedSupplyToken) {
        address[] memory r = new address[](1);
        r[0] = address(this);
        uint256[] memory a = new uint256[](1);
        a[0] = supply;
        return new FixedSupplyToken(name, name, r, a);
    }

    function _fund(TimeLockedVault vault, FixedSupplyToken token, uint256 amount) private {
        _true(token.transfer(address(vault), amount));
    }

    function _true(bool c) private pure {
        require(c, "assertion failed");
    }

    function _eq(uint256 a, uint256 b) private pure {
        require(a == b, "uint mismatch");
    }
}
