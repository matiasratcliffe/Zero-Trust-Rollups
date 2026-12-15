import base64
import hashlib
from Crypto import Random
from Crypto.Cipher import AES
from eth_utils import keccak
from eth_abi import encode
from random import randint
from brownie import TS3000
from scripts.classes.utils.logger import Logger


@Logger.LogClassMethods()
class AESCipher(object):
    """AES-CBC cipher keyed with the SHA-256 digest of the hex form of the given key bytes."""

    def __init__(self, passcode: int):
        self.bs = AES.block_size
        self.key = hashlib.sha256(passcode.hex().encode()).digest()

    def encryptFile(self, fileName):
        """Read a text file and return its contents encrypted."""
        with open(fileName, "r") as f:
            fileContents = f.read()
            return self.encrypt(fileContents)

    def encrypt(self, raw):
        """Encrypt a string under a random IV and return the IV plus ciphertext, base64-encoded."""
        iv = Random.new().read(AES.block_size)
        cipher = AES.new(self.key, AES.MODE_CBC, iv)
        return base64.b64encode(iv + cipher.encrypt(self._pad(raw.encode())))

    def decryptFile(self, fileName):
        """Read a file holding the output of encrypt and return it decrypted."""
        with open(fileName, "r") as f:
            fileContents = f.read()
            return self.decrypt(fileContents)

    def decrypt(self, enc):
        """Decrypt the base64-encoded IV plus ciphertext and return the original string."""
        enc = base64.b64decode(enc)
        iv = enc[:AES.block_size]
        cipher = AES.new(self.key, AES.MODE_CBC, iv)
        return self._unpad(cipher.decrypt(enc[AES.block_size:])).decode('utf-8')

    def _pad(self, s):
        """Append zero bytes up to the next multiple of the block size."""
        return s + (self.bs - len(s) % self.bs) * bytes(0x01)

    def _unpad(self, s):
        """Remove the trailing zero bytes added by _pad."""
        for i in range(1, len(s) - 1):
            if s[-i] != 0:
                break
        i -= 1
        return s[:-i] if i > 0 else s

@Logger.LogClassMethods()
class TS3000Requestor:
    """Encrypts a file with a new chained key and deploys the TS3000 client that gets the key mined."""

    def __init__(self, broker, account, textFileToEncrypt, paymentPerFragment: int = 1e12, numberOfKeyFragments: int = 50, difficulty: int = 10, timeFramePerFragment = 0, gas_price=0):
        self.broker = broker
        self.owner = account
        firstLocalHash, globalHashes, passcode = self._generateKeyFragments(numberOfKeyFragments, difficulty)
        self.cipher = AESCipher(passcode)
        with open(textFileToEncrypt + ".encrypted", "w") as f:
            f.write(str(self.cipher.encryptFile(textFileToEncrypt))[2:-1])
        self.client = TS3000.deploy(broker.address, textFileToEncrypt + ".encrypted", firstLocalHash, globalHashes, timeFramePerFragment, difficulty, {'from': account, 'value': paymentPerFragment, "gas_price": gas_price})

    def _generateKeyFragments(self, size: int, difficulty: int):
        """Return the first local hash, each fragment's global hash and the final key of a random chain."""
        globalHashes = []
        localHashes = [keccak(encode(['uint'], [randint(0, int('9' * difficulty))]))]
        for i in range(size):
            passcode = randint(0, int('9' * difficulty))
            globalHashes.append(keccak(encode(['uint', 'bytes32'], [passcode, localHashes[i]])))
            localHashes.append(keccak(encode(['bytes32', 'uint'], [localHashes[i], passcode])))
        return localHashes[0], globalHashes, localHashes[-1]
    
    def getInitialRequestID(self):
        """Return the ID of the request created when the client was deployed."""
        return self.client.tx.events["requestCreated"]["requestID"]