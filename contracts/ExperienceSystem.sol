// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "@openzeppelin/contracts-upgradeable/proxy/utils/Initializable.sol";
import "@openzeppelin/contracts-upgradeable/access/AccessControlUpgradeable.sol";
import "@openzeppelin/contracts-upgradeable/utils/PausableUpgradeable.sol";
import "@openzeppelin/contracts-upgradeable/proxy/utils/UUPSUpgradeable.sol";
import "./interfaces/IStakeManager.sol";
import "./interfaces/IReputationSystem.sol";

/// @custom:security-contact joywibowo10@gmail.com
contract ExperienceSystem is 
    Initializable,
    AccessControlUpgradeable,
    PausableUpgradeable,
    UUPSUpgradeable
{
    bytes32 public constant ADMIN_ROLE = keccak256("ADMIN_ROLE");
    bytes32 public constant OPERATOR_ROLE = keccak256("OPERATOR_ROLE");
    bytes32 public constant DAO_ROLE = keccak256("DAO_ROLE");
    bytes32 public constant UPGRADER_ROLE = keccak256("UPGRADER_ROLE");
    
    // Constants for EXP calculation
    uint256 public constant BASE_EXP = 100;
    uint256 public constant STAKE_MULTIPLIER = 1000; // 1 EXP per 1000 tokens staked
    uint256 public constant TIME_MULTIPLIER = 10; // 10 EXP per day staked
    uint256 public constant VALIDATOR_BONUS = 500; // Extra 500 EXP for validators
    uint256 public constant GOVERNANCE_MULTIPLIER = 50; // 50 EXP per governance XP
    uint256 public constant VOTING_MULTIPLIER = 20; // 20 EXP per vote cast
    uint256 public constant PROPOSAL_MULTIPLIER = 100; // 100 EXP per proposal created
    
    // Level thresholds (EXP required to reach each level)
    uint256[] public levelThresholds;
    uint256 public constant MAX_LEVEL = 15;
    
    // Structs
    struct UserExperience {
        uint256 totalEXP;
        uint256 level;
        uint256 lastUpdateTime;
        uint256 stakeStartTime;
        uint256 stakingEXP;
        uint256 governanceEXP;
        uint256 timeEXP;
        uint256 bonusEXP;
    }
    
    // State variables
    IStakeManager public stakeManager;
    IReputationSystem public reputationSystem;
    
    mapping(address => UserExperience) public userExperience;
    mapping(uint256 => uint256) public levelBonuses; // level => bonus EXP
    
    uint256 public totalUsers;
    
    // Events
    event EXPUpdated(
        address indexed user,
        uint256 oldEXP,
        uint256 newEXP,
        uint256 oldLevel,
        uint256 newLevel
    );
    event LevelUp(address indexed user, uint256 newLevel, uint256 totalEXP);
    event BonusEXPAwarded(address indexed user, uint256 amount, string reason);
    event LevelThresholdUpdated(uint256 level, uint256 oldThreshold, uint256 newThreshold);
    
    // Custom errors
    error InvalidLevel(uint256 level);
    error UserNotFound(address user);
    error InvalidMultiplier(uint256 multiplier);
    error ArrayLengthMismatch();
    
    /// @custom:oz-upgrades-unsafe-allow constructor
    constructor() {
        _disableInitializers();
    }
    
    function initialize(
        address admin,
        address _stakeManager
    ) public initializer {
        __AccessControl_init();
        __Pausable_init();
        __UUPSUpgradeable_init();
        
        _grantRole(DEFAULT_ADMIN_ROLE, admin);
        _grantRole(ADMIN_ROLE, admin);
        _grantRole(UPGRADER_ROLE, admin);
        
        stakeManager = IStakeManager(_stakeManager);
        
        _initializeLevelThresholds();
    }
    
    /**
     * @notice Initialize level thresholds (exponential growth)
     */
    function _initializeLevelThresholds() internal {
        levelThresholds = new uint256[](MAX_LEVEL + 1);
        levelThresholds[0] = 0;
        levelThresholds[1] = 100;
        
        // Exponential growth: each level requires 50% more EXP than previous
        for (uint256 i = 2; i <= MAX_LEVEL; i++) {
            levelThresholds[i] = (levelThresholds[i-1] * 150) / 100;
        }
    }
    
    /**
     * @notice Update user's EXP based on current stake and activities
     * @param user Address of the user
     */
    function updateEXP(address user) external whenNotPaused {
        require(
            hasRole(DAO_ROLE, msg.sender) || hasRole(OPERATOR_ROLE, msg.sender) || user == msg.sender,
            "Unauthorized"
        );
        
        UserExperience storage userExp = userExperience[user];
        uint256 oldEXP = userExp.totalEXP;
        uint256 oldLevel = userExp.level;
        
        // Initialize if first time
        if (userExp.stakeStartTime == 0) {
            userExp.stakeStartTime = block.timestamp;
            userExp.lastUpdateTime = block.timestamp;
            totalUsers++;
        }
        
        // Calculate new EXP components
        uint256 newStakingEXP = _calculateStakingEXP(user);
        uint256 newGovernanceEXP = _calculateGovernanceEXP(user);
        uint256 newTimeEXP = _calculateTimeEXP(user);
        uint256 newBonusEXP = _calculateBonusEXP(user);
        
        // Update EXP components
        userExp.stakingEXP = newStakingEXP;
        userExp.governanceEXP = newGovernanceEXP;
        userExp.timeEXP = newTimeEXP;
        userExp.bonusEXP = newBonusEXP;
        
        // Calculate total EXP
        uint256 newTotalEXP = BASE_EXP + newStakingEXP + newGovernanceEXP + newTimeEXP + newBonusEXP;
        userExp.totalEXP = newTotalEXP;
        userExp.lastUpdateTime = block.timestamp;
        
        // Calculate new level
        uint256 newLevel = _calculateLevel(newTotalEXP);
        
        // Update level if changed
        if (newLevel != oldLevel) {
            userExp.level = newLevel;
            emit LevelUp(user, newLevel, newTotalEXP);
        }
        
        emit EXPUpdated(user, oldEXP, newTotalEXP, oldLevel, newLevel);
    }
    
    /**
     * @notice Calculate staking EXP based on current stake
     */
    function _calculateStakingEXP(address user) internal view returns (uint256) {
        uint256 totalStake = stakeManager.getTotalStake(user);
        if (totalStake == 0) return 0;
        
        uint256 stakingEXP = totalStake / STAKE_MULTIPLIER;
        
        // Validator bonus
        if (stakeManager.isValidValidator(user)) {
            stakingEXP += VALIDATOR_BONUS;
        }
        
        return stakingEXP;
    }
    
    /**
     * @notice Calculate governance EXP from voting and proposal activities
     */
    function _calculateGovernanceEXP(address user) internal view returns (uint256) {
        if (address(reputationSystem) == address(0)) return 0;
        
        uint256 governanceXP = reputationSystem.getGovernanceXP(user);
        (uint256 votesCast, uint256 proposalsCreated) = reputationSystem.getVotingActivity(user);
        
        return (governanceXP * GOVERNANCE_MULTIPLIER) + 
               (votesCast * VOTING_MULTIPLIER) + 
               (proposalsCreated * PROPOSAL_MULTIPLIER);
    }
    
    /**
     * @notice Calculate time-based EXP (staking duration)
     */
    function _calculateTimeEXP(address user) internal view returns (uint256) {
        UserExperience storage userExp = userExperience[user];
        if (userExp.stakeStartTime == 0) return 0;
        
        uint256 stakingDays = (block.timestamp - userExp.stakeStartTime) / 1 days;
        return stakingDays * TIME_MULTIPLIER;
    }
    
    /**
     * @notice Calculate bonus EXP from level bonuses and special achievements
     */
    function _calculateBonusEXP(address user) internal view returns (uint256) {
        UserExperience storage userExp = userExperience[user];
        uint256 bonusEXP = userExp.bonusEXP; // Keep existing bonus EXP
        
        // Add level-based bonuses
        for (uint256 i = 1; i <= userExp.level && i <= MAX_LEVEL; i++) {
            bonusEXP += levelBonuses[i];
        }
        
        return bonusEXP;
    }
    
    /**
     * @notice Calculate level from total EXP
     */
    function _calculateLevel(uint256 totalEXP) internal view returns (uint256) {
        for (uint256 i = MAX_LEVEL; i >= 1; i--) {
            if (totalEXP >= levelThresholds[i]) {
                return i;
            }
        }
        return 1; // Minimum level is 1
    }
    
    /**
     * @notice Award bonus EXP to a user (admin only)
     * @param user Address of the user
     * @param amount Amount of bonus EXP to award
     * @param reason Reason for the bonus
     */
    function awardBonusEXP(
        address user,
        uint256 amount,
        string memory reason
    ) external onlyRole(ADMIN_ROLE) {
        userExperience[user].bonusEXP += amount;

        // Update total EXP and level
        this.updateEXP(user);

        emit BonusEXPAwarded(user, amount, reason);
    }
    
    /**
     * @notice Set level bonus EXP (admin only)
     * @param level Level to set bonus for
     * @param bonus Bonus EXP amount
     */
    function setLevelBonus(uint256 level, uint256 bonus) external onlyRole(ADMIN_ROLE) {
        if (level > MAX_LEVEL || level == 0) {
            revert InvalidLevel(level);
        }
        
        levelBonuses[level] = bonus;
    }
    
    /**
     * @notice Update level thresholds (admin only)
     * @param newThresholds Array of new thresholds
     */
    function updateLevelThresholds(uint256[] memory newThresholds) external onlyRole(ADMIN_ROLE) {
        if (newThresholds.length != MAX_LEVEL + 1) {
            revert ArrayLengthMismatch();
        }
        
        for (uint256 i = 0; i <= MAX_LEVEL; i++) {
            uint256 oldThreshold = levelThresholds[i];
            levelThresholds[i] = newThresholds[i];
            emit LevelThresholdUpdated(i, oldThreshold, newThresholds[i]);
        }
    }
    
    /**
     * @notice Get user's current EXP and level
     */
    function getUserEXP(address user) external view returns (
        uint256 totalEXP,
        uint256 level,
        uint256 stakingEXP,
        uint256 governanceEXP,
        uint256 timeEXP,
        uint256 bonusEXP,
        uint256 nextLevelEXP
    ) {
        UserExperience storage userExp = userExperience[user];
        totalEXP = userExp.totalEXP;
        level = userExp.level;
        stakingEXP = userExp.stakingEXP;
        governanceEXP = userExp.governanceEXP;
        timeEXP = userExp.timeEXP;
        bonusEXP = userExp.bonusEXP;
        
        // Calculate EXP needed for next level
        if (level < MAX_LEVEL) {
            nextLevelEXP = levelThresholds[level + 1] - totalEXP;
        } else {
            nextLevelEXP = 0; // Max level reached
        }
    }
    
    /**
     * @notice Calculate real-time EXP (without updating state)
     */
    function calculateEXP(address user) external view returns (uint256) {
        uint256 stakingEXP = _calculateStakingEXP(user);
        uint256 governanceEXP = _calculateGovernanceEXP(user);
        uint256 timeEXP = _calculateTimeEXPRealtime(user);
        uint256 bonusEXP = _calculateBonusEXP(user);
        
        return BASE_EXP + stakingEXP + governanceEXP + timeEXP + bonusEXP;
    }
    
    /**
     * @notice Calculate real-time time EXP
     */
    function _calculateTimeEXPRealtime(address user) internal view returns (uint256) {
        UserExperience storage userExp = userExperience[user];
        if (userExp.stakeStartTime == 0) return 0;
        
        uint256 stakingDays = (block.timestamp - userExp.stakeStartTime) / 1 days;
        return stakingDays * TIME_MULTIPLIER;
    }
    
    /**
     * @notice Get user level from EXP
     */
    function getUserLevel(address user) external view returns (uint256) {
        return userExperience[user].level;
    }
    
    /**
     * @notice Get EXP required for a specific level
     */
    function getEXPForLevel(uint256 level) external view returns (uint256) {
        if (level > MAX_LEVEL) {
            revert InvalidLevel(level);
        }
        return levelThresholds[level];
    }
    
    /**
     * @notice Get all level thresholds
     */
    function getAllLevelThresholds() external view returns (uint256[] memory) {
        return levelThresholds;
    }
    
    /**
     * @notice Get user's detailed EXP breakdown
     */
    function getEXPBreakdown(address user) external view returns (
        uint256 baseEXP,
        uint256 currentStakingEXP,
        uint256 currentGovernanceEXP,
        uint256 currentTimeEXP,
        uint256 currentBonusEXP,
        uint256 projectedTotalEXP
    ) {
        baseEXP = BASE_EXP;
        currentStakingEXP = _calculateStakingEXP(user);
        currentGovernanceEXP = _calculateGovernanceEXP(user);
        currentTimeEXP = _calculateTimeEXPRealtime(user);
        currentBonusEXP = _calculateBonusEXP(user);
        projectedTotalEXP = baseEXP + currentStakingEXP + currentGovernanceEXP + currentTimeEXP + currentBonusEXP;
    }
    
    /**
     * @notice Get leaderboard (top users by EXP)
     */
    function getTopUsers(uint256 limit) external view returns (
        address[] memory users,
        uint256[] memory experiences,
        uint256[] memory levels
    ) {
        // Note: This is a simple implementation. In production, you might want to use a more efficient
        // data structure like a sorted list or implement off-chain indexing
        // For now, this returns empty arrays as implementing full leaderboard requires additional storage
        users = new address[](0);
        experiences = new uint256[](0);
        levels = new uint256[](0);
    }
    
    /**
     * @notice Set reputation system contract
     */
    function setReputationSystem(address _reputationSystem) external onlyRole(ADMIN_ROLE) {
        reputationSystem = IReputationSystem(_reputationSystem);
    }
    
    /**
     * @notice Set stake manager contract
     */
    function setStakeManager(address _stakeManager) external onlyRole(ADMIN_ROLE) {
        stakeManager = IStakeManager(_stakeManager);
    }
    
    /**
     * @notice Get contract statistics
     */
    function getContractStats() external view returns (
        uint256 _totalUsers,
        uint256 _maxLevel,
        uint256 _baseEXP
    ) {
        return (totalUsers, MAX_LEVEL, BASE_EXP);
    }
    
    /**
     * @notice Authorize upgrade
     */
    function _authorizeUpgrade(address newImplementation)
        internal
        override
        onlyRole(UPGRADER_ROLE)
    {}
    
    /**
     * @notice Get version
     */
    function version() external pure returns (string memory) {
        return "1.0.0";
    }
}