// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import { DigitalAssetToken } from "../contracts/token/DigitalAssetToken.sol";

interface InvariantVm {
    function prank(address msgSender) external;
    function targetContract(address target) external;
}

/// @dev Fuzz-callable actor; all mint attempts are constrained by the token itself.
contract SupplyInvariantHandler {
    DigitalAssetToken public immutable token;

    constructor(DigitalAssetToken token_) {
        token = token_;
    }

    function mint(uint256 requested) external {
        uint256 amount = requested % (token.maxSupply() + 1);
        try token.mint(address(this), amount) { } catch { }
    }

    function burn(uint256 requested) external {
        uint256 balance = token.balanceOf(address(this));
        if (balance == 0) return;
        uint256 amount = requested % (balance + 1);
        try token.burn(amount) { } catch { }
    }
}

contract DigitalAssetTokenInvariantTest {
    InvariantVm private constant vm =
        InvariantVm(address(uint160(uint256(keccak256("hevm cheat code")))));

    DigitalAssetToken private token;
    SupplyInvariantHandler private handler;

    function setUp() public {
        address admin = address(0xA11CE);
        token = new DigitalAssetToken(
            "Atlas Asset",
            "ATLS",
            100 ether,
            1_000 ether,
            address(0xD00D),
            admin,
            address(0xB0B),
            address(0xCAFE)
        );
        handler = new SupplyInvariantHandler(token);

        bytes32 minterRole = token.MINTER_ROLE();
        vm.prank(admin);
        token.grantRole(minterRole, address(handler));
    }

    /// @dev Foundry discovers the handler through StdInvariant's targetContracts() interface.
    function targetContracts() public view returns (address[] memory targets) {
        targets = new address[](1);
        targets[0] = address(handler);
    }

    function invariant_OutstandingSupplyNeverExceedsCap() public view {
        require(token.totalSupply() <= token.maxSupply(), "supply exceeds immutable cap");
    }

    function invariant_LifetimeIssuanceReconcilesToOutstandingSupply() public view {
        uint256 minted = token.totalMinted();
        uint256 burned = token.totalBurned();
        require(minted >= burned, "burned exceeds lifetime issuance");
        require(minted - burned == token.totalSupply(), "mint/burn accounting mismatch");
    }
}
