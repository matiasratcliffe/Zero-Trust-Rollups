// SPDX-License-Identifier: GPL-3.0

pragma solidity >=0.7.0 <0.9.0;

import "./ExecutionBroker.sol";


/// @notice Test-only client that does not extend BaseClient: it accepts any result and calls the broker unchecked.
/// @dev Used to test that the broker does not depend on the checks made by BaseClient.
contract ForeignClient {

    ExecutionBroker public brokerContract;

    constructor(address brokerAddress) {
        brokerContract = ExecutionBroker(brokerAddress);
    }

    /// @notice Accepts every result.
    function checkResult(bytes calldata, bytes calldata) external pure returns (bool) {
        return true;
    }

    /// @notice Creates a request paid with the sent ether and returns its ID.
    function submitRequest() external payable returns (uint) {
        return brokerContract.submitRequest{value: msg.value}("", 0);
    }

    /// @notice Submits an empty result to the broker, with none of the checks BaseClient makes first.
    function submitResult(uint requestID) external returns (bool) {
        return brokerContract.submitResult(requestID, "");
    }
}
