from brownie import ForeignClient
from scripts.classes.utils.contractProvider import BrokerFactory
from scripts.classes.utils.accountsManager import Accounts
from scripts.classes.utils.logger import Logger
import pytest


class TestForeignClient:
    """Checks that the broker itself rejects what BaseClient would, for a client that does not extend it."""
    PAYMENT = 10**15

    def setup_method(self, method):
        Logger.indentationLevel=0
        self.owner = Accounts.getFromIndex(0)
        self.executor = Accounts.getFromIndex(1)
        self.broker = BrokerFactory.create(self.owner)
        self.client = ForeignClient.deploy(self.broker.address, {"from": self.owner})

    def _createRequest(self):
        self.client.submitRequest({"from": self.owner, "value": self.PAYMENT})
        return self.broker.requestCount() - 1

    def test_result_is_paid_only_once(self):
        self._createRequest()  # a second request, whose payment a repeated payout would take
        reqID = self._createRequest()
        stake = self.broker.ACCEPTANCE_STAKE()
        self.broker.acceptRequest(reqID, {"from": self.executor, "value": stake})
        originalBalance = self.executor.balance()
        self.client.submitResult(reqID, {"from": self.owner})
        assert self.broker.requests(reqID)["closed"] == True
        assert self.executor.balance() == originalBalance + self.PAYMENT + stake
        with pytest.raises(Exception, match="The request is closed"):
            self.client.submitResult(reqID, {"from": self.owner})
        assert self.executor.balance() == originalBalance + self.PAYMENT + stake

    def test_result_needs_an_executor(self):
        reqID = self._createRequest()
        with pytest.raises(Exception, match="There is no acceptor for the provided requestID"):
            self.client.submitResult(reqID, {"from": self.owner})
        assert self.broker.requests(reqID)["closed"] == False
