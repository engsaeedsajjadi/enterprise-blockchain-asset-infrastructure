// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import { ISafe, ISafeProxyFactory } from "../contracts/interfaces/ISafe.sol";
import { SafeV141 } from "../contracts/libraries/SafeV141.sol";
import { CheatAddresses, Cheats, Console, ForgeContext } from "./utils/Cheats.sol";
import { DeployConfig } from "./utils/DeployConfig.sol";
import { SafeChecks } from "./utils/SafeChecks.sol";

/// @notice Deploys one Safe v1.4.1 account (SafeL2) through the official canonical factory on
///         BNB Smart Chain. Used for the treasury Safe (3-of-5 by default). Testnet always;
///         mainnet only with CONFIRM_MAINNET=I-UNDERSTAND-THIS-IS-MAINNET.
/// @dev No custom multisignature logic is deployed. The script refuses to run unless the
///      canonical factory, singleton and fallback handler match the pinned official code hashes,
///      and it re-checks the created Safe before returning.
///
///      Settings (environment variable, else config/bsc-testnet.json or bsc-mainnet.json):
///        SAFE_LABEL       required; lowercase label, normally "treasury"
///        SAFE_OWNERS      comma-separated owners; default `safes.owners` in the config
///        SAFE_THRESHOLD   required confirmations; default `safes.threshold` (at least 2)
///        SAFE_SALT_NONCE  optional; defaults to uint256(keccak256(label))
///      The signer is supplied on the command line (--account, --ledger or --trezor); no key is
///      read from the environment.
contract DeployTreasury {
    Cheats private constant vm = CheatAddresses.VM;

    error InvalidLabel(string label);
    error NoOwners();
    error InvalidOwner(address owner);
    error DuplicateOwner(address owner);
    error ThresholdBelowPolicy(uint256 threshold, uint256 minimum);
    error ThresholdAboveOwners(uint256 threshold, uint256 owners);
    error OwnerSetMismatch(address safe);

    struct Config {
        string label;
        address[] owners;
        uint256 threshold;
        uint256 saltNonce;
    }

    function run() external returns (address safe) {
        Config memory config = readConfig();
        safe = deploy(config);
        if (_isBroadcast()) _writeManifest(safe, config);
    }

    /// @notice Validates, deploys and re-checks one Safe. Separate from run() so tests can pass
    ///         configuration directly instead of through process-wide environment variables.
    function deploy(Config memory config) public returns (address safe) {
        validate(config);

        vm.startBroadcast();
        safe = ISafeProxyFactory(SafeV141.PROXY_FACTORY)
            .createProxyWithNonce(SafeV141.SAFE_L2_SINGLETON, initializer(config), config.saltNonce);
        vm.stopBroadcast();

        _postCheck(safe, config);
        Console.log("Safe deployed:", safe);
        Console.log("Label:", config.label);
        Console.log("Threshold:", config.threshold);
    }

    function readConfig() public view returns (Config memory config) {
        config.label = vm.envString("SAFE_LABEL");
        config.owners = DeployConfig.safeOwners();
        config.threshold = DeployConfig.safeThreshold();
        config.saltNonce = vm.envOr("SAFE_SALT_NONCE", uint256(keccak256(bytes(config.label))));
    }

    /// @notice Validates chain, pinned Safe code and the owner/threshold policy.
    /// @dev Owners must be externally owned accounts (optionally EIP-7702 delegated) so every
    ///      signer is an accountable key holder; contract owners such as nested Safes need a
    ///      separately reviewed change.
    function validate(Config memory config) public view {
        DeployConfig.requireDeployableChain();
        _validateLabel(config.label);
        SafeChecks.checkInfrastructure();

        uint256 count = config.owners.length;
        if (count == 0) revert NoOwners();
        for (uint256 i = 0; i < count; ++i) {
            address owner = config.owners[i];
            if (owner == address(0) || owner == SafeV141.SENTINEL || !_isKeyAccount(owner)) {
                revert InvalidOwner(owner);
            }
            for (uint256 j = 0; j < i; ++j) {
                if (config.owners[j] == owner) revert DuplicateOwner(owner);
            }
        }
        if (config.threshold < SafeV141.MIN_THRESHOLD) {
            revert ThresholdBelowPolicy(config.threshold, SafeV141.MIN_THRESHOLD);
        }
        if (config.threshold > count) revert ThresholdAboveOwners(config.threshold, count);
    }

    /// @notice Safe.setup calldata: no setup delegatecall, canonical fallback handler, no payment.
    function initializer(Config memory config) public pure returns (bytes memory) {
        return abi.encodeCall(
            ISafe.setup,
            (
                config.owners,
                config.threshold,
                address(0),
                bytes(""),
                SafeV141.FALLBACK_HANDLER,
                address(0),
                0,
                payable(address(0))
            )
        );
    }

    function _postCheck(address safe, Config memory config) private view {
        SafeChecks.SafeState memory state = SafeChecks.checkSafe(safe, SafeV141.MIN_THRESHOLD);
        if (state.threshold != config.threshold || state.owners.length != config.owners.length) {
            revert OwnerSetMismatch(safe);
        }
        for (uint256 i = 0; i < config.owners.length; ++i) {
            if (!ISafe(safe).isOwner(config.owners[i])) revert OwnerSetMismatch(safe);
        }
    }

    /// @dev True for an account without code, or one whose code is only an EIP-7702 delegation
    ///      designator (0xef0100 || address), which is still controlled by its own key.
    function _isKeyAccount(address account) private view returns (bool) {
        bytes memory code = account.code;
        if (code.length == 0) return true;
        return code.length == 23 && code[0] == 0xef && code[1] == 0x01 && code[2] == 0x00;
    }

    function _validateLabel(string memory label) private pure {
        bytes memory raw = bytes(label);
        if (raw.length == 0 || raw.length > 32) revert InvalidLabel(label);
        for (uint256 i = 0; i < raw.length; ++i) {
            bytes1 c = raw[i];
            bool ok = (c >= 0x61 && c <= 0x7a) || (c >= 0x30 && c <= 0x39) || c == 0x2d;
            if (!ok) revert InvalidLabel(label);
        }
    }

    function _isBroadcast() private view returns (bool) {
        return
            vm.isContext(ForgeContext.SCRIPT_BROADCAST) || vm.isContext(ForgeContext.SCRIPT_RESUME);
    }

    function _writeManifest(address safe, Config memory config) private {
        vm.createDir(DeployConfig.manifestDir(), true);

        string memory key = "safe";
        vm.serializeString(key, "kind", "safe");
        vm.serializeString(key, "label", config.label);
        vm.serializeUint(key, "chainId", block.chainid);
        vm.serializeAddress(key, "address", safe);
        vm.serializeAddress(key, "owners", config.owners);
        vm.serializeUint(key, "threshold", config.threshold);
        vm.serializeUint(key, "saltNonce", config.saltNonce);
        vm.serializeString(key, "safeVersion", SafeV141.VERSION);
        vm.serializeAddress(key, "singleton", SafeV141.SAFE_L2_SINGLETON);
        vm.serializeAddress(key, "proxyFactory", SafeV141.PROXY_FACTORY);
        vm.serializeAddress(key, "fallbackHandler", SafeV141.FALLBACK_HANDLER);
        vm.serializeString(
            key, "transactions", "see broadcast/DeployTreasury.s.sol/<chainId>/run-latest.json"
        );
        string memory json = vm.serializeUint(key, "recordedAtUnixMs", vm.unixTime());

        vm.writeJson(json, DeployConfig.manifestPath(string.concat("safe-", config.label)));
    }
}
