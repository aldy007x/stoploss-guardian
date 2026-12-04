// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

import { IPayable } from "./IPayable.sol";

/// @title Base for contracts that pay Reactive Network fees.
/// @notice Faithful minimal re-implementation of the official reactive-lib-omni
///         AbstractPayer semantics (dev.reactive.network): the service provider
///         (system contract on Lasna, callback proxy on a destination chain) may
///         pull owed fees via `pay()`; fees are otherwise covered from pre-paid
///         reserves created with `depositTo()`. Any outstanding debt halts
///         execution, so contracts keep both routes available.
abstract contract AbstractPayer {
    /// @notice The caller is not the authorized service provider.
    error NotAuthorized(address sender_, address provider_);

    /// @notice The contract balance cannot cover a requested payment.
    error InsufficientFunds(uint256 required_, uint256 available_);

    /// @notice A fee transfer to the service provider failed.
    error TransferFailed();

    /// @notice Service provider contract allowed to request payments.
    IPayable public immutable _SERVICE_PROVIDER;

    constructor(IPayable serviceProvider_) {
        _SERVICE_PROVIDER = serviceProvider_;
    }

    receive() external payable virtual {}

    /// @notice Guards methods that may only be called by the service provider.
    modifier onlyServiceProvider() {
        _onlyServiceProvider();
        _;
    }

    function _onlyServiceProvider() internal view {
        if (msg.sender != address(_SERVICE_PROVIDER)) {
            revert NotAuthorized(msg.sender, address(_SERVICE_PROVIDER));
        }
    }

    /// @notice Pays the service provider out of this contract's own balance.
    /// @dev Called by the provider only, when reserves are exhausted.
    function pay(uint256 amount_) external onlyServiceProvider {
        _pay(payable(msg.sender), amount_);
    }

    /// @notice Settles this contract's outstanding debt from its own balance.
    function _coverDebt() internal {
        uint256 amount = _SERVICE_PROVIDER.debt(address(this));
        _pay(payable(address(_SERVICE_PROVIDER)), amount);
    }

    function _pay(address payable recipient_, uint256 amount_) internal {
        if (address(this).balance < amount_) {
            revert InsufficientFunds(amount_, address(this).balance);
        }
        if (amount_ > 0) {
            (bool success,) = recipient_.call{ value: amount_ }(new bytes(0));
            if (!success) {
                revert TransferFailed();
            }
        }
    }
}
