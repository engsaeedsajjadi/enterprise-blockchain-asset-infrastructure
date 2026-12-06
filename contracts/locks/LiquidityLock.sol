// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import { IERC20 } from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import { TimeLockedVault } from "./TimeLockedVault.sol";

/// @title LiquidityLock
/// @notice Locks PancakeSwap V2 LP tokens until `releaseTime`. Liquidity cannot be withdrawn
///         from the pool before then, because nobody holds the LP tokens needed to withdraw it.
/// @dev Deploy before adding liquidity and pass this contract as the `to` address of
///      `addLiquidity`, so LP tokens are minted straight into the lock and never held by a person.
contract LiquidityLock is TimeLockedVault {
    constructor(IERC20 lpToken, address beneficiary_, uint64 releaseTime_)
        TimeLockedVault(lpToken, beneficiary_, releaseTime_)
    { }
}
