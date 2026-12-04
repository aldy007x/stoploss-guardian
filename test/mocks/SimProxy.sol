// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

/// @title SimProxy — LOCAL SIMULATION ONLY. Never deployed to a real network.
/// @notice Stands in for the Ethereum Sepolia callback proxy
///         (0xAa14d9Cd0f788Ca23d11805986C1d8bd035D23b4) in the local two-anvil
///         simulation. The vault under test is constructed with this contract's
///         address as its service provider, so callbacks delivered via
///         `deliver()` arrive with the correct msg.sender. Fee accounting is
///         stubbed to zero debt (fully reserve-funded deployment).
contract SimProxy {
    event ReservesFunded(address target, uint256 value);
    event Delivered(address target, bytes payload);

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

    receive() external payable {}

    /// @notice Delivers a callback payload to the target, bubbling any revert
    ///         so authentication failures are observable in the simulation.
    function deliver(address target_, bytes calldata payload_) external {
        (bool ok, bytes memory ret) = target_.call(payload_);
        if (!ok) {
            assembly {
                revert(add(ret, 32), mload(ret))
            }
        }
        emit Delivered(target_, payload_);
    }
}
