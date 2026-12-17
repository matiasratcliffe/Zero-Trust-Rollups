// SPDX-License-Identifier: GPL-3.0

pragma solidity >=0.7.0 <0.9.0;

import "./Transferable.sol";
import "./BaseClient.sol";


struct Request {
    uint id;  // Index, for unicity when raw comparing
    bytes input;
    uint payment; // In Wei. NOTE: should cover the executor's computation and the gas of its transactions
    uint postProcessingGas;
    BaseClient client;
    address executor;
    uint acceptedTimestamp;
    bytes result;
    bool closed;
}


/// @notice Holds requests, payments and stakes, and pays an executor when the client validates its result.
contract ExecutionBroker is Transferable {

    uint public ACCEPTANCE_GRACE_PERIOD;  // = 3600 seconds
    uint public ACCEPTANCE_STAKE;

    Request[] public requests;

    event requestCreated(uint requestID, uint payment);
    event requestCancelled(uint requestID);

    event requestAccepted(uint requestID, address acceptor);
    event acceptanceCancelled(uint requestID, address acceptor, bool refundSuccess);

    event requestCompleted(uint requestID, bool transferSuccess);
    event requestReOpened(uint requestID, uint payment, bool transferSuccess);

    constructor(uint acceptanceStake, uint acceptanceGracePeriod) {
        ACCEPTANCE_STAKE = acceptanceStake;
        ACCEPTANCE_GRACE_PERIOD = acceptanceGracePeriod;
    }

    // Public views

    /// @notice Returns the number of requests created so far.
    function requestCount() public view returns (uint) {
        return requests.length;
    }

    /// @notice Returns every request, open or closed.
    function getRequests() public view returns (Request[] memory) {
        return requests;
    }

    /// @notice Returns the request with the given ID.
    function getRequest(uint requestID) public view returns (Request memory) {
        return requests[requestID];
    }

    // Restricted interaction functions

    /// @notice Creates a request for the calling client, paid with the sent ether, and returns its ID.
    function submitRequest(bytes calldata input, uint postProcessingGas) public payable returns (uint) {
        Request memory request = Request({
            id: requests.length,
            input: input,
            payment: msg.value,  // NOTE: includes the post-processing gas, to avoid having to refund it separately
            postProcessingGas: postProcessingGas,
            client: BaseClient(payable(msg.sender)),
            executor: address(0x0),
            acceptedTimestamp: 0,
            result: abi.encode(0),
            closed: false
        });
        emit requestCreated(request.id, msg.value);
        requests.push(request);
        return request.id;
    }

    /// @notice Closes a request that has no executor and refunds its payment; only its client can call it.
    function cancelRequest(uint requestID) public returns (bool) {
        require(!requests[requestID].closed, "The request is closed");
        require(msg.sender == address(requests[requestID].client), "You cant cancel a request that was not made by you");
        require(requests[requestID].executor == address(0x0), "You cant cancel an accepted request");
        requests[requestID].closed = true;
        emit requestCancelled(requestID);
        bool transferSuccess = _internalTransferFunds(requests[requestID].payment, address(requests[requestID].client));
        return transferSuccess;
    }

    // Open interaction functions

    /// @notice Emits requestCreated again for a request that has no executor.
    function publicizeRequest(uint requestID) public {  // This is to re emit the event In case the request gets forgotten
        require(requests[requestID].executor == address(0x00), "You cant publicize a taken request");
        emit requestCreated(requestID, requests[requestID].payment);
    }

    /// @notice Makes the caller the executor of an open request; the value sent must be ACCEPTANCE_STAKE.
    /// @dev Replaces an acceptance older than the grace period; that executor gets back 95% of its stake.
    function acceptRequest(uint requestID) public payable {
        // what if Request does not exist? what happens to the funds? IF YOU TRY TO ACCESS AN INVALID INDEX IN AN ARRAY, THE FUNCTION GETS REVERTED AND FUNDS RETURNED TOGETHER WITH SPARE GAS (BUT NOT ALREADY CONSUMED GAS)
        // what happens to the funds if one of the requires fail? THEY GET RETURNED
        require(!requests[requestID].closed, "The request is closed");
        require(requests[requestID].executor != msg.sender, "This request is already accepted by you");
        require(requests[requestID].executor == address(0x0) || (requests[requestID].acceptedTimestamp + ACCEPTANCE_GRACE_PERIOD) < block.timestamp, "There is an unexpired acceptance for this request");
        require(msg.value == ACCEPTANCE_STAKE, "Incorrect amount of stake provided");
        if (requests[requestID].executor != address(0x0)) {
            _internalTransferFunds((ACCEPTANCE_STAKE*95)/100, requests[requestID].executor);
            _internalTransferFunds((ACCEPTANCE_STAKE*5)/100, address(requests[requestID].client));
        }
        requests[requestID].executor = msg.sender;
        requests[requestID].acceptedTimestamp = block.timestamp;
        emit requestAccepted(requestID, msg.sender);
    }

    /// @notice Lets the executor give up a request: it gets back 95% of the stake and the client gets 5%.
    function cancelAcceptance(uint requestID) public {
        require(requests[requestID].executor != address(0x0), "There is no acceptor for the provided requestID");
        require(requests[requestID].closed == false, "This request is closed");
        require(requests[requestID].executor == msg.sender, "You cant cancel an acceptance that does not belong to you");
        requests[requestID].executor = address(0x0);
        bool transferSuccess = _internalTransferFunds((ACCEPTANCE_STAKE*95)/100, msg.sender);  // Return 95% of the stake
        emit acceptanceCancelled(requestID, requests[requestID].executor, transferSuccess);
        _internalTransferFunds((ACCEPTANCE_STAKE*5)/100, address(requests[requestID].client));
    }

    /// @notice Closes the request and pays the executor if the client's checkResult accepts the result.
    /// @dev Callable only by the request's client. A rejected result reopens the request and returns false.
    function submitResult(uint requestID, bytes calldata result) external returns (bool) {
        // NOTE: submitting the result encrypted and revealing the decryption key afterwards, so that it cannot be stolen,
        // was discarded because decrypting on-chain is expensive. Instead, an executor that cannot deliver can cancel
        // its acceptance: it loses the gas spent but recovers most of its stake
        require(msg.sender == address(requests[requestID].client), "You can only submit results through the client");
        // NOTE: checked here as well as in BaseClient, because nothing forces the calling client to be a BaseClient
        require(!requests[requestID].closed, "The request is closed");
        require(requests[requestID].executor != address(0x0), "There is no acceptor for the provided requestID");
        if (requests[requestID].client.checkResult(requests[requestID].input, result)) {
            requests[requestID].result = result;
            requests[requestID].closed = true;
            uint payAmount = requests[requestID].payment + ACCEPTANCE_STAKE;
            bool transferSuccess = _internalTransferFunds(payAmount, requests[requestID].executor);
            emit requestCompleted(requestID, transferSuccess);
            return true;
        } else {
            requests[requestID].executor = address(0x0);
            bool transferSuccess = _internalTransferFunds((ACCEPTANCE_STAKE*95)/100, requests[requestID].executor);
            emit requestReOpened(requestID, requests[requestID].payment, transferSuccess);
            _internalTransferFunds((ACCEPTANCE_STAKE*5)/100, address(requests[requestID].client));
            return false;
        }
    }

    /// @notice Resolves a request on-chain with the client's resolveOnChain, for cost comparison only.
    /// @dev The broker itself becomes the executor of the request.
    function resolveRequestOnChain(uint requestID) external payable returns (bool) {
        require(msg.value == ACCEPTANCE_STAKE, "Incorrect amount of stake provided");
        requests[requestID].executor = address(this);
        requests[requestID].acceptedTimestamp = block.timestamp;
        bytes memory result = requests[requestID].client.resolveOnChain(requests[requestID].input);
        return requests[requestID].client.submitResult(requestID, result);
    }
}