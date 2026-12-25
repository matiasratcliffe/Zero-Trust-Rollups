// SPDX-License-Identifier: GPL-3.0

pragma solidity >=0.7.0 <0.9.0;

import "./ExecutionBroker.sol";
import "./Ownable.sol";


/// @notice Base for broker clients: holds funds, submits requests, relays challenges and payment claims.
abstract contract BaseClient is Ownable {

    struct ClientInput {
        uint functionToRun;
        bytes data;
    }

    ExecutionBroker public brokerContract;
    mapping(uint => bool) activeRequestIDs;

    event requestSubmitted(uint requestID);
    event resultPostProcessed(uint requestID, bool success);

    modifier onlyClient() {
        require(msg.sender == address(this), "Function accessible only by the contract itself");
        _;
    }

    constructor(address brokerAddress) Ownable() {
        // Link this client to its broker
        brokerContract = ExecutionBroker(brokerAddress);
    }

    /// @notice Runs the client's computation on the given input and returns the encoded result.
    /// @dev Must be pure, so that an on-chain challenge reproduces the off-chain execution.
    function clientLogic(ClientInput calldata input) external virtual pure returns (bytes memory);
    /// @notice Post-processes the result of a request once it is solidified; does nothing unless overridden.
    /// @dev Callable only by this contract, which limits its gas to the request's postProcessingGas.
    function processResult(bytes memory result) public virtual onlyClient {}
    /// @notice Returns the struct layout of the input data expected by the given function ID.
    function getInputStructure(uint functionID) external virtual pure returns (string memory);

    /// @notice Submits a request to the broker, funded from this contract's balance; returns its ID.
    /// @dev Owner only. The balance, msg.value included, must cover the payment plus the confirmers' fees.
    function submitRequest(uint payment, ClientInput calldata input, uint postProcessingGas, uint requestedInsurance, uint claimDelay) external payable onlyOwner returns (uint) {
        return _submitRequest(payment, input, postProcessingGas, requestedInsurance, claimDelay);
    }

    function _submitRequest(uint payment, ClientInput memory input, uint postProcessingGas, uint requestedInsurance, uint claimDelay) internal returns (uint) {
        uint actualPayment = payment + (payment * brokerContract.AMOUNT_OF_CONFIRMERS() * brokerContract.CONFIRMERS_FEE_PERCENTAGE()) / 100;
        require(actualPayment <= address(this).balance, "Insufficient funds: you must pay for the executor and confirmers");
        uint requestID = brokerContract.submitRequest{value: actualPayment}(input, payment, postProcessingGas, requestedInsurance, claimDelay);
        emit requestSubmitted(requestID);
        activeRequestIDs[requestID] = true;
        return requestID;
    }

    /// @notice Cancels a request that has no acceptor; the broker refunds its payment and fees here.
    function cancelRequest(uint requestID) external onlyOwner {
        brokerContract.cancelRequest(requestID);
    }

    /// @notice Deposits the sent ether into this contract.
    function sendFunds() public payable {}
    
    /// @notice Sends the given amount of wei to the owner and returns whether the transfer succeeded.
    function withdrawFunds(uint value) public onlyOwner returns (bool) {
        address payable payee = payable(msg.sender);
        (bool success, ) = payee.call{value: value}("");
        return success;
    }

    /// @notice Challenges the unsolidified submission of one of this client's requests; true if it was wrong.
    /// @dev NOTE: post-processing receives the result as submitted before the challenge, even when the challenge replaced it.
    function challengeSubmission(uint requestID) external returns (bool) {
        require(activeRequestIDs[requestID] == true, "This ID does not belong to an active request within this client");
        Request memory request = brokerContract.getRequest(requestID);
        require(request.submission.issuer != address(0x0), "There are no submissions for the challenged request");
        require(!request.submission.solidified, "The challenged submission has already solidified");
        
        bool success = brokerContract.challengeSubmission(requestID, msg.sender);
        
        bytes memory data = abi.encodeWithSelector(request.client.processResult.selector, request.submission.result);
        (bool callSuccess, ) = address(request.client).call{gas: request.postProcessingGas}(data);
        emit resultPostProcessed(requestID, callSuccess);
        
        return success;
    }

    /// @notice Lets the submitter claim its payment after the claim delay, then post-processes the result.
    function claimPayment(uint requestID) external returns (bool) {
        require(activeRequestIDs[requestID] == true, "This ID does not belong to an active request within this client");
        Request memory request = brokerContract.getRequest(requestID);
        require(request.submission.issuer != address(0x0), "There are no submissions for the provided request");
        require(request.submission.issuer == msg.sender, "This payment does not belong to you");
        require(!request.submission.solidified, "The provided request has already solidified");
        require(request.submission.timestamp + request.claimDelay <= block.timestamp, "The claim delay hasn't passed yet");

        bool success = brokerContract.claimPayment(requestID);
        activeRequestIDs[requestID] = false;
        
        bytes memory data = abi.encodeWithSelector(request.client.processResult.selector, request.submission.result);
        (bool callSuccess, ) = address(request.client).call{gas: request.postProcessingGas}(data);
        emit resultPostProcessed(requestID, callSuccess);

        return success;
    }
    
    /// @notice Accepts plain ether transfers, such as the refunds sent by the broker.
    receive() external payable {}
}
// NOTE: challenges and payment claims go through the client, which runs its own post-processing, so the broker
// never calls processResult. This closes a vulnerability: a malicious client whose post-processing calls back
// into the payment or state-changing functions of the broker during the original transaction.