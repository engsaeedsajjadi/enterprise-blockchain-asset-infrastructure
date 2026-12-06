// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import { CheatAddresses, Cheats } from "../script/utils/Cheats.sol";
import { DeployConfig } from "../script/utils/DeployConfig.sol";

/// @dev External wrapper so library reverts can be asserted with expectRevert.
contract DeployConfigHarness {
    function token() external view returns (DeployConfig.TokenParams memory) {
        return DeployConfig.token();
    }

    function system() external view returns (DeployConfig.SystemParams memory) {
        return DeployConfig.system();
    }

    function safeOwners() external view returns (address[] memory) {
        return DeployConfig.safeOwners();
    }

    function safeThreshold() external view returns (uint256) {
        return DeployConfig.safeThreshold();
    }

    function requireDeployableChain() external view {
        DeployConfig.requireDeployableChain();
    }

    function deployedAddress(string memory envName, string memory file)
        external
        view
        returns (address)
    {
        return DeployConfig.deployedAddress(envName, file, ".address");
    }
}

/// @notice Pins the default settings in config/bsc-testnet.json and config/bsc-mainnet.json and
///         the behaviour when values are missing. Update the expected values when the client
///         decides.
contract DeployConfigTest {
    Cheats private constant vm = CheatAddresses.VM;

    DeployConfigHarness private harness;

    function setUp() public {
        vm.chainId(97);
        harness = new DeployConfigHarness();
    }

    function testTokenDefaults() public view {
        DeployConfig.TokenParams memory params = harness.token();
        _true(keccak256(bytes(params.name)) == keccak256("DOLR"));
        _true(keccak256(bytes(params.symbol)) == keccak256("DOLR"));
        _true(params.totalSupply == 10_000_000_000 ether);
    }

    function testSystemDefaults() public view {
        DeployConfig.SystemParams memory s = harness.system();
        _true(s.reserveAsset == address(0)); // testnet deploys a labelled test stablecoin
        _true(s.reserveMinimumUnits == 500);
        _true(s.reserveDepositUnits >= s.reserveMinimumUnits);
        _true(s.reserveLockDays == 365);
        _true(s.liquidityLockDays == 365);
        _true(s.liquidityTokenAmount == 2_000_000_000 ether);
        _true(s.liquidityReserveUnits == 100);
    }

    function testDefaultThresholdIsThree() public view {
        _true(harness.safeThreshold() == 3);
    }

    function testMainnetConfigUsesRealUsdtAndSameLimits() public {
        vm.chainId(56);
        DeployConfig.SystemParams memory s = harness.system();
        _true(s.reserveAsset == 0x55d398326f99059fF775485246999027B3197955);
        _true(s.reserveMinimumUnits == 500);
        _true(harness.token().totalSupply <= 10_000_000_000 ether);
    }

    function testMainnetNeedsExplicitConfirmation() public {
        vm.chainId(56);
        vm.expectRevert(DeployConfig.MainnetNotConfirmed.selector);
        harness.requireDeployableChain();
    }

    function testMissingOwnersFailWithClearError() public {
        // The committed config has no owners until the client provides them.
        vm.expectRevert(DeployConfig.NoSafeOwnersConfigured.selector);
        harness.safeOwners();
    }

    function testRejectsUnknownChain() public {
        vm.chainId(1);
        vm.expectRevert(abi.encodeWithSelector(DeployConfig.NoConfigForChain.selector, 1));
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

    function _true(bool condition) private pure {
        require(condition, "assertion failed");
    }
}
