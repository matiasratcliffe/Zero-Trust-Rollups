from brownie import ExecutionBroker, PrimeFinder, DummyClient, config, network
from scripts.classes.utils.accountsManager import Accounts
from scripts.classes.utils.logger import Logger


@Logger.LogClassMethods()
class BrokerFactory:
    """Deploys and looks up ExecutionBroker contracts."""
    ACCEPTANCE_GRACE_PERIOD = 5
    CONFIRMERS_FEE_PERCENTAGE = 10
    AMOUNT_OF_CONFIRMERS = 2

    def getInstance():
        """Return the broker set in the config, else the last one deployed, else a newly deployed one."""
        if "brokerContractAddress" in config["networks"][network.show_active()]:
            return BrokerFactory.at(address=config["networks"][network.show_active()]["brokerContractAddress"])
        elif (BrokerFactory.count() > 0):
            return BrokerFactory.at(index=-1)
        else:
            return BrokerFactory.create(Accounts.getAccount())

    def create(account=None):
        """Deploy a new ExecutionBroker with this class's parameters, from the given or a random account."""
        if account == None:
            account = Accounts.getAccount()
        return ExecutionBroker.deploy(
            BrokerFactory.ACCEPTANCE_GRACE_PERIOD,
            BrokerFactory.CONFIRMERS_FEE_PERCENTAGE,
            BrokerFactory.AMOUNT_OF_CONFIRMERS,
            {"from": account},
            publish_source=config["networks"][network.show_active()]["verify"]
        )

    def at(index=None, address=None):
        """Return the ExecutionBroker at the given address or deployment index; exactly one must be given."""
        if address and not index:
            return ExecutionBroker.at(address)
        if index and not address:
            return ExecutionBroker[index]
        raise ValueError("This method requires 1 keyValue parameter (address XOR index)")

    def count():
        """Return the number of ExecutionBroker deployments known to Brownie."""
        return len(ExecutionBroker)

@Logger.LogClassMethods()
class ClientFactory:
    """Deploys and looks up PrimeFinder client contracts."""
    def getInstance():
        """Return the client set in the config, else the last one deployed, else a newly deployed one."""
        if "clientContractAddress" in config["networks"][network.show_active()]:
            return ClientFactory.at(address=config["networks"][network.show_active()]["clientContractAddress"])
        elif (ClientFactory.count() > 0):
            return ClientFactory.at(index=-1)
        else:
            return ClientFactory.create(broker=BrokerFactory.getInstance(), owner=Accounts.getAccount())

    def create(broker, owner=None, gas_price=None):
        """Deploy a new PrimeFinder linked to the given broker, from the given or a random account."""
        if owner == None:
            owner = Accounts.getAccount()
        transactionMetadata = {"from": owner}
        if gas_price != None:
            transactionMetadata["gas_price"] = gas_price
        return PrimeFinder.deploy(
            broker.address,
            transactionMetadata,
            publish_source=config["networks"][network.show_active()]["verify"]
        )
    
    def at(index=None, address=None):
        """Return the PrimeFinder at the given address or deployment index; exactly one must be given."""
        if address and not index:
            return PrimeFinder.at(address)
        if index and not address:
            return PrimeFinder[index]
        raise ValueError("This method requires 1 keyValue parameter (address XOR index)")

    def count():
        """Return the number of PrimeFinder deployments known to Brownie."""
        return len(PrimeFinder)

class DummyFactory:
    """Deploys and looks up DummyClient contracts."""
    def getInstance():
        """Return a PrimeFinder through ClientFactory (config, last deployed or new)."""
        if "clientContractAddress" in config["networks"][network.show_active()]:
            return ClientFactory.at(address=config["networks"][network.show_active()]["clientContractAddress"])
        elif (ClientFactory.count() > 0):
            return ClientFactory.at(index=-1)
        else:
            return ClientFactory.create(broker=BrokerFactory.getInstance(), owner=Accounts.getAccount())

    def create(broker, owner=None, gas_price=None):
        """Deploy a new DummyClient linked to the given broker, from the given or a random account."""
        if owner == None:
            owner = Accounts.getAccount()
        transactionMetadata = {"from": owner}
        if gas_price != None:
            transactionMetadata["gas_price"] = gas_price
        return DummyClient.deploy(
            broker.address,
            transactionMetadata,
            publish_source=config["networks"][network.show_active()]["verify"]
        )
    
    def at(index=None, address=None):
        """Return the DummyClient at the given address or deployment index; exactly one must be given."""
        if address and not index:
            return DummyClient.at(address)
        if index and not address:
            return DummyClient[index]
        raise ValueError("This method requires 1 keyValue parameter (address XOR index)")

    def count():
        """Return the number of DummyClient deployments known to Brownie."""
        return len(DummyClient)