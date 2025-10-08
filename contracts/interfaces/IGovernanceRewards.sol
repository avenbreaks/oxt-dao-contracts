// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

interface IGovernanceRewards {
    function distributeVoteMiningRewards(
        uint256 proposalId,
        address[] memory voters,
        uint256[] memory rewards
    ) external;
}
