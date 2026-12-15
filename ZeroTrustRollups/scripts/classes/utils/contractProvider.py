from brownie import ExecutionBroker, APIProvider, APIConsumer, config, network
from scripts.classes.utils.accountsManager import Accounts
from scripts.classes.utils.logger import Logger


@Logger.LogClassMethods()
class BrokerFactory:
    """Deploys and retrieves ExecutionBroker contracts."""
    ACCEPTANCE_STAKE = 0  # In Wei. NOTE: the stake is disabled; the alternative value 1e15 was about 2 dollars
    ACCEPTANCE_GRACE_PERIOD = 5

    def getInstance():
        """Return the ExecutionBroker set in the network config, else the last deployed, else a new one."""
        if "brokerContractAddress" in config["networks"][network.show_active()]:
            return BrokerFactory.at(address=config["networks"][network.show_active()]["brokerContractAddress"])
        elif (BrokerFactory.count() > 0):
            return BrokerFactory.at(index=-1)
        else:
            return BrokerFactory.create(Accounts.getAccount())

    def create(account=None):
        """Deploy an ExecutionBroker from the given account, or a random one, and return it."""
        if account == None:
            account = Accounts.getAccount()
        ExecutionBroker.deploy(
            BrokerFactory.ACCEPTANCE_STAKE,
            BrokerFactory.ACCEPTANCE_GRACE_PERIOD,
            {"from": account},
            publish_source=config["networks"][network.show_active()]["verify"]
        )
        return BrokerFactory.at(index=-1)
    
    def at(index=None, address=None):
        """Return the ExecutionBroker at an address or at a deployment index; exactly one must be given."""
        if address and not index:
            return ExecutionBroker.at(address)
        if index and not address:
            return ExecutionBroker[index]
        raise "This method requires 1 keyValue parameter (address XOR index)"

    def count():
        """Return the number of ExecutionBroker deployments known to Brownie."""
        return len(ExecutionBroker)

@Logger.LogClassMethods()
class APIProviderFactory:
    """Deploys and retrieves APIProvider contracts."""
    def getInstance():
        """Return the APIProvider set in the network config, else the last deployed, else a new one."""
        if "APIProviderContractAddress" in config["networks"][network.show_active()]:
            return APIProviderFactory.at(address=config["networks"][network.show_active()]["APIProviderContractAddress"])
        elif (APIProviderFactory.count() > 0):
            return APIProviderFactory.at(index=-1)
        else:
            return APIProviderFactory.create(Accounts.getAccount())

    def create(account=None):
        """Deploy an APIProvider from the given account, or a random one, and return it."""
        if account == None:
            account = Accounts.getAccount()
        APIProvider.deploy(
            {"from": account},
            publish_source=config["networks"][network.show_active()]["verify"]
        )
        return APIProviderFactory.at(index=-1)
    
    def at(index=None, address=None):
        """Return the APIProvider at an address or at a deployment index; exactly one must be given."""
        if address and not index:
            return APIProvider.at(address)
        if index and not address:
            return APIProvider[index]
        raise "This method requires 1 keyValue parameter (address XOR index)"

    def count():
        """Return the number of APIProvider deployments known to Brownie."""
        return len(APIProvider)

@Logger.LogClassMethods()
class APIConsumerFactory:
    """Deploys and retrieves APIConsumer contracts."""
    def getInstance():
        """Return the APIConsumer set in the network config, else the last deployed, else a new one."""
        if "APIConsumerContractAddress" in config["networks"][network.show_active()]:
            return APIConsumerFactory.at(address=config["networks"][network.show_active()]["APIConsumerContractAddress"])
        elif (APIConsumerFactory.count() > 0):
            return APIConsumerFactory.at(index=-1)
        else:
            return APIConsumerFactory.create(BrokerFactory.getInstance(), APIProviderFactory.getInstance(), Accounts.getAccount())

    def create(broker, apiProvider, account=None):
        """Deploy an APIConsumer bound to a broker and a provider, from the given or a random account."""
        if account == None:
            account = Accounts.getAccount()
        APIConsumer.deploy(
            broker.address,
            apiProvider.address,
            {"from": account},
            publish_source=config["networks"][network.show_active()]["verify"]
        )
        return APIConsumerFactory.at(index=-1)
    
    def at(index=None, address=None):
        """Return the APIConsumer at an address or at a deployment index; exactly one must be given."""
        if address and not index:
            return APIConsumer.at(address)
        if index and not address:
            return APIConsumer[index]
        raise "This method requires 1 keyValue parameter (address XOR index)"

    def count():
        """Return the number of APIConsumer deployments known to Brownie."""
        return len(APIConsumer)