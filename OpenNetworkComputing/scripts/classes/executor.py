from scripts.classes.executionState import ExecutionState
from scripts.classes.utils.logger import Logger
from enum import IntEnum


class ExecutorState(IntEnum):
    """Mirror of the broker's ExecutorState enum, which the contract returns as a number."""
    ACTIVE = 0
    INACTIVE = 1
    LOCKED = 2


@Logger.LogClassMethods()
class Executor:
    """Executor account acting on a broker: registration, pausing, hash submission and result liberation."""

    def __init__(self, broker, account, register=False, stake=None, gas_price=0):
        self.resultsBuffer = {}
        self.broker = broker
        self.account = account
        if register:
            if stake == None:
                stake = broker.BASE_STAKE_AMOUNT()
            self.registrationCost = self.broker.registerExecutor({"from": self.account, "value": stake, "gas_price": gas_price}).gas_used
    
    def getData(self):
        """Return this executor's record in the broker as a dict."""
        return dict(self.broker.getExecutorByAddress(self.account))
    
    def getAssignment(self):
        """Return the task assignment that this executor's record points to, as a dict."""
        data = self.getData()
        return dict(self.broker.taskAssignmentsMap(data["assignedRequestID"], data["taskAssignmentIndex"]))
    
    def getState(self):
        """Return this executor's state as reported by the broker."""
        return self.broker.getExecutorStateByAddress(self.account)

    def pauseExecutor(self, withdraw=False):
        """Pause this executor in the broker, optionally withdrawing its stake."""
        return self.broker.pauseExecutor(withdraw, {"from": self.account})
    
    def activateExecutor(self, funds=0):
        """Reactivate this paused executor in the broker, sending funds to add to its stake."""
        return self.broker.activateExecutor({"from": self.account, "value": funds})

    def solveRound(self):
        """Unfinished: meant to read the assigned request when locked; the check compares the broker's numeric state to "locked", so it never passes."""
        # NOTE: unfinished: the result is not computed, buffered, submitted or liberated here; the tests call those steps directly
        if self.broker.getExecutorStateByAddress(self.account) == "locked":
            executor = dict(self.broker.getExecutorByAddress(self.account))
            request = dict(self.broker.requests(executor["assignedRequestID"]))

    def _calculateFinalState(self, requestID, state_value=0):
        """Return the buffered result for the request, creating it from state_value on the first call."""
        assert self.getData()["assignedRequestID"] == requestID, "You are not assigned to this request"
        if requestID in self.resultsBuffer:
            return self.resultsBuffer[requestID]
        request = dict(self.broker.requests(requestID))
        inputState = request["inputState"]
        codeReference = request["codeReference"]
        executionPower = request["executionPowerPaidFor"]
        self.resultsBuffer[requestID] = ExecutionState(state_value, self.account.address) # NOTE: placeholder, the referenced code is not executed; the result is just state_value
        return self.resultsBuffer[requestID]

    def _submitSignedHash(self, requestID, resultState=None):
        """Submit to the broker the commitment hash of the given result, or of the buffered one."""
        if resultState == None:
            resultState = self.resultsBuffer[requestID]
        return self.broker.submitSignedResultHash(requestID, resultState.getSignedHash(), {"from": self.account})
    
    def _liberateResult(self, requestID):
        """Reveal to the broker the buffered result of the request and its salt."""
        return self.broker.liberateResult(requestID, self.resultsBuffer[requestID].toTuple(), self.resultsBuffer[requestID].salt, {"from": self.account})