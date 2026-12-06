// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import { FixedSupplyToken } from "../../contracts/token/FixedSupplyToken.sol";
import { CheatAddresses, Cheats } from "../../script/utils/Cheats.sol";

contract FixedSupplyTokenTest {
    Cheats private constant vm = CheatAddresses.VM;

    uint256 private constant MAX = 10_000_000_000 ether;
    address private constant TREASURY = address(0x7EA5);
    address private constant PROVIDER = address(0x9001);
    address private constant ALICE = address(0xA11CE);
    address private constant BOB = address(0xB0B);

    FixedSupplyToken private token;

    function setUp() public {
        token = _deploy(_pair(TREASURY, PROVIDER), _pair(9_000_000_000 ether, 1_000_000_000 ether));
    }

    // ---------------------------------------------------------------- issuance

    function testMetadataAndFixedSupply() public view {
        _eqStr(token.name(), "DOLR");
        _eqStr(token.symbol(), "DOLR");
        _eq(token.decimals(), 18);
        _eq(token.MAX_SUPPLY(), MAX);
        _eq(token.totalSupply(), MAX);
        _eq(token.balanceOf(TREASURY), 9_000_000_000 ether);
        _eq(token.balanceOf(PROVIDER), 1_000_000_000 ether);
    }

    function testAcceptsSupplyBelowMaximum() public {
        FixedSupplyToken small = _deploy(_one(TREASURY), _oneAmount(1_000_000 ether));
        _eq(small.totalSupply(), 1_000_000 ether);
    }

    function testRejectsSupplyOneUnitAboveMaximum() public {
        vm.expectRevert(
            abi.encodeWithSelector(FixedSupplyToken.SupplyAboveMaximum.selector, MAX + 1, MAX)
        );
        _deploy(_pair(TREASURY, PROVIDER), _pair(MAX, 1));
    }

    function testFuzzSupplyNeverExceedsMaximum(uint256 a, uint256 b) public {
        a = a % (MAX * 2) + 1;
        b = b % (MAX * 2) + 1;
        if (a + b > MAX) {
            vm.expectRevert();
            _deploy(_pair(TREASURY, PROVIDER), _pair(a, b));
        } else {
            FixedSupplyToken t = _deploy(_pair(TREASURY, PROVIDER), _pair(a, b));
            _eq(t.totalSupply(), a + b);
        }
    }

    function testRejectsEmptyMetadata() public {
        vm.expectRevert(FixedSupplyToken.EmptyTokenMetadata.selector);
        new FixedSupplyToken("", "DOLR", _one(TREASURY), _oneAmount(1));
        vm.expectRevert(FixedSupplyToken.EmptyTokenMetadata.selector);
        new FixedSupplyToken("DOLR", "", _one(TREASURY), _oneAmount(1));
    }

    function testRejectsNoRecipients() public {
        vm.expectRevert(FixedSupplyToken.NoRecipients.selector);
        new FixedSupplyToken("DOLR", "DOLR", new address[](0), new uint256[](0));
    }

    function testRejectsLengthMismatch() public {
        vm.expectRevert(abi.encodeWithSelector(FixedSupplyToken.LengthMismatch.selector, 2, 1));
        new FixedSupplyToken("DOLR", "DOLR", _pair(TREASURY, PROVIDER), _oneAmount(1));
    }

    function testRejectsZeroRecipientAndZeroAmount() public {
        vm.expectRevert(abi.encodeWithSelector(FixedSupplyToken.ZeroAddress.selector, 1));
        _deploy(_pair(TREASURY, address(0)), _pair(1, 1));
        vm.expectRevert(abi.encodeWithSelector(FixedSupplyToken.ZeroAmount.selector, 0));
        _deploy(_pair(TREASURY, PROVIDER), _pair(0, 1));
    }

    // ---------------------------------------------------------------- no privileged surface

    function testHasNoMintBurnPauseOrOwnerFunctions() public {
        bytes[6] memory calls = [
            abi.encodeWithSignature("mint(address,uint256)", ALICE, 1),
            abi.encodeWithSignature("burn(uint256)", 1),
            abi.encodeWithSignature("pause()"),
            abi.encodeWithSignature("owner()"),
            abi.encodeWithSignature("transferOwnership(address)", ALICE),
            abi.encodeWithSignature("setFee(uint256)", 1)
        ];
        for (uint256 i = 0; i < calls.length; ++i) {
            (bool ok,) = address(token).call(calls[i]);
            _true(!ok);
        }
        _eq(token.totalSupply(), MAX);
    }

    // ---------------------------------------------------------------- transfers, zero fee

    function testFuzzTransferHasNoFee(uint256 amount) public {
        amount = amount % token.balanceOf(TREASURY) + 1;
        vm.prank(TREASURY);
        _true(token.transfer(ALICE, amount));
        _eq(token.balanceOf(ALICE), amount);
        _eq(token.balanceOf(TREASURY), 9_000_000_000 ether - amount);
        _eq(token.totalSupply(), MAX);
    }

    function testFuzzTransferFromHasNoFee(uint256 amount) public {
        amount = amount % token.balanceOf(PROVIDER) + 1;
        vm.prank(PROVIDER);
        _true(token.approve(ALICE, amount));
        vm.prank(ALICE);
        _true(token.transferFrom(PROVIDER, BOB, amount));
        _eq(token.balanceOf(BOB), amount);
        _eq(token.allowance(PROVIDER, ALICE), 0);
        _eq(token.totalSupply(), MAX);
    }

    function testCannotTransferMoreThanBalance() public {
        vm.prank(ALICE);
        vm.expectRevert();
        token.transfer(BOB, 1);
    }

    // ---------------------------------------------------------------- helpers

    function _deploy(address[] memory recipients, uint256[] memory amounts)
        private
        returns (FixedSupplyToken)
    {
        return new FixedSupplyToken("DOLR", "DOLR", recipients, amounts);
    }

    function _pair(address a, address b) private pure returns (address[] memory r) {
        r = new address[](2);
        r[0] = a;
        r[1] = b;
    }

    function _pair(uint256 a, uint256 b) private pure returns (uint256[] memory r) {
        r = new uint256[](2);
        r[0] = a;
        r[1] = b;
    }

    function _one(address a) private pure returns (address[] memory r) {
        r = new address[](1);
        r[0] = a;
    }

    function _oneAmount(uint256 a) private pure returns (uint256[] memory r) {
        r = new uint256[](1);
        r[0] = a;
    }

    function _true(bool c) private pure {
        require(c, "assertion failed");
    }

    function _eq(uint256 a, uint256 b) private pure {
        require(a == b, "uint mismatch");
    }

    function _eqStr(string memory a, string memory b) private pure {
        require(keccak256(bytes(a)) == keccak256(bytes(b)), "string mismatch");
    }
}
