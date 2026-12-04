// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import { DigitalAssetToken } from "../contracts/token/DigitalAssetToken.sol";

interface VmDeploy {
    function envAddress(string calldata name) external view returns (address);
    function envString(string calldata name) external view returns (string memory);
    function envUint(string calldata name) external view returns (uint256);
    function startBroadcast(uint256 privateKey) external;
    function stopBroadcast() external;
}

/// @notice Explicit BSC Testnet-only token deployment script.
/// @dev This script never deploys on mainnet and reads all constructor data from environment.
contract DeployToken {
    VmDeploy private constant vm =
        VmDeploy(address(uint160(uint256(keccak256("hevm cheat code")))));

    function run() external returns (DigitalAssetToken deployed) {
        require(block.chainid == 97, "BSC testnet (97) only");

        uint256 deployerKey = vm.envUint("DEPLOYER_PRIVATE_KEY");
        string memory tokenName = vm.envString("TOKEN_NAME");
        string memory tokenSymbol = vm.envString("TOKEN_SYMBOL");
        uint256 initialSupply = vm.envUint("TOKEN_INITIAL_SUPPLY");
        uint256 maximumSupply = vm.envUint("TOKEN_MAX_SUPPLY");
        address initialRecipient = vm.envAddress("TOKEN_INITIAL_RECIPIENT");
        address adminSafe = vm.envAddress("TOKEN_ADMIN_SAFE");
        address minterSafe = vm.envAddress("TOKEN_MINTER_SAFE");
        address pauserSafe = vm.envAddress("TOKEN_PAUSER_SAFE");

        vm.startBroadcast(deployerKey);
        deployed = new DigitalAssetToken(
            tokenName,
            tokenSymbol,
            initialSupply,
            maximumSupply,
            initialRecipient,
            adminSafe,
            minterSafe,
            pauserSafe
        );
        vm.stopBroadcast();
    }
}
