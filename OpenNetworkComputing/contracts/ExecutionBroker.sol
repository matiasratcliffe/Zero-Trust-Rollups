// SPDX-License-Identifier: GPL-3.0

pragma solidity >=0.7.0 <0.9.0;

import "./Transferable.sol";


struct Executor {
    address executorAddress;
    uint assignedRequestID;
    uint taskAssignmentIndex;
    uint lockedWei;
    uint accurateSolvings;
    uint inaccurateSolvings;
    uint timesPunished;
}

enum CategoryIdentifiers {
    HIGHEST,
    STANDARD,
    LOWEST
}

struct ExecutorCategory {
    Executor[] activeExecutors;
    mapping (address => uint) activeIndexOf;
    uint24 amountOfActiveExecutors;
}

struct ExecutorsCollection {
    ExecutorCategory[3] executorCategories;
    mapping (address => Executor) inactiveExecutors;
    mapping (address => Executor) busyExecutors;
    uint24 amountOfActiveExecutors;
}

struct Request {
    uint id;
    address clientAddress;
    uint executionPowerPrice;
    uint executionPowerPaidFor;
    string inputState;  // Also holds the point of insertion
    string codeReference;  // Also holds the version, the compiler and any other specs that can affect the result
    // NOTE: the contract does not define or enforce a restricted execution environment; both fields are opaque strings
    Result result; // start empty, gets populated after escrow
    bool submissionsLocked;
    bool closed;
}

struct TaskAssignment {
    address executorAddress;
    uint timestamp;
    bytes32 signedResultHash;
    bytes32 unsignedResultHash;
    Result result;
    bool submitted;
    bool liberated;
}

struct Result {
    string data;
    address issuer;
}

enum ExecutorState {
    ACTIVE,
    INACTIVE,
    LOCKED
}

enum PunishmentCase {
    REGULAR,
    TRUNCATED,
    INACCURATE_SOLVING
}

/// @notice Assigns paid requests to staked executors and settles them by majority, using commit and reveal.
/// @dev NOTE: rotateExecutors, truncateExecutors and forceResultLiberation are disabled in this version, so a request waits for all its executors.
contract ExecutionBroker is Transferable {

    uint public PUNISH_GAS = 12345; // NOTE: placeholder value, the gas cost of punishing one executor was not measured

    uint public EXECUTION_TIME_FRAME_SECONDS;
    uint public BASE_STAKE_AMOUNT;  // NOTE: the client has no locked funds; the executor does, to cover punishments. It should be significantly larger than what a punishment can cost with many executors and a particularly high gas price, which is also why the maximum number of executors is limited
    uint public MAXIMUM_EXECUTION_POWER;
    uint public MAXIMUM_EXECUTORS_PER_REQUEST;

    Request[] public requests;
    mapping (uint => TaskAssignment[]) public taskAssignmentsMap;
    ExecutorsCollection public executorsCollection;
    uint referenceExecutionPowerPriceCache;
    
    event requestCreated(uint requestID, address clientAddress);
    event resultSubmitted(uint requestID, address submitter);
    event resultLiberated(uint requestID, address submitter);
    event requestSubmissionsLocked(uint requestID);
    event requestClosed(uint requestID, uint coincidences);
    event requestRecycled(uint requestID);

    event executorLocked(address executorAddress, uint requestID);
    event executorUnlocked(address executorAddress);
    event executorPunished(address executorAddress);

    constructor(uint executionTimeFrame, uint baseStakeAmount, uint maximumPower, uint maximumExecutors) {
        referenceExecutionPowerPriceCache = 1; // NOTE: placeholder value, submitRequest overwrites it before reading it
        EXECUTION_TIME_FRAME_SECONDS = executionTimeFrame;
        BASE_STAKE_AMOUNT = baseStakeAmount;
        MAXIMUM_EXECUTION_POWER = maximumPower;
        MAXIMUM_EXECUTORS_PER_REQUEST = maximumExecutors;
        Executor memory executor = Executor({
            executorAddress: address(0x0),
            assignedRequestID: 0,
            taskAssignmentIndex: 0,
            lockedWei: 0,
            accurateSolvings: 0,
            inaccurateSolvings: 0,
            timesPunished: 0
        });
        Request memory request = Request({
            id: 0,
            clientAddress: address(0x0),
            executionPowerPrice: 0,
            executionPowerPaidFor: 0,
            inputState: '',
            codeReference: '',
            result: Result({
                data: '',
                issuer: address(0x0)
            }),
            submissionsLocked: false,
            closed: true
        });
        executorsCollection.executorCategories[uint8(CategoryIdentifiers.HIGHEST)].activeExecutors.push(executor);  // This is to reserve the index 0, because when you delete an entry in the address => uint map, it gets set to 0
        executorsCollection.executorCategories[uint8(CategoryIdentifiers.STANDARD)].activeExecutors.push(executor);
        executorsCollection.executorCategories[uint8(CategoryIdentifiers.LOWEST)].activeExecutors.push(executor);
        requests.push(request);  // This is because executors have an assignedRequestID that when set to 0 is meant to be interpreted as null
    }

    // Pure functions

    /// @notice Returns the category of an executor, computed from its solving and punishment counters.
    function getExecutorCategory(Executor memory executor) public pure returns (CategoryIdentifiers) {
        uint divider = (executor.timesPunished + executor.inaccurateSolvings) * 50; // * 100 / 2
        divider = divider == 0 ? 1 : divider;
        uint score = (executor.accurateSolvings * 10000) / divider;
        if (score <= 50) {
            return CategoryIdentifiers.LOWEST;
        } else if (score >= 200) {
            return CategoryIdentifiers.HIGHEST;
        } else {
            return CategoryIdentifiers.STANDARD;
        }
    }

    // Public views

    /// @notice Returns the number of requests created so far, not counting the blank request at index 0.
    function requestCount() public view returns (uint) {
        return requests.length - 1;  // The request number 0 is blank
    }

    /// @notice Returns every stored request, including the blank one at index 0.
    function getRequests() public view returns (Request[] memory) {
        return requests;
    }

    /// @notice Returns the addresses of the active executors, as one array per category.
    /// @dev NOTE: the write index is shared across categories, so the call reverts when more than one category has active executors.
    function getActiveExecutorsList() public view returns (address[][] memory) {
        address[][] memory addresses = new address[][](3);
        uint24 j = 0;
        for (uint8 category = 0; category < 3; category++) {
            addresses[category] = new address[](executorsCollection.executorCategories[uint8(category)].amountOfActiveExecutors);
            for (uint24 i = 0; i < executorsCollection.executorCategories[uint8(category)].activeExecutors.length; i++) {  // NOTE: a category starts with a null executor and may have gaps left by locked or removed executors, so the loop runs over length and not over amountOfActiveExecutors, which only counts the effective ones
                if (executorsCollection.executorCategories[uint8(category)].activeExecutors[i].executorAddress != address(0x0)) {
                    addresses[uint8(category)][j] = executorsCollection.executorCategories[uint8(category)].activeExecutors[i].executorAddress;
                    j++;
                }
            }
        }
        return addresses;
    }

    /// @notice Returns the number of active executors across the three categories.
    function getAmountOfActiveExecutors() public view returns (uint) {
        return executorsCollection.executorCategories[uint8(CategoryIdentifiers.HIGHEST)].amountOfActiveExecutors +
            executorsCollection.executorCategories[uint8(CategoryIdentifiers.STANDARD)].amountOfActiveExecutors +
            executorsCollection.executorCategories[uint8(CategoryIdentifiers.LOWEST)].amountOfActiveExecutors;
    }

    /// @notice Returns the number of active executors in the given category or in a higher one.
    function getAmountOfActiveExecutorsWithCriteria(CategoryIdentifiers minimumCategory) public view returns (uint24) {
        uint24 amountOfFittingExecutors = executorsCollection.executorCategories[uint8(CategoryIdentifiers.HIGHEST)].amountOfActiveExecutors;
        if (minimumCategory == CategoryIdentifiers.STANDARD) {
            amountOfFittingExecutors += executorsCollection.executorCategories[uint8(CategoryIdentifiers.STANDARD)].amountOfActiveExecutors;
        } else if (minimumCategory == CategoryIdentifiers.LOWEST) {
            amountOfFittingExecutors += executorsCollection.executorCategories[uint8(CategoryIdentifiers.STANDARD)].amountOfActiveExecutors + executorsCollection.executorCategories[uint8(CategoryIdentifiers.LOWEST)].amountOfActiveExecutors;
        }
        return amountOfFittingExecutors;
    }

    /// @notice Returns the inactive executor stored for an address, or an empty one if there is none.
    function getInactiveExecutorByAddress(address executorAddress) public view returns (Executor memory) {
        return executorsCollection.inactiveExecutors[executorAddress];
    }

    /// @notice Returns the busy (locked on a request) executor stored for an address, or an empty one if none.
    function getBusyExecutorByAddress(address executorAddress) public view returns (Executor memory) {
        return executorsCollection.busyExecutors[executorAddress];
    }

    /// @notice Returns the index and category of an active executor; reverts if the address is not active.
    function getIndexAndCategoryOfActiveExecutorByAddress(address executorAddress) public view returns (uint, CategoryIdentifiers) {
        if (executorsCollection.executorCategories[uint8(CategoryIdentifiers.HIGHEST)].activeIndexOf[executorAddress] != 0) {
            return (executorsCollection.executorCategories[uint8(CategoryIdentifiers.HIGHEST)].activeIndexOf[executorAddress], CategoryIdentifiers.HIGHEST);
        } else if (executorsCollection.executorCategories[uint8(CategoryIdentifiers.STANDARD)].activeIndexOf[executorAddress] != 0) {
            return (executorsCollection.executorCategories[uint8(CategoryIdentifiers.STANDARD)].activeIndexOf[executorAddress], CategoryIdentifiers.STANDARD);
        } else if (executorsCollection.executorCategories[uint8(CategoryIdentifiers.LOWEST)].activeIndexOf[executorAddress] != 0) {
            return (executorsCollection.executorCategories[uint8(CategoryIdentifiers.LOWEST)].activeIndexOf[executorAddress], CategoryIdentifiers.LOWEST);
        } else {
            revert("This address does not belong to an active executor");
        }
    }

    /// @notice Returns whether an executor is ACTIVE, INACTIVE or LOCKED; reverts if the address is not registered.
    function getExecutorStateByAddress(address executorAddress) public view returns (ExecutorState executorState) {
        if (executorsCollection.executorCategories[uint8(CategoryIdentifiers.HIGHEST)].activeIndexOf[executorAddress] != 0 || 
            executorsCollection.executorCategories[uint8(CategoryIdentifiers.STANDARD)].activeIndexOf[executorAddress] != 0 ||
            executorsCollection.executorCategories[uint8(CategoryIdentifiers.LOWEST)].activeIndexOf[executorAddress] != 0) {
            return ExecutorState.ACTIVE;
        } else if (executorsCollection.inactiveExecutors[executorAddress].executorAddress == executorAddress) {
            return ExecutorState.INACTIVE;
        } else if (executorsCollection.busyExecutors[executorAddress].executorAddress == executorAddress) {
            return ExecutorState.LOCKED;
        } else {
            revert("This address does not belong to a registered executor");
        }
    } 

    /// @notice Returns the executor registered under an address, whatever its state; reverts if there is none.
    function getExecutorByAddress(address executorAddress) public view returns (Executor memory executor) {  
        if (executorsCollection.executorCategories[uint8(CategoryIdentifiers.HIGHEST)].activeIndexOf[executorAddress] != 0) {
            return executorsCollection.executorCategories[uint8(CategoryIdentifiers.HIGHEST)].activeExecutors[executorsCollection.executorCategories[uint8(CategoryIdentifiers.HIGHEST)].activeIndexOf[executorAddress]];
        } else if (executorsCollection.executorCategories[uint8(CategoryIdentifiers.STANDARD)].activeIndexOf[executorAddress] != 0) {
            return executorsCollection.executorCategories[uint8(CategoryIdentifiers.STANDARD)].activeExecutors[executorsCollection.executorCategories[uint8(CategoryIdentifiers.STANDARD)].activeIndexOf[executorAddress]];
        } else if (executorsCollection.executorCategories[uint8(CategoryIdentifiers.LOWEST)].activeIndexOf[executorAddress] != 0) {
            return executorsCollection.executorCategories[uint8(CategoryIdentifiers.LOWEST)].activeExecutors[executorsCollection.executorCategories[uint8(CategoryIdentifiers.LOWEST)].activeIndexOf[executorAddress]];
        } else if (executorsCollection.inactiveExecutors[executorAddress].executorAddress == executorAddress) {
            return executorsCollection.inactiveExecutors[executorAddress];
        } else if (executorsCollection.busyExecutors[executorAddress].executorAddress == executorAddress) {
            return executorsCollection.busyExecutors[executorAddress];
        } else {
            revert("This address does not belong to a registered executor");
        }
    }

    /// @notice Returns the entry at a raw index of a category's active array, which may be an empty slot.
    function getActiveExecutorByRelativeIndex(uint index, CategoryIdentifiers category) public view returns (Executor memory executor) {
        return executorsCollection.executorCategories[uint8(category)].activeExecutors[index];
    }

    /// @notice Returns the active executor at a position within a category, skipping the empty slots.
    function getActiveExecutorByRelativePosition(uint position, CategoryIdentifiers category) public view returns (Executor memory executor) {
        uint24 j = 0;
        for (uint24 i = 0; i < executorsCollection.executorCategories[uint8(category)].activeExecutors.length; i++) {
            if (executorsCollection.executorCategories[uint8(category)].activeExecutors[i].executorAddress == address(0x0)) {
                continue;
            }
            if (j == position) {
                return executorsCollection.executorCategories[uint8(category)].activeExecutors[i];
            } else {
                j++;
            }
        }
        revert("Position exceeded number of available executors for category");
    }

    /// @notice Returns the active executor at a position counted across HIGHEST, STANDARD and LOWEST, in order.
    /// @dev NOTE: a position equal to the number of HIGHEST executors reverts when there are STANDARD executors, so the first STANDARD executor is never returned.
    function getActiveExecutorByAbsolutePosition(uint position) public view returns (Executor memory executor) {
        if (position < executorsCollection.executorCategories[uint8(CategoryIdentifiers.HIGHEST)].amountOfActiveExecutors) {
            return getActiveExecutorByRelativePosition(position, CategoryIdentifiers.HIGHEST);
        } else if (position > executorsCollection.executorCategories[uint8(CategoryIdentifiers.HIGHEST)].amountOfActiveExecutors && position < (executorsCollection.executorCategories[uint8(CategoryIdentifiers.HIGHEST)].amountOfActiveExecutors + executorsCollection.executorCategories[uint8(CategoryIdentifiers.STANDARD)].amountOfActiveExecutors)) {
            return getActiveExecutorByRelativePosition(position - executorsCollection.executorCategories[uint8(CategoryIdentifiers.HIGHEST)].amountOfActiveExecutors, CategoryIdentifiers.STANDARD);
        } else {
            return getActiveExecutorByRelativePosition(position - (executorsCollection.executorCategories[uint8(CategoryIdentifiers.HIGHEST)].amountOfActiveExecutors + executorsCollection.executorCategories[uint8(CategoryIdentifiers.STANDARD)].amountOfActiveExecutors), CategoryIdentifiers.LOWEST);
        }
    }

    /// @notice Returns the price in wei of one unit of execution power, derived from tx.gasprice and never zero.
    function getReferenceExecutionPowerPrice() public view returns (uint) {
        uint16 gasProportionality = 1;
        return ((tx.gasprice / gasProportionality) | 1);
    }

    // Open interaction functions

    /// @notice Registers the sender as an active executor; the value sent, at least BASE_STAKE_AMOUNT, is its stake.
    function registerExecutor() public payable {
        require(msg.value >= BASE_STAKE_AMOUNT, "To register an executor you must provide at least the minimum escrow stake amount");
        require(executorsCollection.inactiveExecutors[msg.sender].executorAddress == address(0x0), "The executor is already present, but inactive");
        require(executorsCollection.busyExecutors[msg.sender].executorAddress == address(0x0), "The executor is already present, but busy");
        _activateExecutor(Executor({
            executorAddress: msg.sender,
            assignedRequestID: 0,
            taskAssignmentIndex: 0,
            lockedWei: msg.value,
            accurateSolvings: 0,
            inaccurateSolvings: 0,
            timesPunished: 0
        }));
    }

    /// @notice Moves the sender from active to inactive executor, optionally sending its whole stake back to it.
    function pauseExecutor(bool withrawLockedFunds) public returns (bool) {
        require(getExecutorStateByAddress(msg.sender) == ExecutorState.ACTIVE, "This address does not belong to an active executor");
        bool transferSuccess = true;
        (uint executorIndex, CategoryIdentifiers category) = getIndexAndCategoryOfActiveExecutorByAddress(msg.sender);
        Executor memory executor = executorsCollection.executorCategories[uint8(category)].activeExecutors[executorIndex];
        if (withrawLockedFunds) {
            transferSuccess = _internalTransferFunds(executor.lockedWei, msg.sender);
            executor.lockedWei = 0;
        }
        executorsCollection.inactiveExecutors[msg.sender] = executor;
        delete executorsCollection.executorCategories[uint8(category)].activeExecutors[executorIndex];
        delete executorsCollection.executorCategories[uint8(category)].activeIndexOf[msg.sender];
        executorsCollection.executorCategories[uint8(category)].amountOfActiveExecutors--;
        executorsCollection.amountOfActiveExecutors--;
        return transferSuccess;
    }

    /// @notice Reactivates the sender's inactive executor; stake plus value sent must reach BASE_STAKE_AMOUNT.
    function activateExecutor() public payable {
        require(executorsCollection.inactiveExecutors[msg.sender].executorAddress == msg.sender, "This address does not belong to a paused executor");
        require(executorsCollection.inactiveExecutors[msg.sender].lockedWei + msg.value >= BASE_STAKE_AMOUNT, "You must provide some Wei to reach the minimum escrow stake amount");
        executorsCollection.inactiveExecutors[msg.sender].lockedWei += msg.value;
        _activateExecutor(executorsCollection.inactiveExecutors[msg.sender]);
        delete executorsCollection.inactiveExecutors[msg.sender];
    }

    /// @notice Creates a prepaid request and assigns it to an odd number of active executors, locking them.
    /// @dev Executors of executorCategory or higher are picked deterministically from the caller's randomSeed.
    function submitRequest(string memory inputState, string memory codeReference, uint amountOfExecutors, uint executionPowerPaidFor, uint256 randomSeed, CategoryIdentifiers executorCategory) public payable returns (uint) {
        referenceExecutionPowerPriceCache = getReferenceExecutionPowerPrice();
        require(amountOfExecutors % 2 == 1, "You must choose an odd amount of executors");
        require(amountOfExecutors <= MAXIMUM_EXECUTORS_PER_REQUEST, "You exceeded the maximum number of allowed executors per request");
        require(executionPowerPaidFor <= MAXIMUM_EXECUTION_POWER, "You exceeded the maximum allowed execution power per request");
        require(amountOfExecutors <= getAmountOfActiveExecutorsWithCriteria(executorCategory), "You exceeded the number of available executors that fit your criteria");
        require(msg.value == referenceExecutionPowerPriceCache * executionPowerPaidFor * amountOfExecutors, "The value sent in the request must be the execution power you intend to pay for multiplied by the price and the amount of executors");
        
        return _submitRequest(msg.sender, referenceExecutionPowerPriceCache, executionPowerPaidFor, inputState, codeReference, amountOfExecutors, randomSeed, executorCategory);
    }

    // NOTE: rotateExecutors and truncateExecutors are disabled in this version of the contract; the code is kept for reference.
    /*function rotateExecutors(uint requestID, uint256 randomSeed, CategoryIdentifiers category) public returns (bool transferSuccess) {
        uint initialGas = gasleft();
        require(requests[requestID].clientAddress == msg.sender, "You cant rotate a request that was not made by you");
        require(requests[requestID].submissionsLocked == false, "All executors for this request have already delivered");
        uint8 amountOfPunishedExecutors = 0;
        uint[] memory punishedExecutorsTaskIDs = new uint[](taskAssignmentsMap[requestID].length);  // Some entries may stay at zero; that is fine
        for (uint8 i = 0; i < taskAssignmentsMap[requestID].length; i++) {
            if (!taskAssignmentsMap[requestID][i].submitted && block.timestamp >= (taskAssignmentsMap[requestID][i].timestamp + EXECUTION_TIME_FRAME_SECONDS)) {
                punishedExecutorsTaskIDs[amountOfPunishedExecutors++] = i;
            }
        }
        if (amountOfPunishedExecutors == 0) {
            return false;
        }
        uint24 amountOfAvailableExecutorsFittingCriteria = getAmountOfActiveExecutorsWithCriteria(category);
        uint24 effectiveAmountOfPunishedExecutors = amountOfAvailableExecutorsFittingCriteria > amountOfPunishedExecutors ? amountOfPunishedExecutors : amountOfAvailableExecutorsFittingCriteria;
        address[] memory punishedExecutorsAddresses = new address[](effectiveAmountOfPunishedExecutors);
        uint24 ceiling = amountOfAvailableExecutorsFittingCriteria;
        for (uint8 i = 0; i < effectiveAmountOfPunishedExecutors; i++) {  // If the effective amount is lower than the total, only the first ones are rotated
            uint taskIndex = punishedExecutorsTaskIDs[i];
            punishedExecutorsAddresses[i] = taskAssignmentsMap[requestID][taskIndex].executorAddress;
            taskAssignmentsMap[requestID][taskIndex].executorAddress = _getAndReserveActiveExecutorByAbsolutePosition(randomSeed % ceiling, requestID, i);
            taskAssignmentsMap[requestID][taskIndex].timestamp = block.timestamp;
            effectiveAmountOfPunishedExecutors++;
            randomSeed /= ceiling;
            ceiling--;
        }
        if (effectiveAmountOfPunishedExecutors == 0) {
            return false;
        }
        return _punishmentRound(requestID, PunishmentCase.REGULAR, initialGas, effectiveAmountOfPunishedExecutors, punishedExecutorsAddresses, 0);  // No refund here: the executors are replaced, and when too few are available the request waits instead of rotating
    }

    function truncateExecutors(uint requestID) public returns (bool transferSuccess) {
        uint initialGas = gasleft();
        require(requests[requestID].clientAddress == msg.sender, "You cant truncate a request that was not made by you");
        require(requests[requestID].submissionsLocked == false, "All executors for this request have already delivered");
        uint amountOfPunishedExecutors = 0;
        address[] memory punishedExecutorsAddresses = new address[](taskAssignmentsMap[requestID].length);
        for (uint8 i = 0; i < taskAssignmentsMap[requestID].length; i++) {
            if (!taskAssignmentsMap[requestID][i].submitted) {
                if (block.timestamp >= (taskAssignmentsMap[requestID][i].timestamp + EXECUTION_TIME_FRAME_SECONDS)) {
                    punishedExecutorsAddresses[amountOfPunishedExecutors++] = taskAssignmentsMap[requestID][i].executorAddress;
                    delete taskAssignmentsMap[requestID][i];
                    taskAssignmentsMap[requestID][i].submitted = true;  // So that it does not block the liberation
                    taskAssignmentsMap[requestID][i].liberated = true;  // So that it does not block the closing
                } else {
                    revert("There are still some unexpired executors who have not delivered");
                }
            }
        }
        require(taskAssignmentsMap[requestID].length > amountOfPunishedExecutors, "You can only truncate executors if there has been at least one submission");
        if (amountOfPunishedExecutors == 0) {
            return false;
        }

        requests[requestID].submissionsLocked = true;
        
        uint refundAmount = requests[requestID].executionPowerPrice * requests[requestID].executionPowerPaidFor * amountOfPunishedExecutors; // _closeRequest only refunds for the marked executors, not for the truncated ones
        return _punishmentRound(requestID, PunishmentCase.REGULAR, initialGas, amountOfPunishedExecutors, punishedExecutorsAddresses, refundAmount);
    }*/

    /// @notice Stores the sender's commitment for its assigned request; the last commitment locks the submissions.
    /// @dev The commitment must be keccak256(abi.encode(result, salt)), with result.issuer set to the sender.
    function submitSignedResultHash(uint requestID, bytes32 signedResultHash) public {
        Executor memory executor = getExecutorByAddress(msg.sender);
        require(executor.assignedRequestID == requestID, "You must be assigned to the provided request to submit a result hash");
        require(taskAssignmentsMap[executor.assignedRequestID][executor.taskAssignmentIndex].executorAddress == msg.sender, "There is an address missmatch in the assignment");  // This should never happen
        require(taskAssignmentsMap[executor.assignedRequestID][executor.taskAssignmentIndex].submitted == false, "The result for this request, for this executor, has already been submitted");

        taskAssignmentsMap[executor.assignedRequestID][executor.taskAssignmentIndex].signedResultHash = signedResultHash;
        taskAssignmentsMap[executor.assignedRequestID][executor.taskAssignmentIndex].submitted = true;
        emit resultSubmitted(requestID, msg.sender);

        // NOTE: the last submission only marks the request as submissions locked, which liberateResult requires. This implicitly starts the escrow, during which the executors post their results. In liberateResult, the last liberation triggers the payments and unlocks the executors. Letting the client force the liberation after some time is not implemented
        bool lastOne = true;
        for (uint8 i = 0; i < taskAssignmentsMap[requestID].length; i++) {
            if (!taskAssignmentsMap[requestID][i].submitted) {
                lastOne = false;
            }
        }
        if (lastOne) {
            requests[requestID].submissionsLocked = true;
            emit requestSubmissionsLocked(requestID);
        }
    }

    /// @notice Reveals the sender's result and salt once submissions are locked; the last reveal settles the request.
    /// @dev Returns false instead of reverting on a commitment mismatch; that executor is punished at settlement.
    function liberateResult(uint requestID, Result memory result, bytes32 salt) public returns (bool) {
        uint initialGas = gasleft();
        Executor memory executor = getExecutorByAddress(msg.sender);
        require(requests[requestID].closed == false, "This request has already been closed"); // NOTE: this revert is not covered by the Python tests
        require(executor.assignedRequestID == requestID, "You must be assigned to the provided request to liberate the result");
        require(taskAssignmentsMap[executor.assignedRequestID][executor.taskAssignmentIndex].submitted == true, "You must first submit a signed result hash before you can liberate it");
        require(requests[requestID].submissionsLocked == true, "You must wait until all submissions for this request have been locked");
        require(taskAssignmentsMap[executor.assignedRequestID][executor.taskAssignmentIndex].liberated == false, "The result for this request, for this executor, has already been liberated");        
        // NOTE: the following check is not covered by the Python tests
        require(result.issuer == msg.sender, "The issuer of the sent result does not match the transaction sender");
        
        bool hashMatched;
        if (keccak256(abi.encode(result, salt)) == taskAssignmentsMap[executor.assignedRequestID][executor.taskAssignmentIndex].signedResultHash) {
            hashMatched = true;
            result.issuer = address(this);    
            taskAssignmentsMap[executor.assignedRequestID][executor.taskAssignmentIndex].unsignedResultHash = keccak256(abi.encode(result));
            taskAssignmentsMap[executor.assignedRequestID][executor.taskAssignmentIndex].result = result;
        } else {
            hashMatched = false;
            // NOTE: result.issuer is left at zero, so the majority detector in _closeRequest ignores this result and the executor gets punished. This punishment is harsher than being truncated as an executor
        }
        taskAssignmentsMap[executor.assignedRequestID][executor.taskAssignmentIndex].liberated = true;
        emit resultLiberated(requestID, msg.sender);

        bool lastOne = true;
        for (uint8 i = 0; i < taskAssignmentsMap[requestID].length; i++) {
            if (!taskAssignmentsMap[requestID][i].liberated) {
                lastOne = false;
                break;
            }
        }
        if (lastOne) { // NOTE: the last executor to liberate pays the gas of all the extra logic below and is not compensated for it; a premium funded by the client to refund that gas is not implemented
            uint markedCount = 0;
            uint nonTruncatedExecutors = 0;
            address[] memory executorsMarked = new address[](taskAssignmentsMap[requestID].length);  // NOTE: the punishments here and in _closeRequest use address[] instead of task assignment IDs, because the task assignment no longer matters once the request is going to be closed
            for (uint8 i = 0; i < taskAssignmentsMap[requestID].length; i++) {
                if (taskAssignmentsMap[requestID][i].executorAddress != address(0x0)) {
                    nonTruncatedExecutors++;
                    if (taskAssignmentsMap[requestID][i].result.issuer == address(0x0)) {
                        executorsMarked[markedCount++] = taskAssignmentsMap[requestID][i].executorAddress;
                    }
                }
            }
            if (markedCount < nonTruncatedExecutors) {  // if there is at least one valid submission
                _closeRequest(requestID, initialGas);
            } else {  // markedCount == nonTruncatedExecutors meaning all non truncated executors submitted an invalid hash, so, no valid submissions found
                _recycleRequest(requestID, initialGas, markedCount, executorsMarked);
            }
        }
        return hashMatched;
    }

    // NOTE: forceResultLiberation is disabled in this version of the contract; the code is kept for reference.
    /*function forceResultLiberation(uint requestID) public {
        uint initialGas = gasleft();
        require(requests[requestID].closed == false, "This request has already been closed");
        require(requests[requestID].clientAddress == msg.sender, "You cant force the liberation of a request that was not made by you");
        require(requests[requestID].submissionsLocked == true, "There are still executors who have not posted their results");
        // NOTE: this would need a timestamp taken when submissionsLocked is set, to check whether the liberation can be forced yet
        
        uint amountOfValidSubmissions = 0;
        for (uint8 i = 0; i < taskAssignmentsMap[requestID].length; i++) {
            if (taskAssignmentsMap[requestID][i].result.issuer == address(0x0)) {
                taskAssignmentsMap[requestID][i].liberated = true;  // Marked as liberated with an empty result, which forces the punishment in _closeRequest
            } else {
                amountOfValidSubmissions++;
            }
        }
        require(amountOfValidSubmissions < taskAssignmentsMap[requestID].length, "There must be at least one valid liberated result");
        _closeRequest(requestID, initialGas);
    }*/

    // Private Functions

    function _getAndReserveActiveExecutorByAbsolutePosition(uint position, uint requestID, uint8 taskAssignmentIndex) private returns (address) {
        address executorAddress = getActiveExecutorByAbsolutePosition(position).executorAddress;
        _lockExecutor(executorAddress, requestID, taskAssignmentIndex);
        return executorAddress;
    }

    function _recycleRequest(uint requestID, uint initialGas, uint markedCount, address[] memory executorsMarked) private {
        uint refundAmount = 0;
        requests[requestID].closed = true;
        emit requestClosed(requestID, 0);
        emit requestRecycled(requestID);
        if (getAmountOfActiveExecutorsWithCriteria(CategoryIdentifiers.LOWEST) >= taskAssignmentsMap[requestID].length) {
            _submitRequest(requests[requestID].clientAddress, requests[requestID].executionPowerPrice, requests[requestID].executionPowerPaidFor, requests[requestID].inputState, requests[requestID].codeReference, taskAssignmentsMap[requestID].length, uint256(blockhash(block.number-1)), CategoryIdentifiers.LOWEST);
        } else {
            refundAmount = requests[requestID].executionPowerPrice * requests[requestID].executionPowerPaidFor * markedCount;
        }
        _punishmentRound(requestID, PunishmentCase.INACCURATE_SOLVING, initialGas, markedCount, executorsMarked, refundAmount);
    }

    function _submitRequest(address clientAddress, uint executionPowerPrice, uint executionPowerPaidFor, string memory inputState, string memory codeReference, uint amountOfExecutors, uint256 randomSeed, CategoryIdentifiers executorCategory) private returns (uint) {
        Request memory request = Request({
            id: requests.length,
            clientAddress: clientAddress,
            executionPowerPrice: executionPowerPrice,
            executionPowerPaidFor: executionPowerPaidFor,
            inputState: inputState,
            codeReference: codeReference,
            result: Result({
                data: '',
                issuer: address(0x0)
            }),
            submissionsLocked: false,
            closed: false
        });
        requests.push(request);
        TaskAssignment[] storage taskAssignments = taskAssignmentsMap[request.id];
        uint24 ceiling = getAmountOfActiveExecutorsWithCriteria(executorCategory);
        for (uint8 i = 0; i < amountOfExecutors; i++) {
            taskAssignments.push(TaskAssignment({
                executorAddress: _getAndReserveActiveExecutorByAbsolutePosition(randomSeed % ceiling, request.id, i),
                timestamp: block.timestamp,
                signedResultHash: bytes32(abi.encode(0)),
                unsignedResultHash: bytes32(abi.encode(0)),
                result: Result({
                    data: '',
                    issuer: address(0x0)
                }),
                submitted: false,
                liberated: false
            }));
            randomSeed /= ceiling;
            ceiling--;
        }
        emit requestCreated(request.id, clientAddress);
        return request.id;
    }

    function _closeRequest(uint requestID, uint initialGas) private {
        bytes32[] memory hashes = new bytes32[](taskAssignmentsMap[requestID].length);
        uint8[] memory indexes = new uint8[](taskAssignmentsMap[requestID].length);
        uint8[] memory appearences = new uint8[](taskAssignmentsMap[requestID].length);
        for (uint8 i = 0; i < taskAssignmentsMap[requestID].length; i++) {
            if (taskAssignmentsMap[requestID][i].result.issuer == address(0x0)) {  // These are the truncated executors or the ones marked to be punished
                continue;
            }
            for (uint8 j = 0; j <= i; j++) {
                if (hashes[j] == bytes32(0x0)) {
                    hashes[j] = taskAssignmentsMap[requestID][i].unsignedResultHash;
                    indexes[j] = i;
                    appearences[j] = 1;
                    break;
                } else if (hashes[j] == taskAssignmentsMap[requestID][i].unsignedResultHash) {
                    appearences[j]++;
                    break;
                }
            }
        }
        uint8 assignmentIndexOfMaximum = 0;
        uint8 appearenceIndexOfMaximum = 0;
        for (uint8 i = 0; i < appearences.length; i++) {
            if (appearences[i] > appearences[appearenceIndexOfMaximum]) {  // On a tie, the first one wins
                appearenceIndexOfMaximum = i;
                assignmentIndexOfMaximum = indexes[i];
            }
        }
        // NOTE: all the appearances being zero should never happen, because liberateResult only calls this function when there is at least one valid submission

        // Result posting
        requests[requestID].result = taskAssignmentsMap[requestID][assignmentIndexOfMaximum].result;
        requests[requestID].closed = true;
        emit requestClosed(requestID, appearences[appearenceIndexOfMaximum]);

        // Punishments and payments
        address[] memory executorsToBeRewarded = new address[](appearences[appearenceIndexOfMaximum]);
        uint8 rewardedCount = 0;
        address[] memory executorsToBePunished = new address[](taskAssignmentsMap[requestID].length - appearences[appearenceIndexOfMaximum]);
        uint8 punishedCount = 0;
        for (uint8 i = 0; i < taskAssignmentsMap[requestID].length; i++) {
            if (taskAssignmentsMap[requestID][i].unsignedResultHash == hashes[appearenceIndexOfMaximum]) {
                executorsToBeRewarded[rewardedCount++] = taskAssignmentsMap[requestID][i].executorAddress;
            } else if (taskAssignmentsMap[requestID][i].executorAddress != address(0x0)) {  // This condition catches the executors marked to be punished, but not the truncated ones
                executorsToBePunished[punishedCount++] = taskAssignmentsMap[requestID][i].executorAddress;
            }
        }

        uint individualPayAmount = requests[requestID].executionPowerPaidFor * requests[requestID].executionPowerPrice;
        for (uint8 i = 0; i < rewardedCount; i++) {
            _internalTransferFunds(individualPayAmount, executorsToBeRewarded[i]);
            executorsCollection.busyExecutors[executorsToBeRewarded[i]].accurateSolvings++;
            _unlockExecutor(executorsToBeRewarded[i]);
        }

        if (punishedCount > 0) {
            uint refundAmount = requests[requestID].executionPowerPaidFor * requests[requestID].executionPowerPrice * punishedCount;
            _punishmentRound(requestID, PunishmentCase.INACCURATE_SOLVING, initialGas, punishedCount, executorsToBePunished, refundAmount);
        }
    }

    function _punishmentRound(uint requestID, PunishmentCase punishmentCase, uint initialGas, uint punishedCount, address[] memory executorsToBePunished, uint refundAmount) private returns (bool transferSuccess) {
        uint loopGasOverhead;
        if (punishmentCase == PunishmentCase.INACCURATE_SOLVING) {
            loopGasOverhead = 1; // NOTE: placeholder value, not measured; both cases currently use the same one
        } else {  // PunishmentCase.REGULAR
            loopGasOverhead = 1; // NOTE: placeholder value, not measured
        }
        uint constantGasOverhead = 12345; // NOTE: placeholder value, not measured
        uint estimatedGasSpent = ((initialGas - gasleft()) + ((PUNISH_GAS + loopGasOverhead) * punishedCount) + constantGasOverhead) * tx.gasprice;  // This is just an aproximation, make it generous to favor the client
        uint punishAmount = estimatedGasSpent / punishedCount;
        for (uint8 i = 0; i < punishedCount; i++) {
            // update reputation
            if (punishmentCase == PunishmentCase.INACCURATE_SOLVING) {
                executorsCollection.busyExecutors[executorsToBePunished[i]].inaccurateSolvings++;
            }
            _punishExecutor(executorsToBePunished[i], punishAmount);
        }
        return _internalTransferFunds((punishAmount * punishedCount) + refundAmount, requests[requestID].clientAddress);
    }

    function _punishExecutor(address executorAddress, uint punishAmount) private {
        require(executorsCollection.busyExecutors[executorAddress].executorAddress == executorAddress, "You can only punish a locked executor");
        Executor memory executor = executorsCollection.busyExecutors[executorAddress];
        executor.lockedWei -= punishAmount;
        executor.timesPunished += 1;
        executor.assignedRequestID = 0;
        executor.taskAssignmentIndex = 0;
        executorsCollection.inactiveExecutors[executorAddress] = executor;
        delete executorsCollection.busyExecutors[executorAddress];
        emit executorPunished(executorAddress);
    }

    function _lockExecutor(address executorAddress, uint requestID, uint taskAssignmentIndex) private {
        require(getExecutorStateByAddress(executorAddress) == ExecutorState.ACTIVE, "This address does not belong to an active executor");
        (uint executorIndex, CategoryIdentifiers category) = getIndexAndCategoryOfActiveExecutorByAddress(executorAddress);
        Executor memory executor = executorsCollection.executorCategories[uint8(category)].activeExecutors[executorIndex];
        executor.assignedRequestID = requestID;
        executor.taskAssignmentIndex = taskAssignmentIndex;
        executorsCollection.busyExecutors[executorAddress] = executor;
        delete executorsCollection.executorCategories[uint8(category)].activeExecutors[executorIndex];
        delete executorsCollection.executorCategories[uint8(category)].activeIndexOf[executorAddress];
        executorsCollection.executorCategories[uint8(category)].amountOfActiveExecutors--;
        executorsCollection.amountOfActiveExecutors--;
        emit executorLocked(executorAddress, requestID);
    }

    function _unlockExecutor(address executorAddress) private {
        require(executorsCollection.busyExecutors[executorAddress].executorAddress == executorAddress, "This address does not belong to a locked executor");
        executorsCollection.busyExecutors[executorAddress].assignedRequestID = 0;
        executorsCollection.busyExecutors[executorAddress].taskAssignmentIndex = 0;
        _activateExecutor(executorsCollection.busyExecutors[executorAddress]);
        delete executorsCollection.busyExecutors[executorAddress];
        emit executorUnlocked(executorAddress);
    }

    function _activateExecutor(Executor memory executor) private {
        CategoryIdentifiers category = getExecutorCategory(executor);
        require(executorsCollection.executorCategories[uint8(category)].activeIndexOf[executor.executorAddress] == 0, "This address is already registered as an active executor");
        uint24 executorIndex;
        for (executorIndex = 1; executorIndex < executorsCollection.executorCategories[uint8(category)].activeExecutors.length; executorIndex++) {
            if (executorsCollection.executorCategories[uint8(category)].activeExecutors[executorIndex].executorAddress == address(0x0)) {
                break;
            }
        }
        if (executorIndex == executorsCollection.executorCategories[uint8(category)].activeExecutors.length) {
            executorsCollection.executorCategories[uint8(category)].activeExecutors.push(executor);
        } else {
            executorsCollection.executorCategories[uint8(category)].activeExecutors[executorIndex] = executor;
        }
        executorsCollection.executorCategories[uint8(category)].activeIndexOf[executor.executorAddress] = executorIndex;
        executorsCollection.executorCategories[uint8(category)].amountOfActiveExecutors++;
        executorsCollection.amountOfActiveExecutors++;
    }
}