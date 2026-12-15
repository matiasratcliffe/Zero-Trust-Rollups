// SPDX-License-Identifier: GPL-3.0

pragma solidity >=0.7.0 <0.9.0;

import "./BaseClient.sol";


/// @notice Trivial client that always returns zero, used to measure the gas cost of the protocol itself.
contract DummyClient is BaseClient {

    constructor(address brokerAddress) BaseClient(brokerAddress) {}

    /// @notice Ignores the input and returns the ABI encoding of zero.
    function clientLogic(ClientInput calldata input) external override pure returns (bytes memory) {
        return abi.encode(0);
    }

    /// @notice Returns the same single-uint256 input layout for every function ID.
    function getInputStructure(uint functionID) external override pure returns (string memory) {
        return "{uint256 number;}";
    }
}