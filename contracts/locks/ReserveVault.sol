// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import { IERC20 } from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import { IERC20Metadata } from "@openzeppelin/contracts/token/ERC20/extensions/IERC20Metadata.sol";
import { TimeLockedVault } from "./TimeLockedVault.sol";

/// @title ReserveVault
/// @notice Locked reserve (for example USDT) held against a token, with an on-chain report of
///         the reserve, the declared minimum and the exact backing per token.
/// @dev The reserve cannot be withdrawn before `releaseTime`, so it can only grow until then.
///      The report deliberately states what the reserve actually covers: `backingPerToken()` is
///      the reserve divided by the token's total supply, not a market price.
contract ReserveVault is TimeLockedVault {
    /// @notice Token this reserve is held for.
    IERC20Metadata public immutable backedToken;

    /// @notice Minimum reserve declared at deployment, in reserve-asset base units.
    uint256 public immutable minimumReserve;

    error ZeroMinimumReserve();

    constructor(
        IERC20 reserveAsset,
        IERC20Metadata backedToken_,
        uint256 minimumReserve_,
        address beneficiary_,
        uint64 releaseTime_
    ) TimeLockedVault(reserveAsset, beneficiary_, releaseTime_) {
        if (address(backedToken_) == address(0)) revert ZeroAddress();
        if (minimumReserve_ == 0) revert ZeroMinimumReserve();
        backedToken = backedToken_;
        minimumReserve = minimumReserve_;
    }

    /// @notice Reserve currently locked, in reserve-asset base units.
    function reserveBalance() public view returns (uint256) {
        return lockedBalance();
    }

    /// @notice True when the locked reserve is at least the declared minimum.
    function meetsMinimumReserve() public view returns (bool) {
        return reserveBalance() >= minimumReserve;
    }

    /// @notice Reserve-asset base units backing one whole backed token
    ///         (10 ** backedToken.decimals() base units). Zero if the token has no supply.
    function backingPerToken() public view returns (uint256) {
        uint256 supply = backedToken.totalSupply();
        if (supply == 0) return 0;
        return (reserveBalance() * (10 ** uint256(backedToken.decimals()))) / supply;
    }

    /// @notice One call with everything needed for a reserve report.
    function report()
        external
        view
        returns (
            uint256 reserve,
            uint256 minimum,
            bool meetsMinimum,
            uint256 tokenSupply,
            uint256 perToken,
            uint64 unlocksAt
        )
    {
        reserve = reserveBalance();
        minimum = minimumReserve;
        meetsMinimum = reserve >= minimum;
        tokenSupply = backedToken.totalSupply();
        perToken = backingPerToken();
        unlocksAt = releaseTime;
    }
}
