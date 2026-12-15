from eth_utils import keccak
from eth_abi import encode
from os import urandom


class ExecutionState:
    """Result of an execution, with the address that signs it and a random salt for its commitment."""

    def __init__(self, data, address):
        self.signingAddress = address
        self.data = str(data)
        self.salt = urandom(32)
    
    def toTuple(self):
        """Return the (data, signingAddress) pair, laid out like the contract's Result struct."""
        return (self.data, self.signingAddress)
    
    def getSignedHash(self):
        """Return the commitment: keccak of the ABI-encoded result tuple and salt."""
        return keccak(encode(['(string,address)', 'bytes32'], [self.toTuple(), self.salt]))

    def __eq__(self, other) -> bool:
        return self.__class__ == other.__class__ and self.data == other.data