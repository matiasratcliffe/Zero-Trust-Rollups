from brownie import network, config, accounts
from random import randint


class Accounts:
    """Static helpers over Brownie's list of accounts."""
    def getAccount():
        """Return a random account, first loading the configured wallets if no account is loaded."""
        if Accounts.count() == 0:
            Accounts._loadAccounts()
        return Accounts.getFromIndex(randint(0, len(accounts)-1))
    
    def count():
        """Return the number of loaded accounts."""
        return len(accounts)

    def _loadAccounts():
        """Add the wallets configured for the active network, or raise if it has no configuration."""
        if network.show_active() in config:
            for privateKey in config[network.show_active()]["wallets"]:
                accounts.add(privateKey)
        else:
            raise BaseException(f"No accounts provided for network: {network.show_active()}")

    def addLocalAccount(key=None):
        """Add and return an account for a private key, or for a newly generated one if none is given."""
        return accounts.add(key)

    def getFromIndex(index):
        """Return the loaded account at the given index."""
        return accounts[index]

    def getFromKey(key):
        """Return the loaded account that has the given address."""
        return accounts.at(key)