// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

import { AbstractReactive } from "./reactive/AbstractReactive.sol";
import { ISystemContract } from "./reactive/ISystemContract.sol";
import { LogRecord } from "./reactive/IReactive.sol";

/// @title StopLossReactive — the always-on watcher, deployed on Lasna.
/// @notice Subscribes to the price oracle's `AnswerUpdated` event on Ethereum
///         Sepolia. When an answer lands below the owner's threshold, it fires
///         exactly one authenticated callback to the GuardedVault on Sepolia,
///         which closes the position. No keeper, no bot, no server: this
///         contract *is* the automation, and it can only ever be woken by the
///         Reactive Network's system contract delivering a matching log.
contract StopLossReactive is AbstractReactive {
    /// @notice Ethereum Sepolia chain id — origin and destination of the loop.
    uint256 public constant ORIGIN_CHAIN_ID = 11155111;

    /// @notice topic0 of `AnswerUpdated(int256,uint256,uint256)`.
    uint256 public constant ANSWER_UPDATED_TOPIC0 =
        0x0559884fd3a460db3073b7fc896cc77986f16e378210ded43186175bf646fc5f;

    /// @notice Gas forwarded to the vault's callback (minimum allowed: 100,000).
    uint64 public constant CALLBACK_GAS_LIMIT = 1_000_000;

    /// @notice The oracle whose answers are watched (immutable: deploy order is
    ///         oracle -> this contract -> vault).
    address public immutable oracle;

    /// @notice Stop-loss threshold, in the oracle's 8-decimal terms.
    int256 public immutable threshold;

    /// @notice Deployer, allowed to set the callback recipient once.
    address public immutable owner;

    /// @notice The GuardedVault on Sepolia that receives the callback.
    address public vault;

    /// @notice One-shot latch: the stop-loss fires at most once.
    bool public triggered;

    /// @notice Total matching price updates observed (any value).
    uint256 public reactions;

    /// @notice Last price seen, and the price that fired the stop-loss.
    int256 public lastPrice;
    int256 public triggeredAtPrice;

    event VaultSet(address indexed vault);
    event StopLossTriggered(int256 price, uint256 originTxHash, uint256 timestamp);

    error NotOwner();
    error VaultAlreadySet();

    /// @param oracle_ Price oracle address on Ethereum Sepolia.
    /// @param threshold_ Fire when an answer is strictly below this (8 decimals).
    constructor(address oracle_, int256 threshold_) payable {
        oracle = oracle_;
        threshold = threshold_;
        owner = msg.sender;

        // Watch every AnswerUpdated from the oracle on Sepolia, any topics 1-3.
        SYSTEM.subscribe(
            ORIGIN_CHAIN_ID, oracle_, ANSWER_UPDATED_TOPIC0, REACTIVE_IGNORE, REACTIVE_IGNORE, REACTIVE_IGNORE
        );
    }

    /// @notice Points the callback at the vault. One-shot, owner only: the
    ///         vault is deployed after this contract (it needs this contract's
    ///         address baked in), so the recipient is wired up afterwards.
    function setVault(address vault_) external {
        if (msg.sender != owner) revert NotOwner();
        if (vault != address(0)) revert VaultAlreadySet();
        vault = vault_;
        emit VaultSet(vault_);
    }

    /// @notice Delivered by the system contract for every matching oracle log.
    /// @dev Never reverts as a filter (a reverting reaction is still billed):
    ///      non-matching or non-actionable logs simply return.
    function react(LogRecord memory log_) external override onlySystem {
        if (log_.chainId != ORIGIN_CHAIN_ID) return;
        if (log_.contractAddress != oracle) return;
        if (log_.topic0 != ANSWER_UPDATED_TOPIC0) return;

        // AnswerUpdated: topic1 = current (int256), topic2 = roundId.
        int256 price = int256(log_.topic1);
        lastPrice = price;
        reactions += 1;

        if (triggered) return;
        if (price >= threshold) return;
        address target = vault;
        if (target == address(0)) return;

        triggered = true;
        triggeredAtPrice = price;
        emit StopLossTriggered(price, log_.txHash, block.timestamp);

        // The first payload argument MUST be address(0): the network replaces
        // it with this contract's address, which is how the vault knows the
        // callback genuinely came from here.
        bytes memory payload = abi.encodeWithSignature("executeStopLoss(address,int256)", address(0), price);
        SYSTEM.requestCallbackV_1_0(
            ISystemContract.CallbackConfiguration_V_1_0({
                chainId: ORIGIN_CHAIN_ID,
                recipient: target,
                gasLimit: CALLBACK_GAS_LIMIT,
                payload: payload
            })
        );
    }

    /// @notice Settles any fee debt from this contract's lREACT balance.
    function coverDebt() external {
        _coverDebt();
    }
}
