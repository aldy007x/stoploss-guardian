// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

import { AbstractCallback } from "./reactive/AbstractCallback.sol";
import { IPayable } from "./reactive/IPayable.sol";

/// @title GuardedVault — the position, deployed on Ethereum Sepolia.
/// @notice Holds one user's ETH position. It cannot watch prices itself —
///         nothing on this chain can wake it up — so it trusts exactly one
///         caller path: the Sepolia callback proxy delivering a callback whose
///         injected sender is the StopLossReactive contract on Lasna. When that
///         callback lands, the position closes atomically and the ETH goes
///         straight back to the user.
///
///         Demo scope, stated honestly: the exit leg returns the position to
///         the owner's wallet. In production the same callback would call a
///         DEX swap (ETH -> stablecoin) at this exact point instead; the
///         reactive trigger, authentication, and atomicity are unchanged.
contract GuardedVault is AbstractCallback {
    address public owner;
    uint256 public positionAmount;
    bool public positionOpen;
    int256 public closedAtPrice;
    uint256 public closedAt;

    event PositionOpened(address indexed user, uint256 amount);
    event StopLossExecuted(address indexed user, uint256 amount, int256 price, uint256 timestamp);

    error PositionAlreadyOpen();
    error NoValue();
    error PayoutFailed();

    /// @param callbackProxy_ Ethereum Sepolia callback proxy
    ///        (0xAa14d9Cd0f788Ca23d11805986C1d8bd035D23b4).
    /// @param reactive_ The StopLossReactive contract on Lasna.
    constructor(address callbackProxy_, address reactive_)
        payable
        AbstractCallback(IPayable(callbackProxy_), reactive_)
    {}

    /// @notice Opens the guarded position. One position at a time.
    function deposit() external payable {
        if (positionOpen) revert PositionAlreadyOpen();
        if (msg.value == 0) revert NoValue();
        owner = msg.sender;
        positionAmount = msg.value;
        positionOpen = true;
        emit PositionOpened(msg.sender, msg.value);
    }

    /// @notice The callback. Callable only by the callback proxy, and only
    ///         with StopLossReactive as the injected sender.
    /// @param reactive_ Injected by the network (the payload's first argument
    ///        was address(0) when requested; the network overwrote it).
    /// @param price_ The oracle answer that breached the threshold.
    function executeStopLoss(address reactive_, int256 price_)
        external
        onlyServiceProvider
        onlyCallbackSender(reactive_)
    {
        if (!positionOpen) return; // idempotent: a duplicate callback is a no-op

        address user = owner;
        uint256 amount = positionAmount;
        positionOpen = false;
        positionAmount = 0;
        closedAtPrice = price_;
        closedAt = block.timestamp;

        emit StopLossExecuted(user, amount, price_, block.timestamp);

        (bool ok,) = payable(user).call{ value: amount }("");
        if (!ok) revert PayoutFailed();
    }

    /// @notice Settles any callback-fee debt from this contract's ETH balance.
    function coverDebt() external {
        _coverDebt();
    }
}
