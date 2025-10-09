// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

/**
 * @title RewardTypes
 * @notice Shared enums and structs for reward distribution system
 */
library RewardTypes {
    // Reward types
    enum RewardType {
        VoteMining,       // 0 - Vote mining rewards
        SeasonRewards,    // 1 - Season-end rewards
        Airdrop,          // 2 - Airdrop distributions
        Staking,          // 3 - Staking rewards
        Referral,         // 4 - Referral rewards
        Community,        // 5 - Community contributions
        Development,      // 6 - Development bounties
        Bug,              // 7 - Bug bounty rewards
        Liquidity,        // 8 - Liquidity provision rewards
        Special           // 9 - Special event rewards
    }

    // Vesting types
    enum VestingType {
        None,             // 0 - No vesting, immediate
        Linear,           // 1 - Linear vesting over time
        Cliff,            // 2 - Cliff then linear
        Milestone,        // 3 - Milestone-based vesting
        Performance       // 4 - Performance-based vesting
    }

    // Distribution status
    enum DistributionStatus {
        Pending,          // 0 - Created but not started
        Active,           // 1 - Currently distributing
        Paused,           // 2 - Temporarily paused
        Completed,        // 3 - Fully completed
        Cancelled,        // 4 - Cancelled
        Failed            // 5 - Failed during execution
    }

    struct CreateDistributionParams {
        string name;
        string description;
        RewardType rewardType;
        address token;
        address[] recipients;
        uint256[] amounts;
        VestingType vestingType;
        uint256 vestingDuration;
        uint256 cliffDuration;
    }

    struct RewardPool {
        RewardType rewardType;
        address token;
        uint256 totalPool;
        uint256 allocatedAmount;
        uint256 distributedAmount;
        uint256 remainingAmount;
        bool isActive;
        uint256 dailyLimit;
        uint256 lastDayDistributed;
        uint256 lastDayReset;
        address manager;
    }

    struct DistributionInfo {
        uint256 distributionId;
        string name;
        string description;
        RewardType rewardType;
        address token;
        uint256 totalAmount;
        uint256 distributedAmount;
        uint256 remainingAmount;
        VestingType vestingType;
        uint256 startTime;
        uint256 endTime;
        uint256 cliffDuration;
        uint256 vestingDuration;
        DistributionStatus status;
        address creator;
        uint256 createdAt;
    }

    struct VestingInfo {
        uint256 totalAmount;
        uint256 claimedAmount;
        uint256 vestedAmount;
        uint256 claimableAmount;
        uint256 startTime;
        uint256 cliffTime;
        uint256 endTime;
        VestingType vestingType;
        bool isActive;
    }
}
