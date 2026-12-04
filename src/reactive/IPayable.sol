// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

/// @title Minimal payable-provider interface (system contract / callback proxy).
/// @notice Mirrors the fee-accounting surface documented at dev.reactive.network:
///         reserves are pre-paid fee credit, debt blocks execution, and
///         `depositTo` settles debt first, then adds to reserves.
interface IPayable {
    /// @notice Credits `target_` with reserves paid by the caller (settles its debt first).
    function depositTo(address target_) external payable;

    /// @notice Outstanding fees owed by `target_`.
    function debt(address target_) external view returns (uint256);

    /// @notice Alias of `debt(address)` kept for compatibility.
    function debts(address target_) external view returns (uint256);

    /// @notice Pre-paid fee credit held for `target_`.
    function reserves(address target_) external view returns (uint256);
}
