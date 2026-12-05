// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import { CheatAddresses, Cheats } from "./Cheats.sol";

/// @notice Reads deployment settings from config/bsc-testnet.json and earlier deployment
///         manifests, so scripts run with no environment variables beyond the Safe label.
/// @dev Precedence: an environment variable, when set, overrides the config file or manifest.
///      The config holds placeholder values until the project owner decides; changing them means
///      editing the file, not the code.
library DeployConfig {
    // Conventional Foundry name for the cheatcode handle.
    // slither-disable-next-line naming-convention
    Cheats private constant vm = CheatAddresses.VM;

    string internal constant CONFIG_PATH = "config/bsc-testnet.json";
    uint256 private constant TOKEN_UNIT = 1e18;

    error ConfigChainMismatch(uint256 configChainId, uint256 actualChainId);
    error NoSafeOwnersConfigured();
    error MissingDeployment(string label, string manifestPath);

    struct TokenParams {
        string name;
        string symbol;
        uint256 initialSupply;
        uint256 maxSupply;
    }

    function load() internal view returns (string memory json) {
        json = vm.readFile(CONFIG_PATH);
        uint256 configChainId = vm.parseJsonUint(json, ".chainId");
        if (configChainId != block.chainid) {
            revert ConfigChainMismatch(configChainId, block.chainid);
        }
    }

    /// @notice Token parameters in base units. Config values are whole tokens.
    function token() internal view returns (TokenParams memory params) {
        string memory json = load();
        params.name = vm.parseJsonString(json, ".token.name");
        params.symbol = vm.parseJsonString(json, ".token.symbol");
        params.initialSupply = vm.parseJsonUint(json, ".token.initialSupplyTokens") * TOKEN_UNIT;
        params.maxSupply = vm.parseJsonUint(json, ".token.maxSupplyTokens") * TOKEN_UNIT;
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

    /// @notice Folder for manifests. DEPLOYMENTS_DIR lets local rehearsals write elsewhere so
    ///         they can never be mistaken for real testnet records.
    function manifestDir() internal view returns (string memory) {
        string memory base = vm.envOr("DEPLOYMENTS_DIR", string("deployments"));
        return string.concat(base, "/", vm.toString(block.chainid));
    }

    function manifestPath(string memory file) internal view returns (string memory) {
        return string.concat(manifestDir(), "/", file, ".json");
    }

    /// @notice Address from an earlier manifest, unless the given environment variable is set.
    function deployedAddress(string memory envName, string memory file)
        internal
        view
        returns (address)
    {
        address fromEnv = vm.envOr(envName, address(0));
        if (fromEnv != address(0)) return fromEnv;

        string memory path = manifestPath(file);
        if (!vm.exists(path)) revert MissingDeployment(file, path);
        return vm.parseJsonAddress(vm.readFile(path), ".address");
    }
}
