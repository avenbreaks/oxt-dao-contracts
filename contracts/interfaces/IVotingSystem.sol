// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

interface IVotingSystem {
    function vote(uint256 proposalId, bool support, string memory reason) external;
    function getVotingPower(address voter) external view returns (uint256);
    function userHasVoted(uint256 proposalId, address voter) external view returns (bool);
}
