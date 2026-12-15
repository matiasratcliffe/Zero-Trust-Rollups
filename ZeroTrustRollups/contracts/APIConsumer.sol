// SPDX-License-Identifier: GPL-3.0

pragma solidity >=0.7.0 <0.9.0;

import "./APIProvider.sol";
import "./BaseClient.sol";

import "./utils/Strings.sol";


struct Input {
    string apiIdentifier;
}

struct APIResponse {
    bytes response;
    bytes signature;
}

/// @notice Sample API oracle client: accepts a response only if the API's registered address signed it.
contract APIConsumer is BaseClient {

    APIProvider public provider;
    
    constructor(address brokerAddress, address apiProviderAddress) BaseClient(brokerAddress) {
        provider = APIProvider(apiProviderAddress);
    }

    /// @notice Submits an API request to the broker with no post-processing gas; owner only.
    function submitRequest(uint payment, bytes memory input) public onlyOwner payable returns (uint) {
        return super.submitRequest(payment, input, 0);
    }

    /// @notice Returns whether the response was signed by the address registered for the requested API.
    /// @dev Reverts if the API identifier is not registered or the signature is not 65 bytes long.
    function checkResult(bytes calldata inputData, bytes calldata resultData) external override view returns (bool) {
        Input memory input = abi.decode(inputData, (Input));
        APIResponse memory apiResponse = abi.decode(resultData, (APIResponse));
        return _verifySignature(apiResponse, provider.getAddress(input.apiIdentifier));
    }

    /// @notice Returns the field layout of the request input, parsed off-chain to encode and decode it.
    function getInputDataStructure() external override pure returns (string memory) {
        return "{string apiIdentifier;}";
    }

    /// @notice Returns the field layout of the result, parsed off-chain to encode and decode it.
    function getResultDataStructure() external override pure returns (string memory) {
        return "{bytes response; bytes signature;}";
    }

    function _verifySignature(APIResponse memory apiResponse, address signer) private pure returns (bool) {
        bytes32 prefixedHash = keccak256(abi.encodePacked("\x19Ethereum Signed Message:\n", Strings.toString(apiResponse.response.length), apiResponse.response));
        (bytes32 r, bytes32 s, uint8 v) = _splitSignature(apiResponse.signature);
        return (ecrecover(prefixedHash, v, r, s) == signer);
    }

    function _splitSignature(bytes memory signature) private pure returns (bytes32 r, bytes32 s, uint8 v) {
        require(signature.length == 65, "invalid signature length");
        assembly {
            r := mload(add(signature, 32))
            s := mload(add(signature, 64))
            v := byte(0, mload(add(signature, 96)))
        }
    }

}