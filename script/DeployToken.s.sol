// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import { DigitalAssetToken } from "../contracts/token/DigitalAssetToken.sol";
import { SafeV141 } from "../contracts/libraries/SafeV141.sol";
import { CheatAddresses, Cheats, Console, ForgeContext } from "./utils/Cheats.sol";
import { DeployConfig } from "./utils/DeployConfig.sol";
import { SafeChecks } from "./utils/SafeChecks.sol";

/// @notice Explicit BSC Testnet-only token deployment script.
/// @dev Never deploys on mainnet. Constructor data comes from the environment; the signer is
///      supplied on the command line (--account, --ledger or --trezor) so no private key is
///      placed in an environment variable. The administrator, minter and pauser must each be a
///      verified Safe v1.4.1 account with a threshold of at least SafeV141.MIN_THRESHOLD, so no
///      single key holds a privileged token role.
///
///      Settings default to config/bsc-testnet.json (token name, symbol, supplies) and to the
///      Safe manifests written by DeployTreasury (admin, minter, pauser; the treasury Safe is the
///      initial recipient). Any of these environment variables overrides its default:
///      TOKEN_NAME, TOKEN_SYMBOL, TOKEN_INITIAL_SUPPLY, TOKEN_MAX_SUPPLY (base units),
///      TOKEN_INITIAL_RECIPIENT, TOKEN_ADMIN_SAFE, TOKEN_MINTER_SAFE, TOKEN_PAUSER_SAFE.
contract DeployToken {
    Cheats private constant vm = CheatAddresses.VM;

    error TestnetOnly(uint256 chainId);

    struct Config {
        string name;
        string symbol;
        uint256 initialSupply;
        uint256 maxSupply;
        address initialRecipient;
        address adminSafe;
        address minterSafe;
        address pauserSafe;
    }

    function run() external returns (DigitalAssetToken deployed) {
        Config memory config = readConfig();
        deployed = deploy(config);
        if (vm.isContext(ForgeContext.SCRIPT_BROADCAST) || vm.isContext(ForgeContext.SCRIPT_RESUME))
        {
            _writeManifest(address(deployed), config);
        }
    }

    /// @notice Checks the role-holder Safes, then deploys. Separate from run() so tests can pass
    ///         configuration directly instead of through process-wide environment variables.
    function deploy(Config memory config) public returns (DigitalAssetToken deployed) {
        if (block.chainid != 97) revert TestnetOnly(block.chainid);

        SafeChecks.checkInfrastructure();
        SafeChecks.checkSafe(config.adminSafe, SafeV141.MIN_THRESHOLD);
        SafeChecks.checkSafe(config.minterSafe, SafeV141.MIN_THRESHOLD);
        SafeChecks.checkSafe(config.pauserSafe, SafeV141.MIN_THRESHOLD);

        vm.startBroadcast();
        deployed = new DigitalAssetToken(
            config.name,
            config.symbol,
            config.initialSupply,
            config.maxSupply,
            config.initialRecipient,
            config.adminSafe,
            config.minterSafe,
            config.pauserSafe
        );
        vm.stopBroadcast();

        Console.log("Token deployed:", address(deployed));
    }

    function readConfig() public view returns (Config memory config) {
        DeployConfig.TokenParams memory defaults = DeployConfig.token();
        config.name = vm.envOr("TOKEN_NAME", defaults.name);
        config.symbol = vm.envOr("TOKEN_SYMBOL", defaults.symbol);
        config.initialSupply = vm.envOr("TOKEN_INITIAL_SUPPLY", defaults.initialSupply);
        config.maxSupply = vm.envOr("TOKEN_MAX_SUPPLY", defaults.maxSupply);
        config.initialRecipient =
            DeployConfig.deployedAddress("TOKEN_INITIAL_RECIPIENT", "safe-treasury");
        config.adminSafe = DeployConfig.deployedAddress("TOKEN_ADMIN_SAFE", "safe-admin");
        config.minterSafe = DeployConfig.deployedAddress("TOKEN_MINTER_SAFE", "safe-minter");
        config.pauserSafe = DeployConfig.deployedAddress("TOKEN_PAUSER_SAFE", "safe-pauser");
    }

    function _writeManifest(address token, Config memory config) private {
        vm.createDir(DeployConfig.manifestDir(), true);

        string memory key = "token";
        vm.serializeString(key, "kind", "token");
        vm.serializeString(key, "contract", "DigitalAssetToken");
        vm.serializeUint(key, "chainId", block.chainid);
        vm.serializeAddress(key, "address", token);
        vm.serializeString(key, "name", config.name);
        vm.serializeString(key, "symbol", config.symbol);
        vm.serializeUint(key, "initialSupply", config.initialSupply);
        vm.serializeUint(key, "maxSupply", config.maxSupply);
        vm.serializeAddress(key, "initialRecipient", config.initialRecipient);
        vm.serializeAddress(key, "adminSafe", config.adminSafe);
        vm.serializeAddress(key, "minterSafe", config.minterSafe);
        vm.serializeAddress(key, "pauserSafe", config.pauserSafe);
        vm.serializeString(
            key, "transactions", "see broadcast/DeployToken.s.sol/<chainId>/run-latest.json"
        );
        string memory json = vm.serializeUint(key, "recordedAtUnixMs", vm.unixTime());

        vm.writeJson(json, DeployConfig.manifestPath("token"));
    }
}
