from scripts.classes.utils.contractProvider import BrokerFactory
from scripts.classes.utils.accountsManager import Accounts
from scripts.classes.utils.logger import Logger
import pytest


class TestForeignClient:
    """Checks that the broker itself rejects what BaseClient would, for a client that does not extend it.

    The client here is a plain account, which calls the broker directly."""
    PAYMENT = 10**15
    INSURANCE = 10**15

    def setup_method(self, method):
        Logger.indentationLevel=0
        self.client = Accounts.getFromIndex(0)
        self.executor = Accounts.getFromIndex(1)
        self.broker = BrokerFactory.create(self.client)

    def _createRequest(self):
        fees = (self.PAYMENT * self.broker.AMOUNT_OF_CONFIRMERS() * self.broker.CONFIRMERS_FEE_PERCENTAGE()) // 100
        self.broker.submitRequest((1, "0x"), self.PAYMENT, 0, self.INSURANCE, 0, {"from": self.client, "value": self.PAYMENT + fees})
        return self.broker.requestCount() - 1

    def _createSubmittedRequest(self):
        reqID = self._createRequest()
        self.broker.acceptRequest(reqID, {"from": self.executor, "value": self.INSURANCE})
        self.broker.submitResult(reqID, "0x01", {"from": self.executor})
        return reqID

    def test_payment_is_claimed_only_once(self):
        self._createRequest()  # a second request, whose payment a repeated claim would take
        reqID = self._createSubmittedRequest()
        originalBalance = self.executor.balance()
        self.broker.claimPayment(reqID, {"from": self.client})
        assert self.broker.requests(reqID)["submission"]["solidified"] == True
        assert self.executor.balance() == originalBalance + self.PAYMENT + self.INSURANCE
        with pytest.raises(Exception, match="This request has already been solidified"):
            self.broker.claimPayment(reqID, {"from": self.client})
        assert self.executor.balance() == originalBalance + self.PAYMENT + self.INSURANCE

    def test_claim_needs_a_submission(self):
        reqID = self._createRequest()
        with pytest.raises(Exception, match="There are no submissions for this request"):
            self.broker.claimPayment(reqID, {"from": self.client})

    def test_solidified_submission_cannot_be_challenged(self):
        reqID = self._createSubmittedRequest()
        self.broker.claimPayment(reqID, {"from": self.client})
        with pytest.raises(Exception, match="This request has already been solidified"):
            self.broker.challengeSubmission(reqID, self.client, {"from": self.client})

    def test_challenge_needs_a_submission(self):
        reqID = self._createRequest()
        with pytest.raises(Exception, match="There are no submissions for this request"):
            self.broker.challengeSubmission(reqID, self.client, {"from": self.client})
