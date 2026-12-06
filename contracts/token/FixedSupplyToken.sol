// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import { ERC20 } from "@openzeppelin/contracts/token/ERC20/ERC20.sol";

/// @title FixedSupplyToken
/// @notice BEP-20 (ERC-20 on BNB Smart Chain) with a supply fixed forever at deployment.
/// @dev Deliberately minimal and ownerless:
///      - the whole supply is created once in the constructor and can never grow (no mint);
///      - the supply can never shrink either (no burn), so `totalSupply()` is constant;
///      - no transfer fee, no pause, no blacklist, no owner or admin role, not upgradeable;
///      - the supply can never exceed MAX_SUPPLY (10 billion tokens with 18 decimals).
///      Anyone can confirm all of this from the verified source and `totalSupply()` on BscScan.
contract FixedSupplyToken is ERC20 {
    /// @notice Hard upper bound on the supply: 10,000,000,000 tokens (18 decimals).
    uint256 public constant MAX_SUPPLY = 10_000_000_000 * 1e18;

    error EmptyTokenMetadata();
    error NoRecipients();
    error LengthMismatch(uint256 recipients, uint256 amounts);
    error ZeroAddress(uint256 index);
    error ZeroAmount(uint256 index);
    error SupplyAboveMaximum(uint256 supply, uint256 maximum);

    /// @param name_ Token name.
    /// @param symbol_ Token symbol.
    /// @param recipients Addresses receiving the initial (and only) issuance.
    /// @param amounts Base-unit amounts for each recipient; their sum is the fixed total supply.
    constructor(
        string memory name_,
        string memory symbol_,
        address[] memory recipients,
        uint256[] memory amounts
    ) ERC20(name_, symbol_) {
        if (bytes(name_).length == 0 || bytes(symbol_).length == 0) {
            revert EmptyTokenMetadata();
        }
        uint256 count = recipients.length;
        if (count == 0) revert NoRecipients();
        if (count != amounts.length) revert LengthMismatch(count, amounts.length);

        uint256 supply = 0;
        for (uint256 i = 0; i < count; ++i) {
            if (recipients[i] == address(0)) revert ZeroAddress(i);
            if (amounts[i] == 0) revert ZeroAmount(i);
            supply += amounts[i];
            if (supply > MAX_SUPPLY) revert SupplyAboveMaximum(supply, MAX_SUPPLY);
            _mint(recipients[i], amounts[i]);
        }
    }
}
