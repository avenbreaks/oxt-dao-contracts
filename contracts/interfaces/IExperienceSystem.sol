// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

interface IExperienceSystem {
    function calculateEXP(address user) external view returns (uint256);
    function getUserLevel(address user) external view returns (uint256);
    function updateEXP(address user) external;
}
