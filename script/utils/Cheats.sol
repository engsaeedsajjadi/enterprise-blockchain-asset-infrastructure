// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

/// @notice Minimal Foundry cheatcode interface shared by scripts and tests.
/// @dev The project intentionally has no forge-std dependency; only the cheatcodes it uses
///      are declared here. Signatures follow Foundry's Vm interface exactly.
interface Cheats {
    // Environment
    function envAddress(string calldata name) external view returns (address);
    function envAddress(string calldata name, string calldata delimiter)
        external
        view
        returns (address[] memory);
    function envUint(string calldata name) external view returns (uint256);
    function envString(string calldata name) external view returns (string memory);
    function envOr(string calldata name, uint256 defaultValue) external view returns (uint256);
    function envOr(string calldata name, string calldata defaultValue)
        external
        view
        returns (string memory);
    function envOr(string calldata name, address defaultValue) external view returns (address);
    function envOr(string calldata name, string calldata delimiter, address[] calldata defaultValue)
        external
        view
        returns (address[] memory);
    function setEnv(string calldata name, string calldata value) external;

    // Broadcasting and execution context
    function startBroadcast() external;
    function startBroadcast(address signer) external;
    function stopBroadcast() external;
    /// @dev Argument is Foundry's ForgeContext enum; see ForgeContext below.
    function isContext(uint8 context) external view returns (bool);

    // JSON manifests and files
    function serializeAddress(string calldata objectKey, string calldata valueKey, address value)
        external
        returns (string memory);
    function serializeAddress(
        string calldata objectKey,
        string calldata valueKey,
        address[] calldata values
    ) external returns (string memory);
    function serializeUint(string calldata objectKey, string calldata valueKey, uint256 value)
        external
        returns (string memory);
    function serializeString(
        string calldata objectKey,
        string calldata valueKey,
        string calldata value
    ) external returns (string memory);
    function serializeBytes32(string calldata objectKey, string calldata valueKey, bytes32 value)
        external
        returns (string memory);
    function writeJson(string calldata json, string calldata path) external;
    function exists(string calldata path) external view returns (bool);
    function parseAddress(string calldata value) external pure returns (address);
    function keyExistsJson(string calldata json, string calldata key) external view returns (bool);
    function parseJsonString(string calldata json, string calldata key)
        external
        pure
        returns (string memory);
    function parseJsonUint(string calldata json, string calldata key)
        external
        pure
        returns (uint256);
    function parseJsonAddress(string calldata json, string calldata key)
        external
        pure
        returns (address);
    function parseJsonAddressArray(string calldata json, string calldata key)
        external
        pure
        returns (address[] memory);
    function createDir(string calldata path, bool recursive) external;
    function readFile(string calldata path) external view returns (string memory);
    function parseJsonBytes(string calldata json, string calldata key)
        external
        pure
        returns (bytes memory);
    function unixTime() external view returns (uint256 milliseconds);
    function toString(uint256 value) external pure returns (string memory);
    function toString(address value) external pure returns (string memory);

    // Test-only state manipulation
    function etch(address target, bytes calldata code) external;
    function deal(address account, uint256 newBalance) external;
    function warp(uint256 newTimestamp) external;
    function chainId(uint256 newChainId) external;
    function sign(uint256 privateKey, bytes32 digest)
        external
        pure
        returns (uint8 v, bytes32 r, bytes32 s);
    function addr(uint256 privateKey) external pure returns (address);
    function prank(address msgSender) external;
    function expectRevert() external;
    function expectRevert(bytes4 revertData) external;
    function expectRevert(bytes calldata revertData) external;
}

/// @dev Mirrors Foundry's ForgeContext enum ordering.
library ForgeContext {
    uint8 internal constant SCRIPT_BROADCAST = 6;
    uint8 internal constant SCRIPT_RESUME = 7;
}

/// @dev Foundry console logger. Calls go through a low-level staticcall because the logger
///      address has no code, and a high-level Solidity call would revert on the code-size check.
///      On a real chain these calls are no-ops.
library Console {
    address private constant LOGGER = 0x000000000000000000636F6e736F6c652e6c6f67;

    function log(string memory message) internal view {
        _send(abi.encodeWithSignature("log(string)", message));
    }

    function log(string memory message, address value) internal view {
        _send(abi.encodeWithSignature("log(string,address)", message, value));
    }

    function log(string memory message, uint256 value) internal view {
        _send(abi.encodeWithSignature("log(string,uint256)", message, value));
    }

    function log(string memory message, string memory value) internal view {
        _send(abi.encodeWithSignature("log(string,string)", message, value));
    }

    function _send(bytes memory payload) private view {
        // Logging is best-effort and must never change script behaviour, so failure is ignored.
        // slither-disable-next-line low-level-calls,unchecked-lowlevel
        (bool logged,) = LOGGER.staticcall(payload);
        if (!logged) return;
    }
}

library CheatAddresses {
    Cheats internal constant VM = Cheats(address(uint160(uint256(keccak256("hevm cheat code")))));
}
