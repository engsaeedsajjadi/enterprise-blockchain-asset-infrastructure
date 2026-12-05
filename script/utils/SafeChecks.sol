// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import { ISafe } from "../../contracts/interfaces/ISafe.sol";
import { SafeV141 } from "../../contracts/libraries/SafeV141.sol";

/// @notice Read-only checks that an address is an expected Safe v1.4.1 account with no
///         signature-bypassing extensions. Used before and after deployments.
library SafeChecks {
    error UnsupportedChain(uint256 chainId);
    error CodeHashMismatch(address target, bytes32 expected, bytes32 actual);
    error UnexpectedSingleton(address safe, address singleton);
    error UnexpectedVersion(address safe, string version);
    error ThresholdBelowPolicy(address safe, uint256 threshold, uint256 minimum);
    error ThresholdAboveOwners(address safe, uint256 threshold, uint256 owners);
    error UnexpectedFallbackHandler(address safe, address handler);
    error GuardInstalled(address safe, address guard);
    error ModuleEnabled(address safe, address module);

    struct SafeState {
        address[] owners;
        uint256 threshold;
        uint256 nonce;
    }

    /// @notice Confirms the canonical Safe v1.4.1 contracts on this chain are the expected code.
    function checkInfrastructure() internal view {
        if (!SafeV141.isSupportedChain(block.chainid)) revert UnsupportedChain(block.chainid);
        _checkCodeHash(SafeV141.PROXY_FACTORY, SafeV141.PROXY_FACTORY_CODEHASH);
        _checkCodeHash(SafeV141.SAFE_L2_SINGLETON, SafeV141.SAFE_L2_SINGLETON_CODEHASH);
        _checkCodeHash(SafeV141.FALLBACK_HANDLER, SafeV141.FALLBACK_HANDLER_CODEHASH);
    }

    /// @notice Reverts unless `safe` is a SafeL2 v1.4.1 proxy meeting the threshold policy,
    ///         with the canonical fallback handler, no guard and no enabled modules.
    /// @dev Modules can execute transactions without owner signatures and guards can block
    ///      execution, so either one changes the authority model and must be reviewed first.
    function checkSafe(address safe, uint256 minThreshold)
        internal
        view
        returns (SafeState memory state)
    {
        _checkCodeHash(safe, SafeV141.PROXY_RUNTIME_CODEHASH);

        ISafe account = ISafe(safe);
        address singleton = _readAddress(account, uint256(SafeV141.SINGLETON_SLOT));
        if (singleton != SafeV141.SAFE_L2_SINGLETON) revert UnexpectedSingleton(safe, singleton);

        string memory version = account.VERSION();
        if (keccak256(bytes(version)) != keccak256(bytes(SafeV141.VERSION))) {
            revert UnexpectedVersion(safe, version);
        }

        state.owners = account.getOwners();
        state.threshold = account.getThreshold();
        state.nonce = account.nonce();
        if (state.threshold < minThreshold) {
            revert ThresholdBelowPolicy(safe, state.threshold, minThreshold);
        }
        if (state.threshold > state.owners.length) {
            revert ThresholdAboveOwners(safe, state.threshold, state.owners.length);
        }

        address handler = _readAddress(account, uint256(SafeV141.FALLBACK_HANDLER_STORAGE_SLOT));
        if (handler != SafeV141.FALLBACK_HANDLER) revert UnexpectedFallbackHandler(safe, handler);

        address guard = _readAddress(account, uint256(SafeV141.GUARD_STORAGE_SLOT));
        if (guard != address(0)) revert GuardInstalled(safe, guard);

        // One entry is enough to prove the module list is non-empty; the pagination cursor is
        // not needed.
        // slither-disable-next-line unused-return
        (address[] memory modules,) = account.getModulesPaginated(SafeV141.SENTINEL, 1);
        if (modules.length != 0) revert ModuleEnabled(safe, modules[0]);
    }

    function _checkCodeHash(address target, bytes32 expected) private view {
        bytes32 actual = target.codehash;
        if (actual != expected) revert CodeHashMismatch(target, expected, actual);
    }

    function _readAddress(ISafe account, uint256 slot) private view returns (address) {
        bytes memory raw = account.getStorageAt(slot, 1);
        return address(uint160(uint256(bytes32(raw))));
    }
}
