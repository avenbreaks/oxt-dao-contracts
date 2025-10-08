// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

interface IStakeManager {
    function getValidatorStake(address validator) external view returns (uint256);
    function getDelegatorStake(address delegator) external view returns (uint256);
    function isValidValidator(address validator) external view returns (bool);
    function getTotalStake(address user) external view returns (uint256);
}
