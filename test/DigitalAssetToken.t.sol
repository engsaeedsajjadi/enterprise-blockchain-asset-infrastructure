// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import { DigitalAssetToken } from "../contracts/token/DigitalAssetToken.sol";

interface Vm {
    function prank(address msgSender) external;
    function expectRevert() external;
    function expectRevert(bytes4 revertData) external;
    function expectRevert(bytes calldata revertData) external;
    function warp(uint256 newTimestamp) external;
    function targetContract(address target) external;
}

contract DigitalAssetTokenTest {
    Vm private constant vm = Vm(address(uint160(uint256(keccak256("hevm cheat code")))));

    address private constant ADMIN = address(0xA11CE);
    address private constant MINTER = address(0xB0B);
    address private constant PAUSER = address(0xCAFE);
    address private constant TREASURY = address(0xD00D);
    address private constant ALICE = address(0xA11CE1);
    address private constant BOB = address(0xB0B1);
    address private constant SPENDER = address(0x5EED);
    address private constant NEXT_ADMIN = address(0xF00D);

    uint256 private constant INITIAL_SUPPLY = 1_000 ether;
    uint256 private constant MAX_SUPPLY = 10_000 ether;

    DigitalAssetToken private token;

    function setUp() public {
        token = _deploy(INITIAL_SUPPLY, MAX_SUPPLY, ADMIN, MINTER, PAUSER);
    }

    /// @dev Pins role identifiers that off-chain readers (src/lib/blockchain.ts) hard-code.
    function testRoleIdentifiersMatchOffChainReaders() public view {
        _assertTrue(token.DEFAULT_ADMIN_ROLE() == bytes32(0));
        _assertTrue(token.MINTER_ROLE() == keccak256("MINTER_ROLE"));
        _assertTrue(token.PAUSER_ROLE() == keccak256("PAUSER_ROLE"));
        _assertTrue(token.hasRole(bytes32(0), ADMIN));
    }

    function testConstructorMetadataAndSupply() public view {
        _assertString(token.name(), "Atlas Asset");
        _assertString(token.symbol(), "ATLS");
        _assertEq(token.decimals(), uint8(18));
        _assertEq(token.totalSupply(), INITIAL_SUPPLY);
        _assertEq(token.totalMinted(), INITIAL_SUPPLY);
        _assertEq(token.totalBurned(), 0);
        _assertEq(token.maxSupply(), MAX_SUPPLY);
        _assertEq(token.cap(), MAX_SUPPLY);
        _assertEq(token.balanceOf(TREASURY), INITIAL_SUPPLY);
        _assertTrue(token.hasRole(token.DEFAULT_ADMIN_ROLE(), ADMIN));
        _assertTrue(token.hasRole(token.MINTER_ROLE(), MINTER));
        _assertTrue(token.hasRole(token.PAUSER_ROLE(), PAUSER));
        _assertEq(token.defaultAdminDelay(), token.DEFAULT_ADMIN_TRANSFER_DELAY());
    }

    function testRejectsInitialSupplyAboveCap() public {
        vm.expectRevert(
            abi.encodeWithSelector(
                DigitalAssetToken.InitialSupplyExceedsMaximum.selector, MAX_SUPPLY + 1, MAX_SUPPLY
            )
        );
        _deploy(MAX_SUPPLY + 1, MAX_SUPPLY, ADMIN, MINTER, PAUSER);
    }

    function testRejectsDuplicatePrivilegedAddresses() public {
        vm.expectRevert(DigitalAssetToken.RoleAddressesMustBeDistinct.selector);
        _deploy(0, MAX_SUPPLY, ADMIN, ADMIN, PAUSER);
    }

    function testRejectsZeroRecipientEvenWhenInitialSupplyIsZero() public {
        vm.expectRevert(DigitalAssetToken.ZeroAddress.selector);
        new DigitalAssetToken(
            "Atlas Asset", "ATLS", 0, MAX_SUPPLY, address(0), ADMIN, MINTER, PAUSER
        );
    }

    function testTransferApproveAndTransferFrom() public {
        vm.prank(TREASURY);
        token.transfer(ALICE, 100 ether);
        _assertEq(token.balanceOf(ALICE), 100 ether);

        vm.prank(ALICE);
        token.approve(SPENDER, 40 ether);
        _assertEq(token.allowance(ALICE, SPENDER), 40 ether);

        vm.prank(SPENDER);
        token.transferFrom(ALICE, BOB, 25 ether);
        _assertEq(token.balanceOf(ALICE), 75 ether);
        _assertEq(token.balanceOf(BOB), 25 ether);
        _assertEq(token.allowance(ALICE, SPENDER), 15 ether);
    }

    function testOnlyMinterCanMintAndCapIsEnforced() public {
        vm.expectRevert();
        vm.prank(ALICE);
        token.mint(ALICE, 1 ether);

        vm.prank(MINTER);
        token.mint(ALICE, MAX_SUPPLY - INITIAL_SUPPLY);
        _assertEq(token.totalSupply(), MAX_SUPPLY);
        _assertEq(token.totalMinted(), MAX_SUPPLY);

        vm.expectRevert();
        vm.prank(MINTER);
        token.mint(ALICE, 1);
    }

    function testBurnAndAllowanceBasedBurnFrom() public {
        vm.prank(TREASURY);
        token.burn(20 ether);
        _assertEq(token.totalSupply(), INITIAL_SUPPLY - 20 ether);
        _assertEq(token.totalBurned(), 20 ether);
        _assertEq(token.totalMinted() - token.totalBurned(), token.totalSupply());

        vm.prank(TREASURY);
        token.approve(SPENDER, 10 ether);
        vm.prank(SPENDER);
        token.burnFrom(TREASURY, 10 ether);
        _assertEq(token.totalBurned(), 30 ether);
        _assertEq(token.totalMinted() - token.totalBurned(), token.totalSupply());

        vm.expectRevert();
        vm.prank(ALICE);
        token.burnFrom(TREASURY, 1);
    }

    function testBurnCounterTracksRepeatedIssuance() public {
        vm.prank(MINTER);
        token.mint(TREASURY, MAX_SUPPLY - INITIAL_SUPPLY);
        vm.prank(TREASURY);
        token.burn(MAX_SUPPLY);
        vm.prank(MINTER);
        token.mint(TREASURY, MAX_SUPPLY);
        vm.prank(TREASURY);
        token.burn(MAX_SUPPLY);

        _assertEq(token.totalSupply(), 0);
        _assertEq(token.totalMinted(), 2 * MAX_SUPPLY);
        _assertEq(token.totalBurned(), 2 * MAX_SUPPLY);
    }

    function testPauseRoleBlocksTransferMintAndBurn() public {
        vm.expectRevert();
        vm.prank(ALICE);
        token.pause();

        vm.prank(PAUSER);
        token.pause();
        _assertTrue(token.paused());

        vm.expectRevert();
        vm.prank(TREASURY);
        token.transfer(ALICE, 1);
        vm.expectRevert();
        vm.prank(MINTER);
        token.mint(ALICE, 1);
        vm.expectRevert();
        vm.prank(TREASURY);
        token.burn(1);

        vm.expectRevert();
        vm.prank(ADMIN);
        token.unpause();
        vm.prank(PAUSER);
        token.unpause();
        _assertTrue(!token.paused());
    }

    function testAdminCanGrantAndRevokeMinterRole() public {
        bytes32 minterRole = token.MINTER_ROLE();
        vm.prank(ADMIN);
        token.grantRole(minterRole, ALICE);
        _assertTrue(token.hasRole(minterRole, ALICE));

        vm.prank(ALICE);
        token.mint(BOB, 3 ether);
        _assertEq(token.balanceOf(BOB), 3 ether);

        vm.prank(ADMIN);
        token.revokeRole(minterRole, ALICE);
        _assertTrue(!token.hasRole(minterRole, ALICE));

        vm.expectRevert();
        vm.prank(ALICE);
        token.mint(BOB, 1);
    }

    function testDefaultAdminTransferIsDelayedAndTwoStep() public {
        vm.prank(ADMIN);
        token.beginDefaultAdminTransfer(NEXT_ADMIN);
        (address pendingAdmin, uint48 schedule) = token.pendingDefaultAdmin();
        _assertEq(pendingAdmin, NEXT_ADMIN);
        _assertTrue(schedule > block.timestamp);

        vm.expectRevert();
        vm.prank(NEXT_ADMIN);
        token.acceptDefaultAdminTransfer();

        vm.warp(uint256(schedule) + 1);
        vm.prank(NEXT_ADMIN);
        token.acceptDefaultAdminTransfer();
        _assertEq(token.defaultAdmin(), NEXT_ADMIN);
        _assertTrue(token.hasRole(token.DEFAULT_ADMIN_ROLE(), NEXT_ADMIN));
        _assertTrue(!token.hasRole(token.DEFAULT_ADMIN_ROLE(), ADMIN));
    }

    function testFuzz_MintNeverExceedsMaximum(uint256 requested) public {
        uint256 amount = requested % (MAX_SUPPLY + 1);
        if (amount > MAX_SUPPLY - INITIAL_SUPPLY) {
            vm.expectRevert();
            vm.prank(MINTER);
            token.mint(ALICE, amount);
        } else {
            vm.prank(MINTER);
            token.mint(ALICE, amount);
        }
        _assertTrue(token.totalSupply() <= token.maxSupply());
        _assertEq(token.totalMinted() - token.totalBurned(), token.totalSupply());
    }

    function _deploy(
        uint256 initialSupply,
        uint256 maxSupply,
        address admin,
        address minter,
        address pauser
    ) private returns (DigitalAssetToken) {
        return new DigitalAssetToken(
            "Atlas Asset", "ATLS", initialSupply, maxSupply, TREASURY, admin, minter, pauser
        );
    }

    function _assertString(string memory actual, string memory expected) private pure {
        require(keccak256(bytes(actual)) == keccak256(bytes(expected)), "string mismatch");
    }

    function _assertEq(uint256 actual, uint256 expected) private pure {
        require(actual == expected, "uint mismatch");
    }

    function _assertEq(address actual, address expected) private pure {
        require(actual == expected, "address mismatch");
    }

    function _assertTrue(bool condition) private pure {
        require(condition, "condition is false");
    }
}
