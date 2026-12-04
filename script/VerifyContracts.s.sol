// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import { DigitalAssetToken } from "../contracts/token/DigitalAssetToken.sol";
import { SafeV141 } from "../contracts/libraries/SafeV141.sol";
import { CheatAddresses, Cheats, Console } from "./utils/Cheats.sol";
import { DeployConfig } from "./utils/DeployConfig.sol";
import { SafeChecks } from "./utils/SafeChecks.sol";

/// @notice Read-only post-deployment verification of the token and its Safe accounts.
/// @dev Sends no transactions. Run against BSC Testnet (97), or Mainnet (56) for read-only
///      checks, with `forge script script/VerifyContracts.s.sol --rpc-url <rpc>` (no --broadcast).
///      Reverts with a specific error at the first failed check; success means every check passed.
///
///      Scope: this is on-chain configuration evidence, not an audit and not explorer source
///      verification (see DEPLOYMENT.md for `forge verify-contract`). AccessControl roles are not
///      enumerable on-chain, so the script proves the expected holders have their roles and the
///      listed non-holders do not; a complete holder list requires replaying RoleGranted and
///      RoleRevoked events from deployment.
///
///      On BSC Testnet, addresses default to the manifests in deployments/97 and expected values
///      to config/bsc-testnet.json, so the script runs with no variables. Elsewhere (or to
///      override) set: TOKEN_ADDRESS, TOKEN_ADMIN_SAFE, TOKEN_MINTER_SAFE, TOKEN_PAUSER_SAFE,
///      TREASURY_SAFE, EXPECTED_TOKEN_NAME, EXPECTED_TOKEN_SYMBOL, EXPECTED_MAX_SUPPLY.
///      Optional DEPLOYER_ADDRESS is checked to hold no role.
contract VerifyContracts {
    Cheats private constant vm = CheatAddresses.VM;

    error UnsupportedChain(uint256 chainId);
    error NoCode(address target);
    error MetadataMismatch(string field);
    error SupplyMismatch(string field, uint256 expected, uint256 actual);
    error WrongAdmin(address expected, address actual);
    error PendingAdminTransfer(address pendingAdmin);
    error UnexpectedAdminDelay(uint256 delay);
    error MissingRole(bytes32 role, address account);
    error UnexpectedRole(bytes32 role, address account);

    struct Config {
        DigitalAssetToken token;
        address adminSafe;
        address minterSafe;
        address pauserSafe;
        address treasurySafe;
        string expectedName;
        string expectedSymbol;
        uint256 expectedMaxSupply;
        address deployer;
    }

    struct Report {
        uint256 totalSupply;
        uint256 treasuryTokenBalance;
        uint256 treasuryNativeBalance;
        bool paused;
        uint256 treasuryThreshold;
        uint256 treasuryOwnerCount;
    }

    function run() external view returns (Report memory report) {
        report = verify(readConfig());
        Console.log("All verification checks passed.");
        Console.log("Total supply:", report.totalSupply);
        Console.log("Treasury token balance:", report.treasuryTokenBalance);
        Console.log("Treasury native balance:", report.treasuryNativeBalance);
        Console.log("Treasury threshold:", report.treasuryThreshold);
        Console.log("Treasury owners:", report.treasuryOwnerCount);
        Console.log("Paused (1 = yes):", report.paused ? 1 : 0);
    }

    function readConfig() public view returns (Config memory config) {
        config.deployer = vm.envOr("DEPLOYER_ADDRESS", address(0));
        if (block.chainid != 97) {
            // No default config or manifests exist off testnet: every value must be explicit.
            config.token = DigitalAssetToken(vm.envAddress("TOKEN_ADDRESS"));
            config.adminSafe = vm.envAddress("TOKEN_ADMIN_SAFE");
            config.minterSafe = vm.envAddress("TOKEN_MINTER_SAFE");
            config.pauserSafe = vm.envAddress("TOKEN_PAUSER_SAFE");
            config.treasurySafe = vm.envAddress("TREASURY_SAFE");
            config.expectedName = vm.envString("EXPECTED_TOKEN_NAME");
            config.expectedSymbol = vm.envString("EXPECTED_TOKEN_SYMBOL");
            config.expectedMaxSupply = vm.envUint("EXPECTED_MAX_SUPPLY");
            return config;
        }

        DeployConfig.TokenParams memory expected = DeployConfig.token();
        config.token = DigitalAssetToken(DeployConfig.deployedAddress("TOKEN_ADDRESS", "token"));
        config.adminSafe = DeployConfig.deployedAddress("TOKEN_ADMIN_SAFE", "safe-admin");
        config.minterSafe = DeployConfig.deployedAddress("TOKEN_MINTER_SAFE", "safe-minter");
        config.pauserSafe = DeployConfig.deployedAddress("TOKEN_PAUSER_SAFE", "safe-pauser");
        config.treasurySafe = DeployConfig.deployedAddress("TREASURY_SAFE", "safe-treasury");
        config.expectedName = vm.envOr("EXPECTED_TOKEN_NAME", expected.name);
        config.expectedSymbol = vm.envOr("EXPECTED_TOKEN_SYMBOL", expected.symbol);
        config.expectedMaxSupply = vm.envOr("EXPECTED_MAX_SUPPLY", expected.maxSupply);
    }

    function verify(Config memory config) public view returns (Report memory report) {
        if (!SafeV141.isSupportedChain(block.chainid)) revert UnsupportedChain(block.chainid);
        DigitalAssetToken token = config.token;
        if (address(token).code.length == 0) revert NoCode(address(token));

        _checkMetadata(token, config);
        report.totalSupply = _checkSupply(token, config.expectedMaxSupply);
        _checkRoles(token, config);

        SafeChecks.checkInfrastructure();
        SafeChecks.checkSafe(config.adminSafe, SafeV141.MIN_THRESHOLD);
        SafeChecks.checkSafe(config.minterSafe, SafeV141.MIN_THRESHOLD);
        SafeChecks.checkSafe(config.pauserSafe, SafeV141.MIN_THRESHOLD);
        SafeChecks.SafeState memory treasury =
            SafeChecks.checkSafe(config.treasurySafe, SafeV141.MIN_THRESHOLD);

        report.treasuryThreshold = treasury.threshold;
        report.treasuryOwnerCount = treasury.owners.length;
        report.treasuryTokenBalance = token.balanceOf(config.treasurySafe);
        report.treasuryNativeBalance = config.treasurySafe.balance;
        report.paused = token.paused();
    }

    function _checkMetadata(DigitalAssetToken token, Config memory config) private view {
        if (keccak256(bytes(token.name())) != keccak256(bytes(config.expectedName))) {
            revert MetadataMismatch("name");
        }
        if (keccak256(bytes(token.symbol())) != keccak256(bytes(config.expectedSymbol))) {
            revert MetadataMismatch("symbol");
        }
        if (token.decimals() != 18) revert MetadataMismatch("decimals");
    }

    function _checkSupply(DigitalAssetToken token, uint256 expectedMax)
        private
        view
        returns (uint256 totalSupply)
    {
        if (token.maxSupply() != expectedMax) {
            revert SupplyMismatch("maxSupply", expectedMax, token.maxSupply());
        }
        if (token.cap() != expectedMax) revert SupplyMismatch("cap", expectedMax, token.cap());
        totalSupply = token.totalSupply();
        if (totalSupply > expectedMax) {
            revert SupplyMismatch("totalSupply", expectedMax, totalSupply);
        }
        uint256 accounted = token.totalMinted() - token.totalBurned();
        if (accounted != totalSupply) {
            revert SupplyMismatch("minted-burned", totalSupply, accounted);
        }
    }

    function _checkRoles(DigitalAssetToken token, Config memory config) private view {
        bytes32 adminRole = token.DEFAULT_ADMIN_ROLE();
        bytes32 minterRole = token.MINTER_ROLE();
        bytes32 pauserRole = token.PAUSER_ROLE();

        if (token.defaultAdmin() != config.adminSafe) {
            revert WrongAdmin(config.adminSafe, token.defaultAdmin());
        }
        (address pendingAdmin,) = token.pendingDefaultAdmin();
        if (pendingAdmin != address(0)) revert PendingAdminTransfer(pendingAdmin);
        if (token.defaultAdminDelay() != token.DEFAULT_ADMIN_TRANSFER_DELAY()) {
            revert UnexpectedAdminDelay(token.defaultAdminDelay());
        }

        _requireRole(token, minterRole, config.minterSafe);
        _requireRole(token, pauserRole, config.pauserSafe);

        // Separation of duties: each Safe holds only its own role.
        _forbidRole(token, minterRole, config.adminSafe);
        _forbidRole(token, pauserRole, config.adminSafe);
        _forbidRole(token, adminRole, config.minterSafe);
        _forbidRole(token, pauserRole, config.minterSafe);
        _forbidRole(token, adminRole, config.pauserSafe);
        _forbidRole(token, minterRole, config.pauserSafe);

        // The treasury holds assets but no token authority.
        _forbidRole(token, adminRole, config.treasurySafe);
        _forbidRole(token, minterRole, config.treasurySafe);
        _forbidRole(token, pauserRole, config.treasurySafe);

        if (config.deployer != address(0)) {
            _forbidRole(token, adminRole, config.deployer);
            _forbidRole(token, minterRole, config.deployer);
            _forbidRole(token, pauserRole, config.deployer);
        }
    }

    function _requireRole(DigitalAssetToken token, bytes32 role, address account) private view {
        if (!token.hasRole(role, account)) revert MissingRole(role, account);
    }

    function _forbidRole(DigitalAssetToken token, bytes32 role, address account) private view {
        if (token.hasRole(role, account)) revert UnexpectedRole(role, account);
    }
}
