from scripts.classes.utils.contractProvider import APIConsumerFactory, BrokerFactory
from scripts.classes.utils.accountsManager import Accounts
from brownie.convert.datatypes import HexString
from eth_abi import encode
import re


class APIConsumer:
    """Owner-side wrapper around a deployed APIConsumer client contract."""
    def __init__(self, APIConsumerContract):
        self.client = APIConsumerFactory.at(address=APIConsumerContract.address)
        self.owner = Accounts.getFromKey(self.client.owner())

    def _getFunctionTypes(self):
        """Return the request input's ABI tuple type, in a one-item list, from getInputDataStructure."""
        memberRegex = r"([A-Za-z][A-Za-z0-9]*)\s+[_A-Za-z][_A-Za-z0-9]*;"
        dataStruct = self.client.getInputDataStructure()
        return ["("+",".join(re.findall(memberRegex, dataStruct))+")"]

    def _encodeInput(self, data):
        """ABI-encode the input values as the contract's request input tuple."""
        return HexString(encode(self._getFunctionTypes(), [tuple(data)]), "bytes")
    
    def createRequest(self, data, payment=1e+10, funds=0, gasPrice=None):
        """Submit a request from the owner account, sending `funds` wei along, and return its ID."""
        transactionData = { "from": self.owner, "value": funds }
        if (gasPrice != None):
            transactionData["gas_price"] = gasPrice
        request = self.client.submitRequest(
            payment,
            self._encodeInput(data),
            transactionData
        )
        request.wait(1)
        return request.return_value

    def cancelRequest(self, requestID):
        """Cancel a request from the owner account and return the transaction."""
        transaction = self.client.cancelRequest(requestID, {"from": self.owner})
        transaction.wait(1)
        return transaction

    def sendFunds(self, amount):
        """Deposit `amount` wei from the owner account in the client contract."""
        return self.client.sendFunds({"from": self.owner, "value": amount})

    def withdrawFunds(self, amount):
        """Withdraw `amount` wei from the client contract to the owner account."""
        return self.client.withdrawFunds(amount, {"from": self.owner})

    def getFunds(self):
        """Return the client contract's balance in wei."""
        return self.client.balance()
    
    def publicizeRequest(self, requestID):
        """Ask the broker to emit the creation event of a request again."""
        broker = BrokerFactory.at(address=self.client.brokerContract())
        broker.publicizeRequest(requestID, {"from": self.owner})