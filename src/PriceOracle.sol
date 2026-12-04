// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

/// @title PriceOracle — a Chainlink-shaped price source on Ethereum Sepolia.
/// @notice Emits exactly the event a Chainlink aggregator emits on every update,
///         `AnswerUpdated(int256,uint256,uint256)`, with the same semantics:
///         8-decimal answers, monotonically increasing round ids. The reactive
///         contract subscribes to (chain, this address, this event) only.
///
///         In production nothing here changes except the subscribed address:
///         point the subscription at the real ETH/USD aggregator on Sepolia
///         (0x694AA1769357215DE4FAC081bf1f309aDC325306) and the same reactive
///         contract watches real prices. A settable oracle is used for the demo
///         so the crash that triggers the stop-loss is deterministic instead of
///         waiting on the market.
contract PriceOracle {
    /// @notice Price precision, matching Chainlink ETH/USD feeds.
    uint8 public constant DECIMALS = 8;

    int256 public latestAnswer;
    uint256 public latestRound;
    uint256 public latestTimestamp;

    /// @notice The Chainlink aggregator update event (topics: current, roundId).
    event AnswerUpdated(int256 indexed current, uint256 indexed roundId, uint256 updatedAt);

    /// @notice Publishes a new price and emits the aggregator-shaped event.
    function setPrice(int256 newPrice_) external {
        latestAnswer = newPrice_;
        latestRound += 1;
        latestTimestamp = block.timestamp;
        emit AnswerUpdated(newPrice_, latestRound, block.timestamp);
    }
}
