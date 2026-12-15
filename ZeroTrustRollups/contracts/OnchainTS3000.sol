// SPDX-License-Identifier: GPL-3.0

pragma solidity >=0.7.0 <0.9.0;


/// @notice All-on-chain counterpart of TS3000: each call brute-forces the passcode of one target hash.
contract OnchainTS3000 {

    uint8 currentIndex;
    uint8 fragmentDifficulty;
    bytes32[] targetHashes;
    uint32[] public passcodes;

    constructor(bytes32[] memory _targetHashes, uint8 _fragmentDifficulty) {
        currentIndex = 0;
        fragmentDifficulty = _fragmentDifficulty;
        for (uint8 i = 0; i < _targetHashes.length; i++) {
            targetHashes.push(_targetHashes[i]);
        }
    }

    /// @notice Brute-forces the passcode of the current target hash, stores it and advances to the next.
    /// @dev Tries every passcode below 10**fragmentDifficulty and reverts if none matches.
    function resolveOnChain() public {
        bytes32 targetHash = targetHashes[currentIndex];
        for (uint32 passcode = 0; passcode < 10**fragmentDifficulty; passcode++) {
            if (keccak256(abi.encode(passcode)) == targetHash) {
                passcodes.push(passcode);
                currentIndex++;
                return;
            }
        }
        revert("No number of the set difficulty match the target hash for this round!");
    }

}
