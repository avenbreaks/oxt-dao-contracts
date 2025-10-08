// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

interface IPassportNFT {
    function mintPassport(address to, uint256 tier) external;
    function getPassportTier(address user) external view returns (uint256);
    function upgradePassport(address user, uint256 newTier) external;
    function hasActivePassport(address user) external view returns (bool);
}
