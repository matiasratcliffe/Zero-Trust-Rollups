// SPDX-License-Identifier: GPL-3.0

pragma solidity >=0.7.0 <0.9.0;

import "./Ownable.sol";


/// @notice Registry that maps each API identifier to the address that signs that API's responses.
contract APIProvider is Ownable {

    mapping(string => address) public RegisteredAPIs;

    constructor () Ownable() {}

    /// @notice Sets or replaces the signer address of an API identifier; owner only.
    function setAPIAddress(string calldata apiIdentifier, address apiAddress) public onlyOwner {
        RegisteredAPIs[apiIdentifier] = apiAddress;
    }

    /// @notice Returns the signer address of an API identifier; reverts if it is not registered.
    function getAddress(string calldata apiIdentifier) public view returns (address) {
        require(RegisteredAPIs[apiIdentifier] != address(0x0), "This identifier has not been registered");
        return RegisteredAPIs[apiIdentifier];
    }

}