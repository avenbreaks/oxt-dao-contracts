// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

interface IReputationSystem {
    function addGovernanceXP(address user, uint256 amount) external;
    function recordVote(address user, uint256 proposalId, bool support) external;
    function getGovernanceXP(address user) external view returns (uint256);
    function getVotingActivity(address user) external view returns (uint256, uint256);
}
