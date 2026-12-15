from scripts.classes.utils.contractProvider import ClientFactory, DummyFactory
from scripts.classes.utils.logger import Logger
import time


@Logger.LogClassMethods()
class Executor:
    """Off-chain agent that solves the broker's requests and challenges wrong submissions."""
    def __init__(self, account, broker, populateBuffers):
        self._listenForEvents = True
        self._minPayment = 1
        self._maxInsurance = 1e+18
        self._maxDelay = 60 * 60 * 24
        self.account = account
        self.broker = broker
        self.unacceptedRequests = []
        self.unsolidifiedSubmissions = []
        if (populateBuffers):
            self._populateBuffers()
        def addUnacceptedRequest(event):
            """Buffer the event's request as unaccepted if its payment, insurance and claim delay are acceptable."""
            Logger.log(f"{self} detected -> Event[{event.event}]: {dict(event.args)}", logIndentation=0)
            request = self.broker.requests(event.args.requestID)
            payment = request[2] - request[3]
            challengeInsurance = request[4]
            claimDelay = request[5]
            if self._listenForEvents and event.args.requestID not in self.unacceptedRequests:
                if payment >= self._minPayment and challengeInsurance <= self._maxInsurance and claimDelay <= self._maxDelay:
                    self.unacceptedRequests.append(event.args.requestID)
        def addUnsolidifiedSubmission(event):
            """Buffer the event's request for a challenge check unless this executor submitted the result."""
            Logger.log(f"{self} detected -> Event[{event.event}]: {dict(event.args)}", logIndentation=0)
            if self._listenForEvents and event.args.submitter != self.account and event.args.requestID not in self.unsolidifiedSubmissions:  # NOTE: the request is not fetched from the broker to check whether a challenge is worth its gas/insurance
                self.unsolidifiedSubmissions.append(event.args.requestID)
        def removeUnacceptedRequest(event):
            """Drop the event's request from the unaccepted requests buffer."""
            Logger.log(f"{self} detected -> Event[{event.event}]: {dict(event.args)}", logIndentation=0)
            if event.args.requestID in self.unacceptedRequests:
                self.unacceptedRequests.remove(event.args.requestID)
        def removeUnsolidifiedSubmission(event):
            """Drop the event's request from the unsolidified submissions buffer."""
            Logger.log(f"{self} detected -> Event[{event.event}]: {dict(event.args)}", logIndentation=0)
            if event.args.requestID in self.unsolidifiedSubmissions:
                self.unsolidifiedSubmissions.remove(event.args.requestID)
        self.broker.events.subscribe("requestCreated", addUnacceptedRequest)
        self.broker.events.subscribe("acceptanceCancelled", addUnacceptedRequest)
        self.broker.events.subscribe("requestCancelled", removeUnacceptedRequest)
        self.broker.events.subscribe("requestAccepted", removeUnacceptedRequest)
        self.broker.events.subscribe("resultSubmitted", addUnsolidifiedSubmission)
        self.broker.events.subscribe("requestSolidified", removeUnsolidifiedSubmission)

    def _populateBuffers(self):
        """Rebuild both buffers from the requests currently stored in the broker."""
        self.unacceptedRequests = []
        self.unsolidifiedSubmissions = []
        requests = [self.broker.requests(reqID) for reqID in range(self.broker.requestCount())]
        for index, req in enumerate(requests):
            if not req.dict()['cancelled']:
                if int(req.dict()['acceptance'][0], 16) == 0:
                    Logger.log(f"Added request {index} to unaccepted requests")
                    self.unacceptedRequests.append(index)
                elif int(req.dict()['submission'][0], 16) != 0 and not req.dict()['submission'][3]:
                    Logger.log(f"Added request {index} to unsolidified submissions")
                    self.unsolidifiedSubmissions.append(index)
    
    def __str__(self):
        return f"Executor ({str(self.account)[:6]}..{str(self.account)[-3:]})"

    def _acceptRequest(self, requestID, gas_price=0):
        """Accept the request, staking its challenge insurance, and return the transaction."""
        request = self.broker.requests(requestID).dict()
        transaction = self.broker.acceptRequest(requestID, {'from': self.account, 'value': request['challengeInsurance'], 'gas_price': gas_price})
        transaction.wait(1)
        if requestID in self.unacceptedRequests:
            self.unacceptedRequests.pop(self.unacceptedRequests.index(requestID))
        return transaction

    def _cancelAcceptance(self, requestID):
        """Cancel this executor's acceptance of the request and return the transaction."""
        transaction = self.broker.cancelAcceptance(requestID, {'from': self.account})
        transaction.wait(1)
        return transaction

    def _computeResult(self, requestID):
        """Compute the request's result with a read-only call to its client's clientLogic."""
        try:
            client = ClientFactory.at(address=self.broker.requests(requestID).dict()['client'])
        except:
            client = DummyFactory.at(address=self.broker.requests(requestID).dict()['client'])
        return client.clientLogic(self.broker.requests(requestID).dict()['input'])

    def _submitResult(self, requestID, result, gas_price=0):
        """Submit the result for the request and return the transaction."""
        transaction = self.broker.submitResult(requestID, result, {'from': self.account, 'gas_price': gas_price})
        transaction.wait(1)
        return transaction

    def _confirmResult(self, requestID):
        """Confirm the request's submitted result, paying the confirmer deposit, and return the transaction."""
        insurance = int((self.broker.requests(requestID).dict()["challengeInsurance"] * self.broker.CONFIRMERS_FEE_PERCENTAGE()) / 100)
        transaction = self.broker.confirmResult(requestID, {"value": insurance, "from": self.account})
        transaction.wait(1)
        return transaction

    def _challengeSubmission(self, requestID):
        """Challenge the request's submission through its client and return the transaction."""
        try:
            client = ClientFactory.at(address=self.broker.requests(requestID).dict()['client'])
        except:
            client = DummyFactory.at(address=self.broker.requests(requestID).dict()['client'])
        transaction = client.challengeSubmission(requestID, {'from': self.account})
        transaction.wait(1)
        if requestID in self.unsolidifiedSubmissions:
            self.unsolidifiedSubmissions.pop(self.unsolidifiedSubmissions.index(requestID))
        return transaction

    def _claimPayment(self, requestID, gas_price=0):
        """Claim the payment for the request through its client and return the transaction."""
        try:
            client = ClientFactory.at(address=self.broker.requests(requestID).dict()['client'])
        except:
            client = DummyFactory.at(address=self.broker.requests(requestID).dict()['client'])
        return client.claimPayment(requestID, {'from': self.account, 'gas_price': gas_price})

    def solverLoopRound(self):
        """Accept the first buffered request and, if the acceptance holds, compute and submit its result."""
        if len(self.unacceptedRequests) > 0:
            requestID = self.unacceptedRequests.pop(0)
            self._acceptRequest(requestID)
            time.sleep(2)
            if str(self.broker.requests(requestID).dict()['acceptance'][0]) == self.account.address:
                result = self._computeResult(requestID)
                self._submitResult(requestID, result)
        else:
            Logger.log("Unaccepted requests buffer empty")

    def challengerLoopRound(self):
        """Recompute the first buffered submission and challenge it if the result differs."""
        if len(self.unsolidifiedSubmissions) > 0:
            requestID = self.unsolidifiedSubmissions.pop(0)
            request = self.broker.requests(requestID)
            result = self._computeResult(requestID)
            if result != request[8][2]:
                self._challengeSubmission(requestID)
            else:
                Logger.log("Result matches!")
        else:
            Logger.log("Unsolidified submissions buffer empty")
