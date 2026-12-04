// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import { DigitalAssetToken } from "../../contracts/token/DigitalAssetToken.sol";
import { ISafe, ISafeProxyFactory } from "../../contracts/interfaces/ISafe.sol";
import { SafeV141 } from "../../contracts/libraries/SafeV141.sol";
import { DeployToken } from "../../script/DeployToken.s.sol";
import { DeployTreasury } from "../../script/DeployTreasury.s.sol";
import { VerifyContracts } from "../../script/VerifyContracts.s.sol";
import { CheatAddresses, Cheats } from "../../script/utils/Cheats.sol";
import { SafeChecks } from "../../script/utils/SafeChecks.sol";

/// @notice Integration tests against the official Safe v1.4.1 bytecode placed at its canonical
///         BNB Smart Chain addresses. No multisignature logic is mocked: every Safe transaction
///         below is signed by owner keys and checked by the real Safe code.
contract SafeTreasuryIntegrationTest {
    Cheats private constant vm = CheatAddresses.VM;

    uint256 private constant MAX_SUPPLY = 10_000_000 ether;
    uint256 private constant INITIAL_SUPPLY = 1_000_000 ether;
    address private constant ALICE = address(0xA11CE);
    address private constant OUTSIDER = address(0xBAD);

    DeployTreasury private safeDeployer;
    DeployToken private tokenDeployer;
    VerifyContracts private verifier;

    uint256[] private ownerKeys;
    address[] private owners;

    address private treasury;
    address private adminSafe;
    address private minterSafe;
    address private pauserSafe;
    DigitalAssetToken private token;

    function setUp() public {
        vm.chainId(97);
        _etchFixture("SafeL2", SafeV141.SAFE_L2_SINGLETON);
        _etchFixture("SafeProxyFactory", SafeV141.PROXY_FACTORY);
        _etchFixture("CompatibilityFallbackHandler", SafeV141.FALLBACK_HANDLER);

        safeDeployer = new DeployTreasury();
        tokenDeployer = new DeployToken();
        verifier = new VerifyContracts();

        for (uint256 i = 1; i <= 3; ++i) {
            uint256 key = uint256(keccak256(abi.encode("safe-owner", i)));
            ownerKeys.push(key);
            owners.push(vm.addr(key));
        }

        treasury = safeDeployer.deploy(_safeConfig("treasury", 2));
        adminSafe = safeDeployer.deploy(_safeConfig("admin", 2));
        minterSafe = safeDeployer.deploy(_safeConfig("minter", 2));
        pauserSafe = safeDeployer.deploy(_safeConfig("pauser", 2));
        token = tokenDeployer.deploy(_tokenConfig(adminSafe, minterSafe, pauserSafe));
    }

    // ---------------------------------------------------------------- pinned Safe code

    function testFixturesMatchOfficialCodeHashes() public view {
        _assertTrue(SafeV141.SAFE_L2_SINGLETON.codehash == SafeV141.SAFE_L2_SINGLETON_CODEHASH);
        _assertTrue(SafeV141.PROXY_FACTORY.codehash == SafeV141.PROXY_FACTORY_CODEHASH);
        _assertTrue(SafeV141.FALLBACK_HANDLER.codehash == SafeV141.FALLBACK_HANDLER_CODEHASH);
    }

    function testFactoryProducesPinnedProxyRuntime() public view {
        _assertTrue(treasury.codehash == SafeV141.PROXY_RUNTIME_CODEHASH);
    }

    // ---------------------------------------------------------------- DeployTreasury

    function testDeployedSafeHasConfiguredOwnersAndThreshold() public view {
        ISafe safe = ISafe(treasury);
        _assertEq(safe.getThreshold(), 2);
        address[] memory actual = safe.getOwners();
        _assertEq(actual.length, 3);
        for (uint256 i = 0; i < owners.length; ++i) {
            _assertTrue(safe.isOwner(owners[i]));
        }
        _assertTrue(!safe.isOwner(OUTSIDER));
        _assertEq(safe.nonce(), 0);
        SafeChecks.checkSafe(treasury, 2);
    }

    function testRejectsSingleSignatureThreshold() public {
        vm.expectRevert(abi.encodeWithSelector(DeployTreasury.ThresholdBelowPolicy.selector, 1, 2));
        safeDeployer.deploy(_safeConfig("single", 1));
    }

    function testRejectsThresholdAboveOwnerCount() public {
        vm.expectRevert(abi.encodeWithSelector(DeployTreasury.ThresholdAboveOwners.selector, 4, 3));
        safeDeployer.deploy(_safeConfig("too-high", 4));
    }

    function testRejectsDuplicateOwner() public {
        DeployTreasury.Config memory config = _safeConfig("dup", 2);
        config.owners[2] = config.owners[0];
        vm.expectRevert(abi.encodeWithSelector(DeployTreasury.DuplicateOwner.selector, owners[0]));
        safeDeployer.deploy(config);
    }

    function testRejectsContractOwner() public {
        DeployTreasury.Config memory config = _safeConfig("nested", 2);
        config.owners[1] = treasury;
        vm.expectRevert(abi.encodeWithSelector(DeployTreasury.InvalidOwner.selector, treasury));
        safeDeployer.deploy(config);
    }

    function testRejectsInvalidLabel() public {
        vm.expectRevert(abi.encodeWithSelector(DeployTreasury.InvalidLabel.selector, "Treasury"));
        safeDeployer.deploy(_safeConfig("Treasury", 2));
    }

    function testRejectsNonTestnetChain() public {
        vm.chainId(56);
        vm.expectRevert(abi.encodeWithSelector(DeployTreasury.TestnetOnly.selector, 56));
        safeDeployer.deploy(_safeConfig("mainnet", 2));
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
        safeDeployer.deploy(_safeConfig("tampered", 2));
    }

    // ---------------------------------------------------------------- DeployToken

    function testTokenRolesAreHeldOnlyBySafes() public view {
        _assertEq(token.defaultAdmin(), adminSafe);
        _assertTrue(token.hasRole(token.MINTER_ROLE(), minterSafe));
        _assertTrue(token.hasRole(token.PAUSER_ROLE(), pauserSafe));
        _assertEq(token.balanceOf(treasury), INITIAL_SUPPLY);
    }

    function testDeployTokenRejectsKeyAccountAsAdmin() public {
        address eoa = owners[0];
        vm.expectRevert(
            abi.encodeWithSelector(
                SafeChecks.CodeHashMismatch.selector,
                eoa,
                SafeV141.PROXY_RUNTIME_CODEHASH,
                eoa.codehash
            )
        );
        tokenDeployer.deploy(_tokenConfig(eoa, minterSafe, pauserSafe));
    }

    function testDeployTokenRejectsSingleSignatureMinterSafe() public {
        address weakSafe = _deploySafeBypassingPolicy(1, 123);
        vm.expectRevert(
            abi.encodeWithSelector(SafeChecks.ThresholdBelowPolicy.selector, weakSafe, 1, 2)
        );
        tokenDeployer.deploy(_tokenConfig(adminSafe, weakSafe, pauserSafe));
    }

    // ---------------------------------------------------------------- multisig workflows

    function testMinterSafeMintsWithTwoOfThreeSignatures() public {
        bytes memory data = abi.encodeCall(DigitalAssetToken.mint, (treasury, 500 ether));
        _assertTrue(_exec(minterSafe, address(token), 0, data, _keys(0, 2)));
        _assertEq(token.balanceOf(treasury), INITIAL_SUPPLY + 500 ether);
        _assertEq(ISafe(minterSafe).nonce(), 1);
    }

    function testOwnerKeyCannotMintDirectly() public {
        vm.prank(owners[0]);
        vm.expectRevert();
        token.mint(owners[0], 1 ether);
    }

    function testMinterSafeCannotExceedCap() public {
        bytes memory data = abi.encodeCall(DigitalAssetToken.mint, (treasury, MAX_SUPPLY));
        bytes memory sigs1 = _sign(minterSafe, address(token), 0, data, _keys(0, 1));
        vm.expectRevert(bytes("GS013"));
        _execWith(minterSafe, address(token), 0, data, sigs1);
    }

    function testTreasuryTransferWithThresholdSignatures() public {
        bytes memory data = abi.encodeCall(token.transfer, (ALICE, 250 ether));
        _assertTrue(_exec(treasury, address(token), 0, data, _keys(1, 2)));
        _assertEq(token.balanceOf(ALICE), 250 ether);
        _assertEq(token.balanceOf(treasury), INITIAL_SUPPLY - 250 ether);
    }

    function testTreasuryRejectsSingleSignature() public {
        bytes memory data = abi.encodeCall(token.transfer, (ALICE, 1 ether));
        uint256[] memory oneKey = new uint256[](1);
        oneKey[0] = ownerKeys[0];
        bytes memory sigs2 = _sign(treasury, address(token), 0, data, oneKey);
        vm.expectRevert(bytes("GS020"));
        _execWith(treasury, address(token), 0, data, sigs2);
    }

    function testTreasuryRejectsNonOwnerSignature() public {
        bytes memory data = abi.encodeCall(token.transfer, (OUTSIDER, 1 ether));
        uint256[] memory keys = new uint256[](2);
        keys[0] = ownerKeys[0];
        keys[1] = uint256(keccak256("not-an-owner"));
        bytes memory sigs3 = _sign(treasury, address(token), 0, data, keys);
        vm.expectRevert(bytes("GS026"));
        _execWith(treasury, address(token), 0, data, sigs3);
    }

    function testTreasurySignaturesCannotBeReplayed() public {
        bytes memory data = abi.encodeCall(token.transfer, (ALICE, 10 ether));
        bytes memory signatures = _sign(treasury, address(token), 0, data, _keys(0, 1));
        _assertTrue(_execWith(treasury, address(token), 0, data, signatures));

        // Same signatures, next nonce: the recovered signers are no longer owners.
        vm.expectRevert(bytes("GS026"));
        _execWith(treasury, address(token), 0, data, signatures);
        _assertEq(token.balanceOf(ALICE), 10 ether);
    }

    function testTreasuryNativeWithdrawalRequiresThreshold() public {
        vm.deal(treasury, 5 ether);
        uint256[] memory oneKey = new uint256[](1);
        oneKey[0] = ownerKeys[2];
        bytes memory sigs4 = _sign(treasury, ALICE, 1 ether, "", oneKey);
        vm.expectRevert(bytes("GS020"));
        _execWith(treasury, ALICE, 1 ether, "", sigs4);

        _assertTrue(_exec(treasury, ALICE, 2 ether, "", _keys(0, 2)));
        _assertEq(ALICE.balance, 2 ether);
        _assertEq(treasury.balance, 3 ether);
    }

    function testPauserSafePausesAndUnpauses() public {
        _assertTrue(
            _exec(pauserSafe, address(token), 0, abi.encodeCall(token.pause, ()), _keys(0, 1))
        );
        _assertTrue(token.paused());

        bytes memory transfer = abi.encodeCall(token.transfer, (ALICE, 1 ether));
        bytes memory sigs5 = _sign(treasury, address(token), 0, transfer, _keys(0, 1));
        vm.expectRevert(bytes("GS013"));
        _execWith(treasury, address(token), 0, transfer, sigs5);

        _assertTrue(
            _exec(pauserSafe, address(token), 0, abi.encodeCall(token.unpause, ()), _keys(1, 2))
        );
        _assertTrue(!token.paused());
    }

    // ---------------------------------------------------------------- VerifyContracts

    function testVerifierPassesOnExpectedDeployment() public view {
        VerifyContracts.Report memory report = verifier.verify(_verifyConfig());
        _assertEq(report.totalSupply, INITIAL_SUPPLY);
        _assertEq(report.treasuryTokenBalance, INITIAL_SUPPLY);
        _assertEq(report.treasuryThreshold, 2);
        _assertEq(report.treasuryOwnerCount, 3);
        _assertTrue(!report.paused);
    }

    function testVerifierRejectsWrongMetadata() public {
        VerifyContracts.Config memory config = _verifyConfig();
        config.expectedSymbol = "WRONG";
        vm.expectRevert(abi.encodeWithSelector(VerifyContracts.MetadataMismatch.selector, "symbol"));
        verifier.verify(config);
    }

    function testVerifierRejectsExtraRoleGrantedBySafe() public {
        bytes memory grant = abi.encodeCall(token.grantRole, (token.MINTER_ROLE(), adminSafe));
        _assertTrue(_exec(adminSafe, address(token), 0, grant, _keys(0, 1)));

        vm.expectRevert(
            abi.encodeWithSelector(
                VerifyContracts.UnexpectedRole.selector, token.MINTER_ROLE(), adminSafe
            )
        );
        verifier.verify(_verifyConfig());
    }

    function testVerifierRejectsPendingAdminTransfer() public {
        bytes memory begin = abi.encodeCall(token.beginDefaultAdminTransfer, (OUTSIDER));
        _assertTrue(_exec(adminSafe, address(token), 0, begin, _keys(0, 1)));

        vm.expectRevert(
            abi.encodeWithSelector(VerifyContracts.PendingAdminTransfer.selector, OUTSIDER)
        );
        verifier.verify(_verifyConfig());
    }

    function testVerifierRejectsEnabledModule() public {
        address module = address(0xD0D0);
        bytes memory enable = abi.encodeWithSignature("enableModule(address)", module);
        _assertTrue(_exec(treasury, treasury, 0, enable, _keys(0, 1)));

        vm.expectRevert(abi.encodeWithSelector(SafeChecks.ModuleEnabled.selector, treasury, module));
        verifier.verify(_verifyConfig());
    }

    function testVerifierRejectsInstalledGuard() public {
        address guard = address(new AcceptAllGuard());
        bytes memory setGuard = abi.encodeWithSignature("setGuard(address)", guard);
        _assertTrue(_exec(treasury, treasury, 0, setGuard, _keys(1, 2)));

        vm.expectRevert(abi.encodeWithSelector(SafeChecks.GuardInstalled.selector, treasury, guard));
        verifier.verify(_verifyConfig());
    }

    function testVerifierRejectsLoweredThreshold() public {
        bytes memory lower = abi.encodeWithSignature("changeThreshold(uint256)", 1);
        _assertTrue(_exec(treasury, treasury, 0, lower, _keys(0, 2)));

        vm.expectRevert(
            abi.encodeWithSelector(SafeChecks.ThresholdBelowPolicy.selector, treasury, 1, 2)
        );
        verifier.verify(_verifyConfig());
    }

    // ---------------------------------------------------------------- helpers

    function _etchFixture(string memory name, address target) private {
        string memory json = vm.readFile(string.concat("test/fixtures/safe-v1.4.1/", name, ".json"));
        vm.etch(target, vm.parseJsonBytes(json, ".deployedBytecode"));
    }

    function _safeConfig(string memory label, uint256 threshold)
        private
        view
        returns (DeployTreasury.Config memory config)
    {
        config.label = label;
        config.owners = owners;
        config.threshold = threshold;
        config.saltNonce = uint256(keccak256(bytes(label)));
    }

    function _tokenConfig(address admin, address minter, address pauser)
        private
        view
        returns (DeployToken.Config memory config)
    {
        config.name = "Digital Asset Token";
        config.symbol = "DAT";
        config.initialSupply = INITIAL_SUPPLY;
        config.maxSupply = MAX_SUPPLY;
        config.initialRecipient = treasury;
        config.adminSafe = admin;
        config.minterSafe = minter;
        config.pauserSafe = pauser;
    }

    function _verifyConfig() private view returns (VerifyContracts.Config memory config) {
        config.token = token;
        config.adminSafe = adminSafe;
        config.minterSafe = minterSafe;
        config.pauserSafe = pauserSafe;
        config.treasurySafe = treasury;
        config.expectedName = "Digital Asset Token";
        config.expectedSymbol = "DAT";
        config.expectedMaxSupply = MAX_SUPPLY;
        config.deployer = owners[0];
    }

    /// @dev Creates a Safe directly through the factory, skipping DeployTreasury's policy checks,
    ///      to prove downstream scripts still reject it.
    function _deploySafeBypassingPolicy(uint256 threshold, uint256 salt) private returns (address) {
        DeployTreasury.Config memory config = _safeConfig("weak", threshold);
        return ISafeProxyFactory(SafeV141.PROXY_FACTORY)
            .createProxyWithNonce(
                SafeV141.SAFE_L2_SINGLETON, safeDeployer.initializer(config), salt
            );
    }

    function _keys(uint256 a, uint256 b) private view returns (uint256[] memory keys) {
        keys = new uint256[](2);
        keys[0] = ownerKeys[a];
        keys[1] = ownerKeys[b];
    }

    function _exec(
        address safe,
        address to,
        uint256 value,
        bytes memory data,
        uint256[] memory keys
    ) private returns (bool) {
        return _execWith(safe, to, value, data, _sign(safe, to, value, data, keys));
    }

    function _execWith(
        address safe,
        address to,
        uint256 value,
        bytes memory data,
        bytes memory signatures
    ) private returns (bool) {
        return ISafe(safe)
            .execTransaction(
                to,
                value,
                data,
                ISafe.Operation.Call,
                0,
                0,
                0,
                address(0),
                payable(address(0)),
                signatures
            );
    }

    /// @dev Signs the Safe transaction hash for the current nonce with each key and packs the
    ///      signatures in ascending signer order, as Safe requires.
    function _sign(
        address safe,
        address to,
        uint256 value,
        bytes memory data,
        uint256[] memory keys
    ) private view returns (bytes memory packed) {
        bytes32 txHash = _txHash(safe, to, value, data);
        uint256[] memory sorted = _sortBySigner(keys);
        for (uint256 i = 0; i < sorted.length; ++i) {
            packed = bytes.concat(packed, _signOne(sorted[i], txHash));
        }
    }

    function _txHash(address safe, address to, uint256 value, bytes memory data)
        private
        view
        returns (bytes32)
    {
        return ISafe(safe)
            .getTransactionHash(
                to,
                value,
                data,
                ISafe.Operation.Call,
                0,
                0,
                0,
                address(0),
                address(0),
                ISafe(safe).nonce()
            );
    }

    function _signOne(uint256 key, bytes32 digest) private pure returns (bytes memory) {
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(key, digest);
        return abi.encodePacked(r, s, v);
    }

    function _sortBySigner(uint256[] memory keys) private pure returns (uint256[] memory sorted) {
        sorted = new uint256[](keys.length);
        for (uint256 i = 0; i < keys.length; ++i) {
            sorted[i] = keys[i];
        }
        for (uint256 i = 0; i < sorted.length; ++i) {
            for (uint256 j = i + 1; j < sorted.length; ++j) {
                if (vm.addr(sorted[j]) < vm.addr(sorted[i])) {
                    (sorted[i], sorted[j]) = (sorted[j], sorted[i]);
                }
            }
        }
    }

    function _assertTrue(bool condition) private pure {
        require(condition, "assertion failed");
    }

    function _assertEq(uint256 actual, uint256 expected) private pure {
        require(actual == expected, "uint mismatch");
    }

    function _assertEq(address actual, address expected) private pure {
        require(actual == expected, "address mismatch");
    }
}

/// @dev Minimal Safe v1.4.1 transaction guard used only to prove the verifier flags any guard.
contract AcceptAllGuard {
    function checkTransaction(
        address,
        uint256,
        bytes memory,
        uint8,
        uint256,
        uint256,
        uint256,
        address,
        address payable,
        bytes memory,
        address
    ) external pure { }

    function checkAfterExecution(bytes32, bool) external pure { }

    function supportsInterface(bytes4 interfaceId) external pure returns (bool) {
        // Guard interface id (0xe6d7a83a) and ERC-165 (0x01ffc9a7).
        return interfaceId == 0xe6d7a83a || interfaceId == 0x01ffc9a7;
    }
}
