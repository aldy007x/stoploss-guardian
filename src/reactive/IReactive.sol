// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

/// @title Normalized form of an EVM log, delivered to reactive contracts.
/// @notice Field-for-field the `LogRecord` struct documented at
///         dev.reactive.network/reactive-contracts. `data` holds the ABI-encoded
///         non-indexed parameters only; `opCode` is how many topics the original
///         log had; `blockHash` and `txHash` are uint256, not bytes32.
struct LogRecord {
    uint256 chainId;
    address contractAddress;
    uint256 topic0;
    uint256 topic1;
    uint256 topic2;
    uint256 topic3;
    bytes data;
    uint256 blockNumber;
    uint256 opCode;
    uint256 blockHash;
    uint256 txHash;
    uint256 logIndex;
}

/// @title Interface every reactive contract implements.
interface IReactive {
    /// @notice Called by the system contract when a subscribed log appears.
    function react(LogRecord memory log_) external;
}
