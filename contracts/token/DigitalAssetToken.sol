// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {AccessControlDefaultAdminRules} from "@openzeppelin/contracts/access/extensions/AccessControlDefaultAdminRules.sol";
import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import {ERC20Burnable} from "@openzeppelin/contracts/token/ERC20/extensions/ERC20Burnable.sol";
import {ERC20Capped} from "@openzeppelin/contracts/token/ERC20/extensions/ERC20Capped.sol";
import {ERC20Pausable} from "@openzeppelin/contracts/token/ERC20/extensions/ERC20Pausable.sol";

/// @title DigitalAssetToken
/// @notice Non-upgradeable, capped ERC-20 with separated issuance and pause roles.
/// @dev Production privileged accounts are expected to be independently verified Safe accounts.
contract DigitalAssetToken is
    ERC20,
    ERC20Capped,
    ERC20Burnable,
    ERC20Pausable,
    AccessControlDefaultAdminRules
{
    bytes32 public constant MINTER_ROLE = keccak256("MINTER_ROLE");
    bytes32 public constant PAUSER_ROLE = keccak256("PAUSER_ROLE");

    /// @notice Immutable maximum outstanding supply, denominated in base units.
    uint256 public immutable maxSupply;

    /// @notice Lifetime amount minted, including the constructor's initial issuance.
    uint256 public totalMinted;

    /// @notice Lifetime amount successfully burned; may exceed the cap after re-issuance.
    uint256 public totalBurned;

    uint48 public constant DEFAULT_ADMIN_TRANSFER_DELAY = 2 days;

    error EmptyTokenMetadata();
    error ZeroAddress();
    error RoleAddressesMustBeDistinct();
    error InitialSupplyExceedsMaximum(uint256 initialSupply, uint256 maxSupply);

    event TokensMinted(address indexed to, uint256 amount);
    event TokensBurned(address indexed from, uint256 amount);

    /// @param name_ ERC-20 display name, fixed at deployment.
    /// @param symbol_ ERC-20 display symbol, fixed at deployment.
    /// @param initialSupply_ Initial issuance in base units; may be zero.
    /// @param maxSupply_ Immutable maximum outstanding supply in base units; must be nonzero.
    /// @param initialRecipient_ Initial issuance recipient; must be nonzero even for zero issuance.
    /// @param defaultAdmin_ Initial delayed default administrator; intended to be a Safe.
    /// @param minter_ Initial issuance operator; intended to be a Safe distinct from the administrator.
    /// @param pauser_ Initial emergency operator; intended to be a Safe distinct from other role holders.
    constructor(
        string memory name_,
        string memory symbol_,
        uint256 initialSupply_,
        uint256 maxSupply_,
        address initialRecipient_,
        address defaultAdmin_,
        address minter_,
        address pauser_
    )
        ERC20(name_, symbol_)
        ERC20Capped(maxSupply_)
        AccessControlDefaultAdminRules(DEFAULT_ADMIN_TRANSFER_DELAY, defaultAdmin_)
    {
        if (bytes(name_).length == 0 || bytes(symbol_).length == 0) {
            revert EmptyTokenMetadata();
        }
        if (initialRecipient_ == address(0) || minter_ == address(0) || pauser_ == address(0)) {
            revert ZeroAddress();
        }
        if (
            defaultAdmin_ == minter_ || defaultAdmin_ == pauser_ || minter_ == pauser_
        ) {
            revert RoleAddressesMustBeDistinct();
        }
        if (initialSupply_ > maxSupply_) {
            revert InitialSupplyExceedsMaximum(initialSupply_, maxSupply_);
        }

        maxSupply = maxSupply_;
        _grantRole(MINTER_ROLE, minter_);
        _grantRole(PAUSER_ROLE, pauser_);

        if (initialSupply_ != 0) {
            _mint(initialRecipient_, initialSupply_);
        }
    }

    /// @notice Issues tokens up to the immutable maximum outstanding supply.
    /// @dev ERC20Capped enforces the cap in the shared OpenZeppelin update hook.
    function mint(address to, uint256 amount) external onlyRole(MINTER_ROLE) {
        _mint(to, amount);
    }

    /// @notice Stops transfers, minting and burns until an authorized unpause.
    function pause() external onlyRole(PAUSER_ROLE) {
        _pause();
    }

    /// @notice Resumes token updates after an authorized review.
    function unpause() external onlyRole(PAUSER_ROLE) {
        _unpause();
    }

    /// @dev Resolves OpenZeppelin's capped-supply and pausable update hooks.
    ///      No arbitrary external calls are made; reentrancy protection is unnecessary.
    function _update(address from, address to, uint256 value)
        internal
        override(ERC20, ERC20Capped, ERC20Pausable)
    {
        super._update(from, to, value);

        if (from == address(0)) {
            totalMinted += value;
            emit TokensMinted(to, value);
        } else if (to == address(0)) {
            totalBurned += value;
            emit TokensBurned(from, value);
        }
    }
}
