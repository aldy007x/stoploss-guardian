// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

import { IPayable } from "./IPayable.sol";

/// @title Interface for the Reactive Network system contract.
/// @notice Mirrors ISystemContract from the official reactive-lib-omni:
///         subscriptions, plus V_1_0 callback requests. The system contract
///         lives at 0x8888888888888888888888888888888888888888 on both
///         Reactive Mainnet and Lasna Testnet, and also implements IPayable
///         (fee accounting), which is why this interface extends it.
interface ISystemContract is IPayable {
    /// @title List of supported callback configuration versions.
    enum CallbackVersion {
        V_1_0
    }

    /// @title Callback configuration struct for V_1_0 callbacks.
    struct CallbackConfiguration_V_1_0 {
        uint256 chainId;
        address recipient;
        uint64 gasLimit;
        bytes payload;
    }

    /// @notice Subscribes the caller to logs matching all six criteria.
    /// @dev Any topic position left at REACTIVE_IGNORE matches any value.
    function subscribe(
        uint256 chainId_,
        address contract_,
        uint256 topic0_,
        uint256 topic1_,
        uint256 topic2_,
        uint256 topic3_
    ) external;

    /// @notice Removes a subscription matching all six arguments exactly.
    function unsubscribe(
        uint256 chainId_,
        address contract_,
        uint256 topic0_,
        uint256 topic1_,
        uint256 topic2_,
        uint256 topic3_
    ) external;

    /// @notice Requests the posting of a callback in the given version format.
    function requestCallback(CallbackVersion version_, bytes memory config_) external;

    /// @notice Requests the posting of a V_1_0 callback.
    /// @dev The first argument of the payload must be an `address` placeholder
    ///      (pass address(0)): the network overwrites it with the requesting
    ///      reactive contract's address so the recipient can authenticate it.
    function requestCallbackV_1_0(CallbackConfiguration_V_1_0 memory config_) external;
}
