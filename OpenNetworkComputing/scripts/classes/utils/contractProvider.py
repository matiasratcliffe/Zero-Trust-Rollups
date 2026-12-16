from brownie import ExecutionBroker, config, network
from scripts.classes.utils.accountsManager import Accounts
from scripts.classes.utils.logger import Logger


@Logger.LogClassMethods()
class BrokerFactory:
    """Deploys ExecutionBroker contracts and retrieves the deployed ones."""
    DEFAULT_EXECUTION_TIME_FRAME = 5
    BASE_STAKE_AMOUNT = 1e9
    MAXIMUM_EXECUTION_POWER_ALLOWED = 10000
    MAXIMUM_NUMBER_OF_EXECUTORS_ALLOWED = 7

    def getInstance():
        """Return the broker set in the network config, else the last one deployed, else a new one."""
        if "brokerContractAddress" in config["networks"][network.show_active()]:
            return BrokerFactory.at(address=config["networks"][network.show_active()]["brokerContractAddress"])
        elif (BrokerFactory.count() > 0):
            return BrokerFactory.at(index=-1)
        else:
            return BrokerFactory.create(Accounts.getAccount())

    def create(account=None):
        """Deploy a new ExecutionBroker with the class defaults and return it."""
        if account == None:
            account = Accounts.getAccount()
        ExecutionBroker.deploy(
            BrokerFactory.DEFAULT_EXECUTION_TIME_FRAME,
            BrokerFactory.BASE_STAKE_AMOUNT,
            BrokerFactory.MAXIMUM_EXECUTION_POWER_ALLOWED,
            BrokerFactory.MAXIMUM_NUMBER_OF_EXECUTORS_ALLOWED,
            {"from": account},
            publish_source=config["networks"][network.show_active()]["verify"]
        )
        return BrokerFactory.at(index=-1)
    
    def at(index=None, address=None):
        """Return the broker at an address or at a deployment index; exactly one of them must be given."""
        if address and not index:
            return ExecutionBroker.at(address)
        if index and not address:
            return ExecutionBroker[index]
        raise ValueError("This method requires 1 keyValue parameter (address XOR index)")

    def count():
        """Return the number of ExecutionBroker deployments known to Brownie."""
        return len(ExecutionBroker)