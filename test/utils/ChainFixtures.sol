// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import { ISafe } from "../../contracts/interfaces/ISafe.sol";
import { BscAddresses } from "../../contracts/libraries/BscAddresses.sol";
import { SafeV141 } from "../../contracts/libraries/SafeV141.sol";
import { CheatAddresses, Cheats } from "../../script/utils/Cheats.sol";

/// @notice Shared test setup: real Safe v1.4.1 bytecode and a real Uniswap-V2 AMM (the code
///         PancakeSwap V2 forked; identical interface) placed at the official BSC Testnet
///         addresses, plus helpers for signing Safe transactions with owner keys.
abstract contract ChainFixtures {
    Cheats internal constant vm = CheatAddresses.VM;

    uint256[] internal ownerKeys;
    address[] internal owners;

    function _installChain() internal {
        vm.chainId(BscAddresses.TESTNET);
        _etchFixture("safe-v1.4.1/SafeL2", SafeV141.SAFE_L2_SINGLETON);
        _etchFixture("safe-v1.4.1/SafeProxyFactory", SafeV141.PROXY_FACTORY);
        _etchFixture("safe-v1.4.1/CompatibilityFallbackHandler", SafeV141.FALLBACK_HANDLER);
        _installAmm();
    }

    function _makeOwners(uint256 count) internal {
        for (uint256 i = 1; i <= count; ++i) {
            uint256 key = uint256(keccak256(abi.encode("safe-owner", i)));
            ownerKeys.push(key);
            owners.push(vm.addr(key));
        }
    }

    /// @dev Factory runtime is copied to the official factory address. The router is constructed
    ///      with that address baked in as an immutable, then copied to the official router address.
    function _installAmm() private {
        address factory = _create(
            bytes.concat(_creationCode("uniswap-v2/UniswapV2Factory"), abi.encode(address(this)))
        );
        vm.etch(BscAddresses.PANCAKE_V2_FACTORY_TESTNET, factory.code);

        address weth = _create(_creationCode("uniswap-v2/WETH9"));
        address router = _create(
            bytes.concat(
                _creationCode("uniswap-v2/UniswapV2Router02"),
                abi.encode(BscAddresses.PANCAKE_V2_FACTORY_TESTNET, weth)
            )
        );
        vm.etch(BscAddresses.PANCAKE_V2_ROUTER_TESTNET, router.code);
    }

    function _etchFixture(string memory name, address target) private {
        string memory json = vm.readFile(string.concat("test/fixtures/", name, ".json"));
        vm.etch(target, vm.parseJsonBytes(json, ".deployedBytecode"));
    }

    function _creationCode(string memory name) private view returns (bytes memory) {
        string memory json = vm.readFile(string.concat("test/fixtures/", name, ".json"));
        return vm.parseJsonBytes(json, ".bytecode");
    }

    function _create(bytes memory code) private returns (address deployed) {
        assembly ("memory-safe") {
            deployed := create(0, add(code, 0x20), mload(code))
        }
        require(deployed != address(0), "fixture deployment failed");
    }

    // ---------------------------------------------------------------- Safe signing

    function _keys(uint256[] memory indexes) internal view returns (uint256[] memory keys) {
        keys = new uint256[](indexes.length);
        for (uint256 i = 0; i < indexes.length; ++i) {
            keys[i] = ownerKeys[indexes[i]];
        }
    }

    function _idx(uint256 a, uint256 b) internal pure returns (uint256[] memory r) {
        r = new uint256[](2);
        r[0] = a;
        r[1] = b;
    }

    function _idx(uint256 a, uint256 b, uint256 c) internal pure returns (uint256[] memory r) {
        r = new uint256[](3);
        r[0] = a;
        r[1] = b;
        r[2] = c;
    }

    function _exec(
        address safe,
        address to,
        uint256 value,
        bytes memory data,
        uint256[] memory keys
    ) internal returns (bool) {
        return _execWith(safe, to, value, data, _sign(safe, to, value, data, keys));
    }

    function _execWith(
        address safe,
        address to,
        uint256 value,
        bytes memory data,
        bytes memory signatures
    ) internal returns (bool) {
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
    ) internal view returns (bytes memory packed) {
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

    // ---------------------------------------------------------------- assertions

    function _true(bool condition) internal pure {
        require(condition, "assertion failed");
    }

    function _eq(uint256 actual, uint256 expected) internal pure {
        require(actual == expected, "uint mismatch");
    }

    function _eq(address actual, address expected) internal pure {
        require(actual == expected, "address mismatch");
    }
}
