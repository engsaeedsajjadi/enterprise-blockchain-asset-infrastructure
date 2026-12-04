// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import { DigitalAssetToken } from "../contracts/token/DigitalAssetToken.sol";
import { SafeV141 } from "../contracts/libraries/SafeV141.sol";
import { CheatAddresses, Cheats, Console, ForgeContext } from "./utils/Cheats.sol";
import { SafeChecks } from "./utils/SafeChecks.sol";

/// @notice Explicit BSC Testnet-only token deployment script.
/// @dev Never deploys on mainnet. Constructor data comes from the environment; the signer is
///      supplied on the command line (--account, --ledger or --trezor) so no private key is
///      placed in an environment variable. The administrator, minter and pauser must each be a
///      verified Safe v1.4.1 account with a threshold of at least SafeV141.MIN_THRESHOLD, so no
///      single key holds a privileged token role.
///
///      Environment: TOKEN_NAME, TOKEN_SYMBOL, TOKEN_INITIAL_SUPPLY, TOKEN_MAX_SUPPLY (base
///      units), TOKEN_INITIAL_RECIPIENT, TOKEN_ADMIN_SAFE, TOKEN_MINTER_SAFE, TOKEN_PAUSER_SAFE.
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
        config.name = vm.envString("TOKEN_NAME");
        config.symbol = vm.envString("TOKEN_SYMBOL");
        config.initialSupply = vm.envUint("TOKEN_INITIAL_SUPPLY");
        config.maxSupply = vm.envUint("TOKEN_MAX_SUPPLY");
        config.initialRecipient = vm.envAddress("TOKEN_INITIAL_RECIPIENT");
        config.adminSafe = vm.envAddress("TOKEN_ADMIN_SAFE");
        config.minterSafe = vm.envAddress("TOKEN_MINTER_SAFE");
        config.pauserSafe = vm.envAddress("TOKEN_PAUSER_SAFE");
    }

    function _writeManifest(address token, Config memory config) private {
        string memory dir = string.concat("deployments/", vm.toString(block.chainid));
        vm.createDir(dir, true);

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

        vm.writeJson(json, string.concat(dir, "/token.json"));
    }
}
