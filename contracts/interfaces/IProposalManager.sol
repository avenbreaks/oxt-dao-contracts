// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

interface IProposalManager {
    function createProposal(
        string memory title,
        string memory description,
        uint256 proposalType,
        bytes memory data
    ) external returns (uint256);
    function executeProposal(uint256 proposalId) external;
    function getProposalStatus(uint256 proposalId) external view returns (uint256);
    function updateVotingResults(
        uint256 proposalId,
        uint256 forVotes,
        uint256 againstVotes,
        uint256 abstainVotes,
        uint256 totalPower
    ) external;
}
