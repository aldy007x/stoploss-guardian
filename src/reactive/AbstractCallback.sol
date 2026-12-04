// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

import { AbstractPayer } from "./AbstractPayer.sol";
import { IPayable } from "./IPayable.sol";

/// @title Base for callback contracts (destination-chain side of the loop).
/// @notice A callback method is authenticated twice: the caller must be the
///         chain's callback proxy (`onlyServiceProvider`), and the `address`
///         the network injected as the payload's first argument must be the
///         authorized reactive contract (`onlyCallbackSender`). The reactive
///         contract's address is baked in immutably — getting it wrong at
///         deployment is unrecoverable, which is why the reactive contract is
///         always deployed first.
abstract contract AbstractCallback is AbstractPayer {
    /// @notice The injected sender is not the authorized reactive contract.
    error CallbackNotAuthorized(address sender_);

    /// @notice The reactive contract authorized to trigger this contract.
    address public immutable _CALLBACK_SENDER;

    constructor(IPayable callbackProxy_, address callbackSender_) AbstractPayer(callbackProxy_) {
        _CALLBACK_SENDER = callbackSender_;
    }

    /// @notice Guards a callback method by its injected first argument.
    modifier onlyCallbackSender(address reactive_) {
        if (reactive_ != _CALLBACK_SENDER) {
            revert CallbackNotAuthorized(reactive_);
        }
        _;
    }
}
