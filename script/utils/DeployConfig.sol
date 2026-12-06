// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import { BscAddresses } from "../../contracts/libraries/BscAddresses.sol";
import { CheatAddresses, Cheats } from "./Cheats.sol";

/// @notice Reads deployment settings from config/bsc-testnet.json (chain 97) or
///         config/bsc-mainnet.json (chain 56) and from earlier deployment manifests.
/// @dev Precedence: an environment variable, when set, overrides the config file or manifest.
///      The config holds placeholder values until the client decides; changing them means
///      editing the file, not the code.
library DeployConfig {
    // Conventional Foundry name for the cheatcode handle.
    // slither-disable-next-line naming-convention
    Cheats private constant vm = CheatAddresses.VM;

    uint256 private constant UNIT = 1e18;

    error ConfigChainMismatch(uint256 configChainId, uint256 actualChainId);
    error NoConfigForChain(uint256 chainId);
    error NoSafeOwnersConfigured();
    error MissingDeployment(string label, string manifestPath);
    error MainnetNotConfirmed();

    /// @notice Value CONFIRM_MAINNET must hold before any script sends a mainnet transaction.
    string internal constant MAINNET_CONFIRMATION = "I-UNDERSTAND-THIS-IS-MAINNET";

    struct TokenParams {
        string name;
        string symbol;
        uint256 totalSupply;
    }

    /// @dev Amounts of the reserve asset are kept in whole units here; scripts scale them by the
    ///      asset's decimals once the asset is known.
    struct SystemParams {
        address reserveAsset;
        uint256 reserveMinimumUnits;
        uint256 reserveDepositUnits;
        uint256 reserveLockDays;
        uint256 liquidityTokenAmount;
        uint256 liquidityReserveUnits;
        uint256 liquidityLockDays;
    }

    function configPath() internal view returns (string memory) {
        if (block.chainid == BscAddresses.TESTNET) return "config/bsc-testnet.json";
        if (block.chainid == BscAddresses.MAINNET) return "config/bsc-mainnet.json";
        revert NoConfigForChain(block.chainid);
    }

    /// @notice Testnet always; mainnet only with the explicit CONFIRM_MAINNET value.
    function requireDeployableChain() internal view {
        if (block.chainid == BscAddresses.TESTNET) return;
        if (block.chainid == BscAddresses.MAINNET) {
            string memory confirmation = vm.envOr("CONFIRM_MAINNET", string(""));
            if (keccak256(bytes(confirmation)) != keccak256(bytes(MAINNET_CONFIRMATION))) {
                revert MainnetNotConfirmed();
            }
            return;
        }
        revert NoConfigForChain(block.chainid);
    }

    function load() internal view returns (string memory json) {
        json = vm.readFile(configPath());
        uint256 configChainId = vm.parseJsonUint(json, ".chainId");
        if (configChainId != block.chainid) {
            revert ConfigChainMismatch(configChainId, block.chainid);
        }
    }

    /// @notice Token parameters; total supply in base units (config value is whole tokens).
    function token() internal view returns (TokenParams memory params) {
        string memory json = load();
        params.name = vm.envOr("TOKEN_NAME", vm.parseJsonString(json, ".token.name"));
        params.symbol = vm.envOr("TOKEN_SYMBOL", vm.parseJsonString(json, ".token.symbol"));
        params.totalSupply = vm.parseJsonUint(json, ".token.totalSupplyTokens") * UNIT;
    }

    function system() internal view returns (SystemParams memory params) {
        string memory json = load();
        string memory asset = vm.parseJsonString(json, ".reserveAsset");
        params.reserveAsset = bytes(asset).length == 0 ? address(0) : vm.parseAddress(asset);
        params.reserveMinimumUnits = vm.parseJsonUint(json, ".reserve.minimumUnits");
        params.reserveDepositUnits = vm.parseJsonUint(json, ".reserve.depositUnits");
        params.reserveLockDays = vm.parseJsonUint(json, ".reserve.lockDays");
        params.liquidityTokenAmount = vm.parseJsonUint(json, ".liquidity.tokenAmountTokens") * UNIT;
        params.liquidityReserveUnits = vm.parseJsonUint(json, ".liquidity.reserveAssetAmountUnits");
        params.liquidityLockDays = vm.parseJsonUint(json, ".liquidity.lockDays");
    }

    /// @notice Safe owners: SAFE_OWNERS (comma-separated) if set, else config `safes.owners`.
    function safeOwners() internal view returns (address[] memory owners) {
        string memory json = load();
        address[] memory configured = vm.parseJsonAddressArray(json, ".safes.owners");
        owners = vm.envOr("SAFE_OWNERS", ",", configured);
        if (owners.length == 0) revert NoSafeOwnersConfigured();
    }

    /// @notice Safe threshold: SAFE_THRESHOLD if set, else config `safes.threshold`.
    function safeThreshold() internal view returns (uint256) {
        return vm.envOr("SAFE_THRESHOLD", vm.parseJsonUint(load(), ".safes.threshold"));
    }

    /// @notice Threshold the configuration requires, ignoring per-run overrides.
    function configuredThreshold() internal view returns (uint256) {
        return vm.parseJsonUint(load(), ".safes.threshold");
    }

    /// @notice Folder for manifests. DEPLOYMENTS_DIR lets local rehearsals write elsewhere so
    ///         they can never be mistaken for real records.
    function manifestDir() internal view returns (string memory) {
        string memory base = vm.envOr("DEPLOYMENTS_DIR", string("deployments"));
        return string.concat(base, "/", vm.toString(block.chainid));
    }

    function manifestPath(string memory file) internal view returns (string memory) {
        return string.concat(manifestDir(), "/", file, ".json");
    }

    function readManifest(string memory file) internal view returns (string memory) {
        string memory path = manifestPath(file);
        if (!vm.exists(path)) revert MissingDeployment(file, path);
        return vm.readFile(path);
    }

    /// @notice Address field from an earlier manifest, unless the environment variable is set.
    function deployedAddress(string memory envName, string memory file, string memory key)
        internal
        view
        returns (address)
    {
        address fromEnv = vm.envOr(envName, address(0));
        if (fromEnv != address(0)) return fromEnv;
        return vm.parseJsonAddress(readManifest(file), key);
    }
}
