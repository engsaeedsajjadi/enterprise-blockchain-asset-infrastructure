// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import { CheatAddresses, Cheats } from "../script/utils/Cheats.sol";
import { DeployConfig } from "../script/utils/DeployConfig.sol";

/// @dev External wrapper so library reverts can be asserted with expectRevert.
contract DeployConfigHarness {
    function token() external view returns (DeployConfig.TokenParams memory) {
        return DeployConfig.token();
    }

    function safeOwners() external view returns (address[] memory) {
        return DeployConfig.safeOwners();
    }

    function safeThreshold() external view returns (uint256) {
        return DeployConfig.safeThreshold();
    }

    function deployedAddress(string memory envName, string memory file)
        external
        view
        returns (address)
    {
        return DeployConfig.deployedAddress(envName, file);
    }
}

/// @notice Pins the default deployment settings in config/bsc-testnet.json and the behaviour
///         when values are missing. Update the expected defaults here when the owner decides.
contract DeployConfigTest {
    Cheats private constant vm = CheatAddresses.VM;

    DeployConfigHarness private harness;

    function setUp() public {
        vm.chainId(97);
        harness = new DeployConfigHarness();
    }

    function testTokenDefaultsAreInBaseUnits() public view {
        DeployConfig.TokenParams memory params = harness.token();
        _assertTrue(keccak256(bytes(params.name)) == keccak256("Digital Asset Token"));
        _assertTrue(keccak256(bytes(params.symbol)) == keccak256("DAT"));
        _assertTrue(params.initialSupply == 100_000_000 ether);
        _assertTrue(params.maxSupply == 1_000_000_000 ether);
        _assertTrue(params.initialSupply <= params.maxSupply);
    }

    function testDefaultThresholdMeetsMultisigPolicy() public view {
        _assertTrue(harness.safeThreshold() >= 2);
    }

    function testMissingOwnersFailWithClearError() public {
        // The committed config has no owners until the project owner provides them.
        vm.expectRevert(DeployConfig.NoSafeOwnersConfigured.selector);
        harness.safeOwners();
    }

    function testRejectsConfigForAnotherChain() public {
        vm.chainId(56);
        vm.expectRevert(abi.encodeWithSelector(DeployConfig.ConfigChainMismatch.selector, 97, 56));
        harness.token();
    }

    function testMissingManifestFailsWithClearError() public {
        vm.expectRevert(
            abi.encodeWithSelector(
                DeployConfig.MissingDeployment.selector,
                "safe-not-deployed",
                "deployments/97/safe-not-deployed.json"
            )
        );
        harness.deployedAddress("UNSET_TEST_ADDRESS_VARIABLE", "safe-not-deployed");
    }

    function _assertTrue(bool condition) private pure {
        require(condition, "assertion failed");
    }
}
