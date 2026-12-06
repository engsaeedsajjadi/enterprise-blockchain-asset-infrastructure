// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import { ISafe, ISafeProxyFactory } from "../../contracts/interfaces/ISafe.sol";
import { SafeV141 } from "../../contracts/libraries/SafeV141.sol";
import { DeployTreasury } from "../../script/DeployTreasury.s.sol";
import { DeployConfig } from "../../script/utils/DeployConfig.sol";
import { SafeChecks } from "../../script/utils/SafeChecks.sol";
import { ChainFixtures } from "../utils/ChainFixtures.sol";

/// @notice DeployTreasury against official Safe v1.4.1 bytecode: 3-of-5 treasury creation,
///         policy rejections and the multisignature rules the treasury depends on.
contract TreasurySafeTest is ChainFixtures {
    address private constant OUTSIDER = address(0xBAD);

    DeployTreasury private deployer;
    address private treasury;

    function setUp() public {
        _installChain();
        _makeOwners(5);
        deployer = new DeployTreasury();
        treasury = deployer.deploy(_config("treasury", 3));
    }

    // ---------------------------------------------------------------- pinned Safe code

    function testFixturesMatchOfficialCodeHashes() public view {
        _true(SafeV141.SAFE_L2_SINGLETON.codehash == SafeV141.SAFE_L2_SINGLETON_CODEHASH);
        _true(SafeV141.PROXY_FACTORY.codehash == SafeV141.PROXY_FACTORY_CODEHASH);
        _true(SafeV141.FALLBACK_HANDLER.codehash == SafeV141.FALLBACK_HANDLER_CODEHASH);
        _true(treasury.codehash == SafeV141.PROXY_RUNTIME_CODEHASH);
    }

    function testTreasuryIsThreeOfFive() public view {
        ISafe safe = ISafe(treasury);
        _eq(safe.getThreshold(), 3);
        _eq(safe.getOwners().length, 5);
        for (uint256 i = 0; i < 5; ++i) {
            _true(safe.isOwner(owners[i]));
        }
        _true(!safe.isOwner(OUTSIDER));
        SafeChecks.checkSafe(treasury, 3);
    }

    // ---------------------------------------------------------------- policy rejections

    function testRejectsSingleSignatureThreshold() public {
        vm.expectRevert(abi.encodeWithSelector(DeployTreasury.ThresholdBelowPolicy.selector, 1, 2));
        deployer.deploy(_config("single", 1));
    }

    function testRejectsThresholdAboveOwnerCount() public {
        vm.expectRevert(abi.encodeWithSelector(DeployTreasury.ThresholdAboveOwners.selector, 6, 5));
        deployer.deploy(_config("too-high", 6));
    }

    function testRejectsDuplicateOwner() public {
        DeployTreasury.Config memory config = _config("dup", 3);
        config.owners[4] = config.owners[0];
        vm.expectRevert(abi.encodeWithSelector(DeployTreasury.DuplicateOwner.selector, owners[0]));
        deployer.deploy(config);
    }

    function testRejectsContractOwner() public {
        DeployTreasury.Config memory config = _config("nested", 3);
        config.owners[1] = treasury;
        vm.expectRevert(abi.encodeWithSelector(DeployTreasury.InvalidOwner.selector, treasury));
        deployer.deploy(config);
    }

    function testRejectsInvalidLabel() public {
        vm.expectRevert(abi.encodeWithSelector(DeployTreasury.InvalidLabel.selector, "Treasury"));
        deployer.deploy(_config("Treasury", 3));
    }

    function testRejectsMainnetWithoutConfirmation() public {
        vm.chainId(56);
        vm.expectRevert(DeployConfig.MainnetNotConfirmed.selector);
        deployer.deploy(_config("mainnet", 3));
    }

    function testRejectsUnsupportedChain() public {
        vm.chainId(1);
        vm.expectRevert(abi.encodeWithSelector(DeployConfig.NoConfigForChain.selector, 1));
        deployer.deploy(_config("ethereum", 3));
    }

    function testRejectsTamperedFactoryCode() public {
        bytes memory fake = hex"6000";
        vm.etch(SafeV141.PROXY_FACTORY, fake);
        vm.expectRevert(
            abi.encodeWithSelector(
                SafeChecks.CodeHashMismatch.selector,
                SafeV141.PROXY_FACTORY,
                SafeV141.PROXY_FACTORY_CODEHASH,
                keccak256(fake)
            )
        );
        deployer.deploy(_config("tampered", 3));
    }

    // ---------------------------------------------------------------- 3-of-5 execution rules

    function testThreeSignaturesMoveFunds() public {
        vm.deal(treasury, 5 ether);
        _true(_exec(treasury, OUTSIDER, 1 ether, "", _keys(_idx(0, 2, 4))));
        _eq(OUTSIDER.balance, 1 ether);
    }

    function testTwoSignaturesAreNotEnough() public {
        vm.deal(treasury, 5 ether);
        bytes memory sigs = _sign(treasury, OUTSIDER, 1 ether, "", _keys(_idx(0, 1)));
        vm.expectRevert(bytes("GS020"));
        _execWith(treasury, OUTSIDER, 1 ether, "", sigs);
    }

    function testNonOwnerSignatureIsRejected() public {
        vm.deal(treasury, 5 ether);
        uint256[] memory keys = _keys(_idx(0, 1, 2));
        keys[2] = uint256(keccak256("not-an-owner"));
        bytes memory sigs = _sign(treasury, OUTSIDER, 1 ether, "", keys);
        vm.expectRevert(bytes("GS026"));
        _execWith(treasury, OUTSIDER, 1 ether, "", sigs);
    }

    function testSignaturesCannotBeReplayed() public {
        vm.deal(treasury, 5 ether);
        bytes memory sigs = _sign(treasury, OUTSIDER, 1 ether, "", _keys(_idx(1, 2, 3)));
        _true(_execWith(treasury, OUTSIDER, 1 ether, "", sigs));
        vm.expectRevert(bytes("GS026"));
        _execWith(treasury, OUTSIDER, 1 ether, "", sigs);
        _eq(OUTSIDER.balance, 1 ether);
    }

    function testDownstreamChecksRejectWeakSafe() public {
        DeployTreasury.Config memory config = _config("weak", 1);
        address weak = ISafeProxyFactory(SafeV141.PROXY_FACTORY)
            .createProxyWithNonce(SafeV141.SAFE_L2_SINGLETON, deployer.initializer(config), 77);
        vm.expectRevert(
            abi.encodeWithSelector(SafeChecks.ThresholdBelowPolicy.selector, weak, 1, 3)
        );
        this.checkSafe(weak, 3);
    }

    /// @dev External wrapper so a library revert can be asserted with expectRevert.
    function checkSafe(address safe, uint256 minThreshold) external view {
        SafeChecks.checkSafe(safe, minThreshold);
    }

    function _config(string memory label, uint256 threshold)
        private
        view
        returns (DeployTreasury.Config memory config)
    {
        config.label = label;
        config.owners = owners;
        config.threshold = threshold;
        config.saltNonce = uint256(keccak256(bytes(label)));
    }
}
