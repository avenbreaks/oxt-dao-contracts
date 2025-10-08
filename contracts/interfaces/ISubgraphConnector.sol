// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

interface ISubgraphConnector {
    function getValidatorInfo(address validator) external view returns (
        bool isActive,
        uint256 stakedAmount,
        uint256 delegatedAmount,
        uint256 commission
    );
    function getDelegatorInfo(address delegator) external view returns (
        uint256 totalDelegated,
        address[] memory validators
    );
}
