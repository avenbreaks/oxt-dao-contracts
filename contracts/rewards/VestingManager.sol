// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "@openzeppelin/contracts-upgradeable/proxy/utils/Initializable.sol";
import "@openzeppelin/contracts-upgradeable/access/AccessControlUpgradeable.sol";
import "@openzeppelin/contracts-upgradeable/utils/PausableUpgradeable.sol";
import "@openzeppelin/contracts-upgradeable/proxy/utils/UUPSUpgradeable.sol";
import "./RewardTypes.sol";

/**
 * @title VestingManager
 * @notice Manages vesting schedules for reward distributions
 */
contract VestingManager is
    Initializable,
    AccessControlUpgradeable,
    PausableUpgradeable,
    UUPSUpgradeable
{
    using RewardTypes for *;

    bytes32 public constant ADMIN_ROLE = keccak256("ADMIN_ROLE");
    bytes32 public constant DISTRIBUTOR_ROLE = keccak256("DISTRIBUTOR_ROLE");
    bytes32 public constant UPGRADER_ROLE = keccak256("UPGRADER_ROLE");

    struct VestingSchedule {
        uint256 totalAmount;
        uint256 claimedAmount;
        uint256 startTime;
        uint256 cliffTime;
        uint256 endTime;
        RewardTypes.VestingType vestingType;
        bool isActive;
        uint256[] milestones;
        uint256[] milestoneAmounts;
        mapping(uint256 => bool) milestonesClaimed;
    }

    // distributionId => user => VestingSchedule
    mapping(uint256 => mapping(address => VestingSchedule)) public vestingSchedules;

    // Events
    event VestingScheduleCreated(
        uint256 indexed distributionId,
        address indexed user,
        uint256 amount,
        RewardTypes.VestingType vestingType
    );
    event VestingClaimed(
        uint256 indexed distributionId,
        address indexed user,
        uint256 amount
    );
    event MilestoneClaimed(
        uint256 indexed distributionId,
        address indexed user,
        uint256 milestoneIndex,
        uint256 amount
    );

    /// @custom:oz-upgrades-unsafe-allow constructor
    constructor() {
        _disableInitializers();
    }

    function initialize(address admin) public initializer {
        __AccessControl_init();
        __Pausable_init();
        __UUPSUpgradeable_init();

        _grantRole(DEFAULT_ADMIN_ROLE, admin);
        _grantRole(ADMIN_ROLE, admin);
        _grantRole(UPGRADER_ROLE, admin);
    }

    /**
     * @notice Create vesting schedule for a user
     */
    function createVestingSchedule(
        uint256 distributionId,
        address user,
        uint256 amount,
        RewardTypes.VestingType vestingType,
        uint256 startTime,
        uint256 vestingDuration,
        uint256 cliffDuration
    ) external onlyRole(DISTRIBUTOR_ROLE) {
        VestingSchedule storage schedule = vestingSchedules[distributionId][user];

        schedule.totalAmount = amount;
        schedule.claimedAmount = 0;
        schedule.startTime = startTime;
        schedule.cliffTime = startTime + cliffDuration;
        schedule.endTime = startTime + cliffDuration + vestingDuration;
        schedule.vestingType = vestingType;
        schedule.isActive = true;

        emit VestingScheduleCreated(distributionId, user, amount, vestingType);
    }

    /**
     * @notice Create milestone-based vesting
     */
    function createMilestoneVesting(
        uint256 distributionId,
        address user,
        uint256 totalAmount,
        uint256[] calldata milestones,
        uint256[] calldata amounts
    ) external onlyRole(DISTRIBUTOR_ROLE) {
        require(milestones.length == amounts.length, "Array length mismatch");

        VestingSchedule storage schedule = vestingSchedules[distributionId][user];

        schedule.totalAmount = totalAmount;
        schedule.claimedAmount = 0;
        schedule.startTime = block.timestamp;
        schedule.vestingType = RewardTypes.VestingType.Milestone;
        schedule.isActive = true;
        schedule.milestones = milestones;
        schedule.milestoneAmounts = amounts;

        emit VestingScheduleCreated(
            distributionId,
            user,
            totalAmount,
            RewardTypes.VestingType.Milestone
        );
    }

    /**
     * @notice Calculate claimable amount for linear/cliff vesting
     */
    function calculateClaimable(uint256 distributionId, address user)
        public
        view
        returns (uint256)
    {
        VestingSchedule storage schedule = vestingSchedules[distributionId][user];

        if (!schedule.isActive) return 0;
        if (block.timestamp < schedule.cliffTime) return 0;

        uint256 vestedAmount;

        if (schedule.vestingType == RewardTypes.VestingType.None) {
            vestedAmount = schedule.totalAmount;
        } else if (schedule.vestingType == RewardTypes.VestingType.Linear ||
                   schedule.vestingType == RewardTypes.VestingType.Cliff) {
            if (block.timestamp >= schedule.endTime) {
                vestedAmount = schedule.totalAmount;
            } else {
                uint256 timeFromCliff = block.timestamp - schedule.cliffTime;
                uint256 vestingPeriod = schedule.endTime - schedule.cliffTime;
                vestedAmount = (schedule.totalAmount * timeFromCliff) / vestingPeriod;
            }
        }

        return vestedAmount > schedule.claimedAmount
            ? vestedAmount - schedule.claimedAmount
            : 0;
    }

    /**
     * @notice Get claimable milestone
     */
    function getClaimableMilestone(uint256 distributionId, address user)
        public
        view
        returns (uint256 milestoneIndex, uint256 amount)
    {
        VestingSchedule storage schedule = vestingSchedules[distributionId][user];

        if (!schedule.isActive) return (0, 0);
        if (schedule.vestingType != RewardTypes.VestingType.Milestone) return (0, 0);

        for (uint256 i = 0; i < schedule.milestones.length;) {
            if (
                block.timestamp >= schedule.milestones[i] &&
                !schedule.milestonesClaimed[i]
            ) {
                return (i, schedule.milestoneAmounts[i]);
            }
            unchecked {
                ++i;
            }
        }

        return (0, 0);
    }

    /**
     * @notice Mark amount as claimed
     */
    function markClaimed(
        uint256 distributionId,
        address user,
        uint256 amount
    ) external onlyRole(DISTRIBUTOR_ROLE) {
        VestingSchedule storage schedule = vestingSchedules[distributionId][user];
        schedule.claimedAmount += amount;

        if (schedule.claimedAmount >= schedule.totalAmount) {
            schedule.isActive = false;
        }

        emit VestingClaimed(distributionId, user, amount);
    }

    /**
     * @notice Mark milestone as claimed
     */
    function markMilestoneClaimed(
        uint256 distributionId,
        address user,
        uint256 milestoneIndex
    ) external onlyRole(DISTRIBUTOR_ROLE) {
        VestingSchedule storage schedule = vestingSchedules[distributionId][user];
        require(!schedule.milestonesClaimed[milestoneIndex], "Already claimed");

        schedule.milestonesClaimed[milestoneIndex] = true;
        schedule.claimedAmount += schedule.milestoneAmounts[milestoneIndex];

        emit MilestoneClaimed(
            distributionId,
            user,
            milestoneIndex,
            schedule.milestoneAmounts[milestoneIndex]
        );
    }

    /**
     * @notice Get vesting info
     */
    function getVestingInfo(uint256 distributionId, address user)
        external
        view
        returns (RewardTypes.VestingInfo memory)
    {
        VestingSchedule storage schedule = vestingSchedules[distributionId][user];
        uint256 claimable = calculateClaimable(distributionId, user);

        return
            RewardTypes.VestingInfo({
                totalAmount: schedule.totalAmount,
                claimedAmount: schedule.claimedAmount,
                vestedAmount: schedule.claimedAmount + claimable,
                claimableAmount: claimable,
                startTime: schedule.startTime,
                cliffTime: schedule.cliffTime,
                endTime: schedule.endTime,
                vestingType: schedule.vestingType,
                isActive: schedule.isActive
            });
    }

    function emergencyPause() external onlyRole(ADMIN_ROLE) {
        _pause();
    }

    function emergencyUnpause() external onlyRole(ADMIN_ROLE) {
        _unpause();
    }

    function _authorizeUpgrade(address newImplementation)
        internal
        override
        onlyRole(UPGRADER_ROLE)
    {}

    function version() external pure returns (string memory) {
        return "1.0.0";
    }
}
