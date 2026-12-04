// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

import { ISystemContract } from "../../src/reactive/ISystemContract.sol";
import { IReactive, LogRecord } from "../../src/reactive/IReactive.sol";

/// @title SimSystem — LOCAL SIMULATION ONLY. Never deployed to a real network.
/// @notice Stands in for the Reactive system contract in the local two-anvil
///         simulation: its code is copied to 0x8888...8888 on the "Lasna"
///         anvil (anvil_setCode), so the reactive contract under test talks to
///         the real system address with the real ABI. Stateless by design —
///         subscriptions and callback requests are emitted as events, and the
///         Python relayer (scripts/simulate.py) performs the network's
///         delivery role: reading the origin log, invoking `react()` via
///         `deliverReact`, and carrying the requested callback to the
///         destination anvil. Fee accounting is stubbed to zero debt, which
///         matches a fully reserve-funded deployment.
contract SimSystem {
    event Subscribed(uint256 chainId, address contractAddress, uint256 topic0, address subscriber);
    event CallbackRequested(uint256 chainId, address recipient, uint64 gasLimit, bytes payload);
    event ReservesFunded(address target, uint256 value);

    function subscribe(uint256 chainId_, address contract_, uint256 topic0_, uint256, uint256, uint256) external {
        emit Subscribed(chainId_, contract_, topic0_, msg.sender);
    }

    function unsubscribe(uint256, address, uint256, uint256, uint256, uint256) external {}

    function requestCallbackV_1_0(ISystemContract.CallbackConfiguration_V_1_0 memory config_) external {
        emit CallbackRequested(config_.chainId, config_.recipient, config_.gasLimit, config_.payload);
    }

    function depositTo(address target_) external payable {
        emit ReservesFunded(target_, msg.value);
    }

    function debt(address) external pure returns (uint256) {
        return 0;
    }

    function debts(address) external pure returns (uint256) {
        return 0;
    }

    function reserves(address) external pure returns (uint256) {
        return 0;
    }

    /// @notice Simulation-only helper (NOT part of the real system contract):
    ///         delivers a LogRecord to the target, so the target's `react()`
    ///         sees msg.sender == 0x8888...8888.
    function deliverReact(address target_, LogRecord calldata rec_) external {
        IReactive(target_).react(rec_);
    }
}
