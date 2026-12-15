from brownie import network, config, accounts
from random import randint


class Accounts:
    """Static helpers over the Brownie accounts container."""
    def getAccount():
        """Return a random account, loading the configured wallets first when no account is available."""
        if Accounts.count() == 0:
            Accounts._loadAccounts()
        return Accounts.getFromIndex(randint(0, len(accounts)-1))
    
    def count():
        """Return the number of available accounts."""
        return len(accounts)

    def _loadAccounts():
        """Add the wallets configured for the active network; raise if the network has no entry."""
        if network.show_active() in config:
            for privateKey in config[network.show_active()]["wallets"]:
                accounts.add(privateKey)
        else:
            raise BaseException(f"No accounts provided for network: {network.show_active()}")

    def getFromIndex(index):
        """Return the account at the given index."""
        return accounts[index]

    def getFromKey(key):
        """Return the account that has the given address."""
        return accounts.at(key)