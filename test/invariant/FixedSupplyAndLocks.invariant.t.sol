// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import { IERC20 } from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import { IERC20Metadata } from "@openzeppelin/contracts/token/ERC20/extensions/IERC20Metadata.sol";
import { ReserveVault } from "../../contracts/locks/ReserveVault.sol";
import { FixedSupplyToken } from "../../contracts/token/FixedSupplyToken.sol";
import { CheatAddresses, Cheats } from "../../script/utils/Cheats.sol";

/// @dev Random transfers between holders, deposits into the reserve, attempted early releases
///      and time moving forward (always staying before the release time).
contract FixedSupplyHandler {
    Cheats private constant vm = CheatAddresses.VM;

    FixedSupplyToken public immutable token;
    FixedSupplyToken public immutable usdt;
    ReserveVault public immutable reserve;
    address[3] private holders = [address(0xA1), address(0xA2), address(0xA3)];

    uint256 public depositedToReserve;
    uint256 public earlyReleaseSuccesses;

    constructor(FixedSupplyToken token_, FixedSupplyToken usdt_, ReserveVault reserve_) {
        token = token_;
        usdt = usdt_;
        reserve = reserve_;
    }

    function holder(uint256 i) external view returns (address) {
        return holders[i];
    }

    function transfer(uint256 from, uint256 to, uint256 amount) external {
        address sender = holders[from % 3];
        uint256 balance = token.balanceOf(sender);
        if (balance == 0) return;
        vm.prank(sender);
        token.transfer(holders[to % 3], amount % (balance + 1));
    }

    function deposit(uint256 amount) external {
        uint256 available = usdt.balanceOf(address(this));
        if (available == 0) return;
        amount = amount % available + 1;
        usdt.transfer(address(reserve), amount);
        depositedToReserve += amount;
    }

    function tryEarlyRelease() external {
        try reserve.release() {
            earlyReleaseSuccesses++;
        } catch { }
    }

    function passTime(uint256 seconds_) external {
        uint256 latest = uint256(reserve.releaseTime()) - 1;
        uint256 next = block.timestamp + (seconds_ % 30 days);
        vm.warp(next > latest ? latest : next);
    }
}

contract FixedSupplyAndLocksInvariantTest {
    Cheats private constant vm = CheatAddresses.VM;

    uint256 private constant SUPPLY = 10_000_000_000 ether;

    FixedSupplyToken private token;
    FixedSupplyToken private usdt;
    ReserveVault private reserve;
    FixedSupplyHandler private handler;

    function setUp() public {
        vm.warp(1_800_000_000);
        usdt = _single("Test USD", address(this), 1_000_000 ether);

        address[] memory holders = new address[](3);
        holders[0] = address(0xA1);
        holders[1] = address(0xA2);
        holders[2] = address(0xA3);
        uint256[] memory amounts = new uint256[](3);
        amounts[0] = 6_000_000_000 ether;
        amounts[1] = 3_000_000_000 ether;
        amounts[2] = 1_000_000_000 ether;
        token = new FixedSupplyToken("DOLR", "DOLR", holders, amounts);

        reserve = new ReserveVault(
            IERC20(address(usdt)),
            IERC20Metadata(address(token)),
            500 ether,
            address(0x7EA5),
            uint64(block.timestamp + 365 days)
        );
        handler = new FixedSupplyHandler(token, usdt, reserve);
        usdt.transfer(address(handler), 1_000_000 ether);
    }

    function targetContracts() public view returns (address[] memory targets) {
        targets = new address[](1);
        targets[0] = address(handler);
    }

    function invariant_TotalSupplyNeverChanges() public view {
        require(token.totalSupply() == SUPPLY, "supply changed");
        require(token.totalSupply() <= token.MAX_SUPPLY(), "above maximum");
    }

    function invariant_BalancesSumToSupply() public view {
        uint256 sum;
        for (uint256 i = 0; i < 3; ++i) {
            sum += token.balanceOf(handler.holder(i));
        }
        require(sum == SUPPLY, "balances do not reconcile");
    }

    function invariant_ReserveOnlyGrowsBeforeRelease() public view {
        require(handler.earlyReleaseSuccesses() == 0, "released early");
        require(reserve.reserveBalance() == handler.depositedToReserve(), "reserve leaked");
    }

    function _single(string memory name, address to, uint256 amount)
        private
        returns (FixedSupplyToken)
    {
        address[] memory r = new address[](1);
        r[0] = to;
        uint256[] memory a = new uint256[](1);
        a[0] = amount;
        return new FixedSupplyToken(name, name, r, a);
    }
}
