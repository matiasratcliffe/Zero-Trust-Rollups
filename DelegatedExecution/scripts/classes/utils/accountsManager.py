from brownie import network, config, accounts
from random import randint


class Accounts:
    """Static helpers to load and pick the Brownie accounts used by scripts and tests."""
    def getAccount():
        """Return a random loaded account, loading the configured ones first if there are none."""
        if Accounts.count() == 0:
            Accounts._loadAccounts()
        return Accounts.getFromIndex(randint(0, len(accounts)-1))
    
    def count():
        """Return the number of loaded accounts."""
        return len(accounts)

    def _loadAccounts():
        """Add the wallets configured for the active network, or raise if the config has no entry for it."""
        if network.show_active() in config:
            for privateKey in config[network.show_active()]["wallets"]:
                accounts.add(privateKey)
        else:
            raise BaseException(f"No accounts provided for network: {network.show_active()}")

    def getFromIndex(index):
        """Return the loaded account at the given index."""
        return accounts[index]

    def getFromKey(key):
        """Return the loaded account whose address is the given key."""
        return accounts.at(key)