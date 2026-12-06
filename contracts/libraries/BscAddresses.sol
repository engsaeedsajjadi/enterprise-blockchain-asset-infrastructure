// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

/// @title BscAddresses
/// @notice Official third-party contract addresses on BNB Smart Chain used by deployment and
///         verification scripts.
/// @dev PancakeSwap V2 addresses from the official developer documentation
///      (developer.pancake.xyz/contracts/v2/addresses). USDT is Tether's BSC-USD token on
///      mainnet (18 decimals). There is no official USDT on BSC Testnet; the testnet flow uses
///      a configured test token or deploys a clearly labelled test stablecoin.
library BscAddresses {
    uint256 internal constant MAINNET = 56;
    uint256 internal constant TESTNET = 97;

    address internal constant PANCAKE_V2_FACTORY_MAINNET =
        0xcA143Ce32Fe78f1f7019d7d551a6402fC5350c73;
    address internal constant PANCAKE_V2_ROUTER_MAINNET =
        0x10ED43C718714eb63d5aA57B78B54704E256024E;

    address internal constant PANCAKE_V2_FACTORY_TESTNET =
        0x6725F303b657a9451d8BA641348b6761A6CC7a17;
    address internal constant PANCAKE_V2_ROUTER_TESTNET =
        0xD99D1c33F9fC3444f8101754aBC46c52416550D1;

    address internal constant USDT_MAINNET = 0x55d398326f99059fF775485246999027B3197955;

    /// @dev Uniswap/PancakeSwap V2 pairs permanently lock this much LP at address(0).
    uint256 internal constant MINIMUM_LIQUIDITY = 1000;

    error UnsupportedChain(uint256 chainId);

    function pancakeRouter() internal view returns (address) {
        if (block.chainid == MAINNET) return PANCAKE_V2_ROUTER_MAINNET;
        if (block.chainid == TESTNET) return PANCAKE_V2_ROUTER_TESTNET;
        revert UnsupportedChain(block.chainid);
    }

    function pancakeFactory() internal view returns (address) {
        if (block.chainid == MAINNET) return PANCAKE_V2_FACTORY_MAINNET;
        if (block.chainid == TESTNET) return PANCAKE_V2_FACTORY_TESTNET;
        revert UnsupportedChain(block.chainid);
    }
}
