// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

interface IRewardDistributor {
    function createDistribution(
        string memory name,
        string memory description,
        uint8 rewardType,
        address token,
        address[] memory recipients,
        uint256[] memory amounts,
        uint8 vestingType,
        uint256 vestingDuration,
        uint256 cliffDuration
    ) external returns (uint256);
}