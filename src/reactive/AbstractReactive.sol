// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

import { AbstractPayer } from "./AbstractPayer.sol";
import { ISystemContract } from "./ISystemContract.sol";
import { IReactive, LogRecord } from "./IReactive.sol";

/// @title Base for reactive contracts (Lasna side of the loop).
/// @notice The system contract is the service provider: it alone may call
///         `react()`, and it pulls reactive-transaction fees via `pay()`.
abstract contract AbstractReactive is AbstractPayer, IReactive {
    /// @notice Address of the system contract in the reactive network.
    ISystemContract internal constant SYSTEM =
        ISystemContract(0x8888888888888888888888888888888888888888);

    /// @notice Wildcard topic value for event subscriptions.
    uint256 internal constant REACTIVE_IGNORE =
        0xa65f96fc951c35ead38878e0f0b7a3c744a6f5ccc1476b313353ce31712313ad;

    constructor() AbstractPayer(SYSTEM) {}

    /// @notice Guards methods that should only be called by the system contract.
    modifier onlySystem() {
        _onlyServiceProvider();
        _;
    }

    /// @inheritdoc IReactive
    function react(LogRecord memory log_) external virtual override;
}
