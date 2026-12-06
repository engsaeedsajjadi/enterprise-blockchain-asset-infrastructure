// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import { IERC20 } from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import { SafeERC20 } from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";

/// @title TimeLockedVault
/// @notice Holds one ERC-20 token until a fixed release time, then pays it to a fixed beneficiary.
/// @dev Ownerless and immutable: no admin, no early withdrawal, no way to extend, shorten or
///      redirect the lock. Deposits are plain token transfers to this contract. After the release
///      time anyone may call `release()`, but the funds can only go to the beneficiary.
///      Other tokens sent here by mistake can be swept to the beneficiary at any time; the locked
///      token never can before release.
abstract contract TimeLockedVault {
    using SafeERC20 for IERC20;

    /// @notice Guards against a release time given in milliseconds or a far-future typo.
    uint256 public constant MAX_LOCK_DURATION = 3650 days;

    IERC20 public immutable lockedToken;
    address public immutable beneficiary;
    uint64 public immutable releaseTime;

    event Released(address indexed beneficiary, uint256 amount);
    event Swept(address indexed token, address indexed beneficiary, uint256 amount);

    error ZeroAddress();
    error InvalidReleaseTime(uint256 releaseTime, uint256 now_, uint256 maxReleaseTime);
    error StillLocked(uint256 now_, uint256 releaseTime);
    error NothingToRelease();
    error CannotSweepLockedToken();
    error NothingToSweep();

    constructor(IERC20 token_, address beneficiary_, uint64 releaseTime_) {
        if (address(token_) == address(0) || beneficiary_ == address(0)) revert ZeroAddress();
        uint256 maxRelease = block.timestamp + MAX_LOCK_DURATION;
        // Block time can drift by seconds; irrelevant for locks measured in days.
        // slither-disable-next-line timestamp
        if (releaseTime_ <= block.timestamp || releaseTime_ > maxRelease) {
            revert InvalidReleaseTime(releaseTime_, block.timestamp, maxRelease);
        }
        lockedToken = token_;
        beneficiary = beneficiary_;
        releaseTime = releaseTime_;
    }

    /// @notice Amount of the locked token currently held.
    function lockedBalance() public view returns (uint256) {
        return lockedToken.balanceOf(address(this));
    }

    function isReleasable() public view returns (bool) {
        // Block time can drift by seconds; irrelevant for locks measured in days.
        // slither-disable-next-line timestamp
        return block.timestamp >= releaseTime;
    }

    function secondsUntilRelease() external view returns (uint256) {
        return isReleasable() ? 0 : releaseTime - block.timestamp;
    }

    /// @notice After the release time, sends the whole locked balance to the beneficiary.
    function release() external {
        if (!isReleasable()) revert StillLocked(block.timestamp, releaseTime);
        uint256 amount = lockedBalance();
        // Only a "nothing to send" guard; a donation cannot make it block a real release.
        // slither-disable-next-line incorrect-equality
        if (amount == 0) revert NothingToRelease();
        emit Released(beneficiary, amount);
        lockedToken.safeTransfer(beneficiary, amount);
    }

    /// @notice Sends any token other than the locked one to the beneficiary.
    function sweep(IERC20 token) external {
        if (address(token) == address(lockedToken)) revert CannotSweepLockedToken();
        uint256 amount = token.balanceOf(address(this));
        // Only a "nothing to send" guard.
        // slither-disable-next-line incorrect-equality
        if (amount == 0) revert NothingToSweep();
        emit Swept(address(token), beneficiary, amount);
        token.safeTransfer(beneficiary, amount);
    }
}
