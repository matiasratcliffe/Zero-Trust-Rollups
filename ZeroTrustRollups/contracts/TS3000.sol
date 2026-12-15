// SPDX-License-Identifier: GPL-3.0

pragma solidity >=0.7.0 <0.9.0;

import "./BaseClient.sol";


/// @notice Time-lock client: a key split into chained fragments, each mined off-chain in its own request.
contract TS3000 is BaseClient {

    struct KeyFragment {
        bytes32 globalHash;
        bytes32 localHash;
        uint passcode;
    }

    struct Input {
        uint fragmentIndex;
        bytes32 globalHash;
        bytes32 localHash;
        uint minTimestamp;
    }

    struct Result {
        uint fragmentIndex;
        uint timestampRestriction;
        uint passcode;
    }

    event keyFullyMined();

    string public encryptedDataRefference;
    KeyFragment[] public keyFragments;
    bytes32 public finalKey;

    uint public fragmentDifficulty;
    uint public rewardPerFragment;
    uint public postProcessingGas;
    uint public minTimeFramePerFragment;
    bool public postProcessingEnabled;
    
    constructor(address brokerAddress, string memory _encryptedDataRefference, bytes32 firstLocalHash, bytes32[] memory globalHashes, uint _minTimeFramePerFragment, uint _fragmentDifficulty) BaseClient(brokerAddress) payable {
        postProcessingGas = 400000;  // NOTE: empirical value, not calculated: post-processing works with 300000 gas and fails with 200000
        postProcessingEnabled = true;
        fragmentDifficulty = _fragmentDifficulty;
        rewardPerFragment = msg.value / globalHashes.length; // NOTE: the reward does not account for the post-processing gas that the executor pays
        encryptedDataRefference = _encryptedDataRefference;
        minTimeFramePerFragment = _minTimeFramePerFragment;
        for (uint i = 0; i < globalHashes.length; i++) {
            KeyFragment memory fragment; 
            fragment.globalHash = globalHashes[i];
            if (i == 0) {
                fragment.localHash = firstLocalHash;
            }
            keyFragments.push(fragment);
        }
        Input memory input = Input({
            fragmentIndex: 0,
            globalHash: globalHashes[0],
            localHash: firstLocalHash,
            minTimestamp: block.timestamp
        });
        _submitRequest(rewardPerFragment, abi.encode(input), postProcessingGas);
    }

    /// @notice Returns whether the passcode, hashed with the fragment's local hash, gives its global hash.
    /// @dev The result must also repeat the input's fragment index and minTimestamp, which must have passed.
    function checkResult(bytes calldata inputData, bytes calldata resultData) external override view returns (bool) {
        Input memory input = abi.decode(inputData, (Input));
        Result memory result = abi.decode(resultData, (Result));
        return (input.minTimestamp == result.timestampRestriction) && (block.timestamp >= result.timestampRestriction) && (input.fragmentIndex == result.fragmentIndex) && (keccak256(abi.encode(result.passcode, input.localHash)) == input.globalHash);
    }

    /// @notice Stores the fragment's passcode and derives the next fragment's local hash, or the final key.
    /// @dev Unless post-processing is disabled, also submits the request for the next fragment.
    function processResult(bytes calldata resultData) public override onlyClient { // NOTE: the post-processing gas limit is kept, instead of leaving it unlimited at the executor's discretion, because BaseClient applies it outside the control of malicious clients
        // NOTE: public and onlyClient instead of internal, because it needs the change of msg.sender and a gas limit
        Result memory result = abi.decode(resultData, (Result));
        keyFragments[result.fragmentIndex].passcode = result.passcode;
        if (result.fragmentIndex == keyFragments.length - 1) {
            finalKey = keccak256(abi.encode(keyFragments[result.fragmentIndex].localHash, result.passcode));
            emit keyFullyMined();
        } else {
            keyFragments[result.fragmentIndex + 1].localHash = keccak256(abi.encode(keyFragments[result.fragmentIndex].localHash, result.passcode));
            if (postProcessingEnabled) {
                Input memory input = Input({
                    fragmentIndex: result.fragmentIndex + 1,
                    globalHash: keyFragments[result.fragmentIndex + 1].globalHash,
                    localHash: keyFragments[result.fragmentIndex + 1].localHash,
                    minTimestamp: result.timestampRestriction + minTimeFramePerFragment
                });
                _submitRequest(rewardPerFragment, abi.encode(input), postProcessingGas);
            }
        }
    }

    /// @notice Toggles the automatic request for the next fragment and returns the new state; owner only.
    function togglePostProcessing() external onlyOwner returns (bool) {
        postProcessingEnabled = postProcessingEnabled ? false : true;
        return postProcessingEnabled;
    }

    /// @notice Returns the field layout of the request input, parsed off-chain to encode and decode it.
    function getInputDataStructure() external override pure returns (string memory) {
        return "{uint fragmentIndex; bytes32 globalHash; bytes32 localHash; uint minTimestamp;}";
    }
    
    /// @notice Returns the field layout of the result, parsed off-chain to encode and decode it.
    function getResultDataStructure() external override pure returns (string memory) {
        return "{uint fragmentIndex; uint timestampRestriction; uint passcode;}";
    }
}
