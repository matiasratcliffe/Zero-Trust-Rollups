// SPDX-License-Identifier: GPL-3.0

pragma solidity >=0.7.0 <0.9.0;

import "./ExecutionBroker.sol";
import "./Ownable.sol";


/// @notice Base for ExecutionBroker clients: submits requests, relays results and runs post-processing.
abstract contract BaseClient is Ownable {

    ExecutionBroker public brokerContract;
    mapping(uint => bool) activeRequestIDs;

    event requestSubmitted(uint requestID);
    event resultPostProcessed(uint requestID, bool success);

    modifier onlyClient() {
        require(msg.sender == address(this), "Function accessible only by the contract itself");
        _;
    }

    constructor(address brokerAddress) Ownable() {
        brokerContract = ExecutionBroker(brokerAddress);
    }

    /// @notice Returns whether resultData is a valid result for inputData; the broker pays only if it is.
    function checkResult(bytes calldata inputData, bytes calldata resultData) external virtual view returns (bool);
    /// @notice Returns the field layout of the request input, parsed off-chain to encode and decode it.
    function getInputDataStructure() external virtual pure returns (string memory);
    /// @notice Returns the field layout of the result, parsed off-chain to encode and decode it.
    function getResultDataStructure() external virtual returns (string memory);
    /// @notice Post-processing hook run after a result is accepted; does nothing unless overridden.
    /// @dev Called only by this contract, from submitResult, with at most the request's postProcessingGas.
    function processResult(bytes calldata resultData) public virtual onlyClient {}
    /// @notice Computes a result on-chain, for cost comparison only; returns the input unless overridden.
    function resolveOnChain(bytes calldata inputData) public virtual view returns (bytes memory) { /* This is not necessary, and is only used for comparison */ return inputData; }

    /// @notice Submits a request to the broker, paying `payment` wei from this contract; owner only.
    function submitRequest(uint payment, bytes memory input, uint postProcessingGas) public onlyOwner payable returns (uint) {
        return _submitRequest(payment, input, postProcessingGas);
    }

    function _submitRequest(uint payment, bytes memory input, uint postProcessingGas) internal returns (uint) {
        require(payment <= address(this).balance, "Insufficient funds");
        uint requestID = brokerContract.submitRequest{value: payment}(input, postProcessingGas);
        emit requestSubmitted(requestID);
        activeRequestIDs[requestID] = true;
        return requestID;    
    }

    /// @notice Cancels a request that has no executor; the broker refunds its payment here. Owner only.
    function cancelRequest(uint requestID) external onlyOwner {
        brokerContract.cancelRequest(requestID);
    }

    /// @notice Deposits the sent ether in this contract.
    function sendFunds() public payable {}
    
    /// @notice Sends `value` wei from this contract to the owner; returns whether the transfer succeeded.
    function withdrawFunds(uint value) public onlyOwner returns (bool) {
        require(address(this).balance >= value, "Insufficient funds");
        address payable payee = payable(msg.sender);
        (bool success, ) = payee.call{value: value}("");
        return success;
    }

    /// @notice Relays the executor's result to the broker and, if it is valid, runs processResult.
    /// @dev A processResult that fails or runs out of gas does not revert; resultPostProcessed reports it.
    function submitResult(uint requestID, bytes calldata result) external returns (bool) {
        require(activeRequestIDs[requestID] == true, "This ID does not belong to an active request within this client");
        Request memory request = brokerContract.getRequest(requestID);
        require(request.executor != address(0x0), "You need to accept the request first");
        require(request.closed == false, "The request is already closed");
        require(request.executor == msg.sender, "Someone else has accepted the Request");
        
        bool success = brokerContract.submitResult(requestID, result);
        if (success) {
            activeRequestIDs[requestID] = false;
            bytes memory data = abi.encodeWithSelector(request.client.processResult.selector, result);
            (bool callSuccess, ) = address(request.client).call{gas: request.postProcessingGas}(data);  // NOTE: low-level call so that this function continues even if post-processing fails; a try/catch would also work
            emit resultPostProcessed(requestID, callSuccess);
        }
        return success;
    }

    /// @notice Accepts plain ether transfers, such as the broker's refunds.
    receive() external payable {}
}