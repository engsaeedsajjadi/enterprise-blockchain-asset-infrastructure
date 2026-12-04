// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

/// @title SafeV141
/// @notice Pinned identity of the official Safe v1.4.1 deployment used as treasury and
///         role-holder accounts on BNB Smart Chain (chain IDs 56 and 97).
/// @dev Addresses and code hashes come from the npm package safe-global/safe-deployments v1.37.68
///      (src/assets/v1.4.1/*.json, "canonical" deployment; networkAddresses lists chains 56 and 97
///      as canonical). The code hashes were re-derived from the build artifacts of
///      safe-global/safe-contracts v1.4.1 and matched exactly. The proxy runtime hash is the deployedBytecode hash of
///      SafeProxy from the same package; integration tests confirm the factory produces it.
library SafeV141 {
    string internal constant VERSION = "1.4.1";

    /// @dev SafeL2 emits SafeMultiSigTransaction events, which keeps treasury activity indexable.
    address internal constant SAFE_L2_SINGLETON = 0x29fcB43b46531BcA003ddC8FCB67FFE91900C762;
    bytes32 internal constant SAFE_L2_SINGLETON_CODEHASH =
        0xb1f926978a0f44a2c0ec8fe822418ae969bd8c3f18d61e5103100339894f81ff;

    address internal constant PROXY_FACTORY = 0x4e1DCf7AD4e460CfD30791CCC4F9c8a4f820ec67;
    bytes32 internal constant PROXY_FACTORY_CODEHASH =
        0x50c3cdc4074750a7a974204a716c999edd37482f907608d960b2b025ee0b3317;

    address internal constant FALLBACK_HANDLER = 0xfd0732Dc9E303f09fCEf3a7388Ad10A83459Ec99;
    bytes32 internal constant FALLBACK_HANDLER_CODEHASH =
        0x7c6007a5d711cea8dfd5d91f5940ec29c7f200fe511eb1fc1397b367af3c42f9;

    bytes32 internal constant PROXY_RUNTIME_CODEHASH =
        0xd7d408ebcd99b2b70be43e20253d6d92a8ea8fab29bd3be7f55b10032331fb4c;

    /// @dev Storage layout constants from Safe v1.4.1 base contracts.
    uint256 internal constant SINGLETON_SLOT = 0;
    bytes32 internal constant FALLBACK_HANDLER_STORAGE_SLOT =
        0x6c9a6c4a39284e37ed1cf53d337577d14212a4870fb976a4366c693b939918d5;
    bytes32 internal constant GUARD_STORAGE_SLOT =
        0x4a204f620c8c5ccdca3fd54d003badd85ba500436a431f0cbda4f558c93c34c8;
    address internal constant SENTINEL = address(0x1);

    /// @notice Project policy: no privileged Safe may be controlled by a single signature.
    uint256 internal constant MIN_THRESHOLD = 2;

    function isSupportedChain(uint256 chainId) internal pure returns (bool) {
        return chainId == 56 || chainId == 97;
    }
}
