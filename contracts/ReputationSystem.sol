// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "@openzeppelin/contracts-upgradeable/proxy/utils/Initializable.sol";
import "@openzeppelin/contracts-upgradeable/access/AccessControlUpgradeable.sol";
import "@openzeppelin/contracts-upgradeable/utils/PausableUpgradeable.sol";
import "@openzeppelin/contracts-upgradeable/proxy/utils/UUPSUpgradeable.sol";

interface IStakeManager {
    function getTotalStake(address user) external view returns (uint256);
    function isValidValidator(address validator) external view returns (bool);
}

interface IPassportNFT {
    function getPassportTier(address user) external view returns (uint256);
    function upgradePassport(address user, uint256 newTier) external;
}

interface IExperienceSystem {
    function getUserLevel(address user) external view returns (uint256);
    function calculateEXP(address user) external view returns (uint256);
}

contract ReputationSystem is 
    Initializable,
    AccessControlUpgradeable,
    PausableUpgradeable,
    UUPSUpgradeable
{
    bytes32 public constant ADMIN_ROLE = keccak256("ADMIN_ROLE");
    bytes32 public constant OPERATOR_ROLE = keccak256("OPERATOR_ROLE");
    bytes32 public constant DAO_ROLE = keccak256("DAO_ROLE");
    bytes32 public constant UPGRADER_ROLE = keccak256("UPGRADER_ROLE");
    
    // Reputation categories
    enum ReputationCategory {
        Governance,      // 0 - Voting and proposal activities
        Validation,      // 1 - Validator performance
        Community,       // 2 - Community contributions
        Leadership,      // 3 - Leadership activities
        Innovation       // 4 - Innovation and development
    }
    
    // Activity types
    enum ActivityType {
        Vote,           // 0 - Cast a vote
        ProposalCreate, // 1 - Create proposal
        ProposalPass,   // 2 - Proposal passed
        ValidatorUptime,// 3 - Validator uptime achievement
        CommunityHelp,  // 4 - Help community members
        Tutorial,       // 5 - Create educational content
        BugReport,      // 6 - Report bugs
        CodeContrib,    // 7 - Code contributions
        EventParticip,  // 8 - Event participation
        Mentorship      // 9 - Mentor other users
    }
    
    // Structs
    struct UserReputation {
        uint256 totalScore;
        uint256 governanceXP;
        uint256 validationXP;
        uint256 communityXP;
        uint256 leadershipXP;
        uint256 innovationXP;
        uint256 tier;                    // Overall reputation tier (1-10)
        uint256 lastUpdateTime;
        uint256 decayStartTime;
        bool isActive;
        mapping(ReputationCategory => uint256) categoryScores;
        mapping(ActivityType => uint256) activityCounts;
        mapping(uint256 => bool) proposalVotes;     // proposalId => voted
        mapping(uint256 => bool) proposalCreated;   // proposalId => created
    }
    
    struct ActivityConfig {
        ActivityType activityType;
        ReputationCategory category;
        uint256 basePoints;
        uint256 maxDailyPoints;
        uint256 decayRate;           // Points lost per day of inactivity
        bool isEnabled;
        uint256 cooldownPeriod;      // Minimum time between same activities
        uint256 stakingMultiplier;   // Extra points based on stake
    }
    
    struct ReputationTier {
        uint256 tier;
        string name;
        uint256 minScore;
        uint256 maxScore;
        uint256 passportTierEquivalent;
        uint256[] benefits;          // Array of benefit IDs
        string description;
    }
    
    struct VotingActivity {
        uint256 totalVotes;
        uint256 proposalsCreated;
        uint256 successfulProposals;
        uint256 participationRate;   // Percentage of proposals voted on
        uint256 consistencyScore;    // How consistent voting patterns are
    }
    
    struct DecayConfig {
        uint256 decayStartDelay;     // Days before decay starts
        uint256 dailyDecayRate;      // Percentage lost per day
        uint256 minRetentionRate;    // Minimum percentage to retain
        bool decayEnabled;
    }
    
    // State variables
    IStakeManager public stakeManager;
    IPassportNFT public passportNFT;
    IExperienceSystem public experienceSystem;
    
    mapping(address => UserReputation) private userReputations;
    mapping(ActivityType => ActivityConfig) public activityConfigs;
    mapping(uint256 => ReputationTier) public reputationTiers;
    mapping(address => mapping(ActivityType => uint256)) public lastActivityTime;
    mapping(address => mapping(uint256 => uint256)) public dailyActivityPoints; // user => day => points
    
    DecayConfig public decayConfig;
    uint256 public totalUsers;
    uint256 public totalActiveUsers;
    uint256 public maxTier;
    
    // Leaderboards
    mapping(ReputationCategory => address[]) public categoryLeaderboards;
    mapping(address => uint256) public globalRanking;
    
    // Events
    event ReputationUpdated(
        address indexed user,
        ReputationCategory category,
        uint256 pointsAdded,
        uint256 newTotal,
        uint256 newTier
    );
    event ActivityRecorded(
        address indexed user,
        ActivityType activityType,
        uint256 points,
        uint256 timestamp
    );
    event TierUpgrade(address indexed user, uint256 oldTier, uint256 newTier);
    event DecayApplied(address indexed user, uint256 pointsLost, uint256 newTotal);
    event LeaderboardUpdated(ReputationCategory category, uint256 timestamp);
    event GovernanceXPAwarded(address indexed user, uint256 amount, string reason);
    
    // Custom errors
    error ActivityDisabled(ActivityType activityType);
    error CooldownActive(address user, ActivityType activityType, uint256 remainingTime);
    error DailyLimitExceeded(address user, ActivityType activityType);
    error InvalidTier(uint256 tier);
    error UserNotFound(address user);
    error InvalidActivityType(uint256 activityType);
    error InvalidCategory(uint256 category);
    
    /// @custom:oz-upgrades-unsafe-allow constructor
    constructor() {
        _disableInitializers();
    }
    
    function initialize(
        address admin,
        address _stakeManager,
        address _passportNFT,
        address _experienceSystem
    ) public initializer {
        __AccessControl_init();
        __Pausable_init();
        __UUPSUpgradeable_init();
        
        _grantRole(DEFAULT_ADMIN_ROLE, admin);
        _grantRole(ADMIN_ROLE, admin);
        _grantRole(UPGRADER_ROLE, admin);
        
        stakeManager = IStakeManager(_stakeManager);
        passportNFT = IPassportNFT(_passportNFT);
        experienceSystem = IExperienceSystem(_experienceSystem);
        
        maxTier = 10;
        
        _initializeActivityConfigs();
        _initializeReputationTiers();
        _initializeDecayConfig();
    }
    
    /**
     * @notice Initialize activity configurations
     */
    function _initializeActivityConfigs() internal {
        // Vote activity
        activityConfigs[ActivityType.Vote] = ActivityConfig({
            activityType: ActivityType.Vote,
            category: ReputationCategory.Governance,
            basePoints: 10,
            maxDailyPoints: 100,
            decayRate: 1, // 1 point lost per day
            isEnabled: true,
            cooldownPeriod: 0, // No cooldown for voting
            stakingMultiplier: 2 // 2x points based on stake tier
        });
        
        // Proposal creation
        activityConfigs[ActivityType.ProposalCreate] = ActivityConfig({
            activityType: ActivityType.ProposalCreate,
            category: ReputationCategory.Leadership,
            basePoints: 50,
            maxDailyPoints: 200,
            decayRate: 2,
            isEnabled: true,
            cooldownPeriod: 1 days,
            stakingMultiplier: 3
        });
        
        // Successful proposal
        activityConfigs[ActivityType.ProposalPass] = ActivityConfig({
            activityType: ActivityType.ProposalPass,
            category: ReputationCategory.Leadership,
            basePoints: 100,
            maxDailyPoints: 500,
            decayRate: 2,
            isEnabled: true,
            cooldownPeriod: 0,
            stakingMultiplier: 4
        });
        
        // Validator uptime
        activityConfigs[ActivityType.ValidatorUptime] = ActivityConfig({
            activityType: ActivityType.ValidatorUptime,
            category: ReputationCategory.Validation,
            basePoints: 25,
            maxDailyPoints: 100,
            decayRate: 3,
            isEnabled: true,
            cooldownPeriod: 1 days,
            stakingMultiplier: 2
        });
        
        // Community help
        activityConfigs[ActivityType.CommunityHelp] = ActivityConfig({
            activityType: ActivityType.CommunityHelp,
            category: ReputationCategory.Community,
            basePoints: 20,
            maxDailyPoints: 200,
            decayRate: 1,
            isEnabled: true,
            cooldownPeriod: 1 hours,
            stakingMultiplier: 1
        });
        
        // Innovation activities
        activityConfigs[ActivityType.CodeContrib] = ActivityConfig({
            activityType: ActivityType.CodeContrib,
            category: ReputationCategory.Innovation,
            basePoints: 75,
            maxDailyPoints: 300,
            decayRate: 2,
            isEnabled: true,
            cooldownPeriod: 1 days,
            stakingMultiplier: 2
        });
    }
    
    /**
     * @notice Initialize reputation tiers
     */
    function _initializeReputationTiers() internal {
        reputationTiers[1] = ReputationTier({
            tier: 1,
            name: "Newcomer",
            minScore: 0,
            maxScore: 99,
            passportTierEquivalent: 1,
            benefits: new uint256[](1),
            description: "New member learning the ropes"
        });
        reputationTiers[1].benefits[0] = 1; // Basic voting
        
        reputationTiers[2] = ReputationTier({
            tier: 2,
            name: "Contributor",
            minScore: 100,
            maxScore: 299,
            passportTierEquivalent: 1,
            benefits: new uint256[](2),
            description: "Active community contributor"
        });
        reputationTiers[2].benefits[0] = 1; // Basic voting
        reputationTiers[2].benefits[1] = 2; // Community features
        
        reputationTiers[3] = ReputationTier({
            tier: 3,
            name: "Advocate",
            minScore: 300,
            maxScore: 599,
            passportTierEquivalent: 1,
            benefits: new uint256[](3),
            description: "Trusted community advocate"
        });
        
        reputationTiers[4] = ReputationTier({
            tier: 4,
            name: "Guardian",
            minScore: 600,
            maxScore: 999,
            passportTierEquivalent: 2,
            benefits: new uint256[](3),
            description: "Governance guardian with enhanced rights"
        });
        
        reputationTiers[5] = ReputationTier({
            tier: 5,
            name: "Sentinel",
            minScore: 1000,
            maxScore: 1999,
            passportTierEquivalent: 2,
            benefits: new uint256[](4),
            description: "Experienced sentinel protecting the ecosystem"
        });
        
        reputationTiers[6] = ReputationTier({
            tier: 6,
            name: "Elder",
            minScore: 2000,
            maxScore: 3999,
            passportTierEquivalent: 2,
            benefits: new uint256[](4),
            description: "Wise elder with deep ecosystem knowledge"
        });
        
        reputationTiers[7] = ReputationTier({
            tier: 7,
            name: "Champion",
            minScore: 4000,
            maxScore: 7999,
            passportTierEquivalent: 3,
            benefits: new uint256[](5),
            description: "Champion of the ecosystem"
        });
        
        reputationTiers[8] = ReputationTier({
            tier: 8,
            name: "Legend",
            minScore: 8000,
            maxScore: 15999,
            passportTierEquivalent: 3,
            benefits: new uint256[](5),
            description: "Legendary contributor"
        });
        
        reputationTiers[9] = ReputationTier({
            tier: 9,
            name: "Immortal",
            minScore: 16000,
            maxScore: 31999,
            passportTierEquivalent: 3,
            benefits: new uint256[](6),
            description: "Immortal status in the ecosystem"
        });
        
        reputationTiers[10] = ReputationTier({
            tier: 10,
            name: "Celestial",
            minScore: 32000,
            maxScore: type(uint256).max,
            passportTierEquivalent: 3,
            benefits: new uint256[](6),
            description: "Celestial being - ultimate reputation"
        });
    }
    
    /**
     * @notice Initialize decay configuration
     */
    function _initializeDecayConfig() internal {
        decayConfig = DecayConfig({
            decayStartDelay: 30 days,    // 30 days before decay starts
            dailyDecayRate: 100,         // 1% per day (100 basis points)
            minRetentionRate: 5000,      // Retain minimum 50%
            decayEnabled: true
        });
    }
    
    /**
     * @notice Record activity and update reputation
     * @param user Address of the user
     * @param activityType Type of activity performed
     * @param additionalData Any additional data for calculations
     */
    function recordActivity(
        address user,
        ActivityType activityType,
        bytes memory additionalData
    ) public onlyRole(DAO_ROLE) whenNotPaused {
        ActivityConfig storage config = activityConfigs[activityType];

        if (!config.isEnabled) {
            revert ActivityDisabled(activityType);
        }

        // Check cooldown
        if (lastActivityTime[user][activityType] + config.cooldownPeriod > block.timestamp) {
            revert CooldownActive(
                user,
                activityType,
                lastActivityTime[user][activityType] + config.cooldownPeriod - block.timestamp
            );
        }

        // Check daily limits
        uint256 today = block.timestamp / 1 days;
        if (dailyActivityPoints[user][today] + config.basePoints > config.maxDailyPoints) {
            revert DailyLimitExceeded(user, activityType);
        }

        // Calculate points
        uint256 points = _calculateActivityPoints(user, activityType, additionalData);

        // Update user reputation
        _updateUserReputation(user, config.category, points);

        // Update tracking
        lastActivityTime[user][activityType] = block.timestamp;
        dailyActivityPoints[user][today] += points;

        UserReputation storage userRep = userReputations[user];
        userRep.activityCounts[activityType]++;
        userRep.lastUpdateTime = block.timestamp;

        emit ActivityRecorded(user, activityType, points, block.timestamp);
    }
    
    /**
     * @notice Calculate activity points based on various factors
     */
    function _calculateActivityPoints(
        address user,
        ActivityType activityType,
        bytes memory additionalData
    ) internal view returns (uint256) {
        ActivityConfig storage config = activityConfigs[activityType];
        uint256 basePoints = config.basePoints;
        
        // Apply staking multiplier
        uint256 userStake = stakeManager.getTotalStake(user);
        uint256 passportTier = passportNFT.getPassportTier(user);
        
        // Stake tier bonus (1-3 based on passport tier)
        uint256 stakeBonus = (passportTier * config.stakingMultiplier * basePoints) / 100;
        
        // Validator bonus
        uint256 validatorBonus = 0;
        if (stakeManager.isValidValidator(user)) {
            validatorBonus = basePoints / 4; // 25% bonus for validators
        }
        
        // Consistency bonus (for regular participants)
        uint256 consistencyBonus = _calculateConsistencyBonus(user, activityType, basePoints);
        
        // Activity-specific bonuses
        uint256 specificBonus = 0;
        if (activityType == ActivityType.ProposalPass) {
            // Decode proposal success data if provided
            if (additionalData.length > 0) {
                uint256 supportPercentage = abi.decode(additionalData, (uint256));
                // Bonus for high-support proposals
                if (supportPercentage > 80) {
                    specificBonus = basePoints / 2; // 50% bonus
                }
            }
        }
        
        return basePoints + stakeBonus + validatorBonus + consistencyBonus + specificBonus;
    }
    
    /**
     * @notice Calculate consistency bonus for regular participants
     */
    function _calculateConsistencyBonus(
        address user,
        ActivityType activityType,
        uint256 basePoints
    ) internal view returns (uint256) {
        UserReputation storage userRep = userReputations[user];
        uint256 activityCount = userRep.activityCounts[activityType];
        
        // Bonus increases with consistent participation
        if (activityCount >= 100) return basePoints / 4;      // 25% bonus for 100+ activities
        if (activityCount >= 50) return basePoints / 5;       // 20% bonus for 50+ activities
        if (activityCount >= 20) return basePoints / 10;      // 10% bonus for 20+ activities
        if (activityCount >= 10) return basePoints / 20;      // 5% bonus for 10+ activities
        
        return 0;
    }
    
    /**
     * @notice Update user reputation and handle tier changes
     */
    function _updateUserReputation(
        address user,
        ReputationCategory category,
        uint256 points
    ) internal {
        UserReputation storage userRep = userReputations[user];
        
        // Initialize user if first time
        if (!userRep.isActive) {
            userRep.isActive = true;
            userRep.tier = 1;
            userRep.decayStartTime = block.timestamp + decayConfig.decayStartDelay;
            totalUsers++;
            totalActiveUsers++;
        }
        
        // Apply decay if applicable
        _applyDecay(user);
        
        // Update category-specific scores
        userRep.categoryScores[category] += points;
        userRep.totalScore += points;
        userRep.lastUpdateTime = block.timestamp;
        userRep.decayStartTime = block.timestamp + decayConfig.decayStartDelay; // Reset decay timer
        
        // Update category-specific XP
        if (category == ReputationCategory.Governance) {
            userRep.governanceXP += points;
        } else if (category == ReputationCategory.Validation) {
            userRep.validationXP += points;
        } else if (category == ReputationCategory.Community) {
            userRep.communityXP += points;
        } else if (category == ReputationCategory.Leadership) {
            userRep.leadershipXP += points;
        } else if (category == ReputationCategory.Innovation) {
            userRep.innovationXP += points;
        }
        
        // Check for tier upgrade
        uint256 newTier = _calculateTier(userRep.totalScore);
        if (newTier > userRep.tier) {
            uint256 oldTier = userRep.tier;
            userRep.tier = newTier;
            
            // Trigger passport upgrade if applicable
            ReputationTier storage tierInfo = reputationTiers[newTier];
            if (tierInfo.passportTierEquivalent > passportNFT.getPassportTier(user)) {
                passportNFT.upgradePassport(user, tierInfo.passportTierEquivalent);
            }
            
            emit TierUpgrade(user, oldTier, newTier);
        }
        
        emit ReputationUpdated(user, category, points, userRep.totalScore, userRep.tier);
    }
    
    /**
     * @notice Apply reputation decay for inactive users
     */
    function _applyDecay(address user) internal {
        if (!decayConfig.decayEnabled) return;
        
        UserReputation storage userRep = userReputations[user];
        
        if (block.timestamp < userRep.decayStartTime) return;
        
        uint256 daysSinceDecayStart = (block.timestamp - userRep.decayStartTime) / 1 days;
        if (daysSinceDecayStart == 0) return;
        
        uint256 totalDecayRate = daysSinceDecayStart * decayConfig.dailyDecayRate;
        uint256 decayAmount = (userRep.totalScore * totalDecayRate) / 10000;
        
        // Ensure minimum retention
        uint256 minRetention = (userRep.totalScore * decayConfig.minRetentionRate) / 10000;
        if (userRep.totalScore - decayAmount < minRetention) {
            decayAmount = userRep.totalScore - minRetention;
        }
        
        if (decayAmount > 0) {
            userRep.totalScore -= decayAmount;
            
            // Proportionally reduce category scores
            uint256 totalCategoryScore = userRep.categoryScores[ReputationCategory.Governance] +
                                       userRep.categoryScores[ReputationCategory.Validation] +
                                       userRep.categoryScores[ReputationCategory.Community] +
                                       userRep.categoryScores[ReputationCategory.Leadership] +
                                       userRep.categoryScores[ReputationCategory.Innovation];
            
            if (totalCategoryScore > 0) {
                for (uint256 i = 0; i <= uint256(ReputationCategory.Innovation); i++) {
                    ReputationCategory cat = ReputationCategory(i);
                    uint256 categoryDecay = (userRep.categoryScores[cat] * decayAmount) / totalCategoryScore;
                    userRep.categoryScores[cat] -= categoryDecay;
                }
            }
            
            // Update tier
            uint256 newTier = _calculateTier(userRep.totalScore);
            if (newTier < userRep.tier) {
                userRep.tier = newTier;
            }
            
            emit DecayApplied(user, decayAmount, userRep.totalScore);
        }
        
        // Reset decay timer
        userRep.decayStartTime = block.timestamp + decayConfig.decayStartDelay;
    }
    
    /**
     * @notice Calculate tier based on total score
     */
    function _calculateTier(uint256 totalScore) internal view returns (uint256) {
        for (uint256 i = maxTier; i >= 1; i--) {
            if (totalScore >= reputationTiers[i].minScore) {
                return i;
            }
        }
        return 1; // Minimum tier
    }
    
    /**
     * @notice Add governance XP (called by voting system)
     * @param user Address of the user
     * @param amount Amount of XP to add
     */
    function addGovernanceXP(address user, uint256 amount) external onlyRole(DAO_ROLE) {
        recordActivity(user, ActivityType.Vote, abi.encode(amount));
        emit GovernanceXPAwarded(user, amount, "Voting participation");
    }
    
    /**
     * @notice Record vote activity
     * @param user Address of the user
     * @param proposalId ID of the proposal
     * @param support Whether vote was in support
     */
    function recordVote(
        address user,
        uint256 proposalId,
        bool support
    ) external onlyRole(DAO_ROLE) {
        UserReputation storage userRep = userReputations[user];
        userRep.proposalVotes[proposalId] = true;
        
        recordActivity(user, ActivityType.Vote, abi.encode(proposalId, support));
    }
    
    /**
     * @notice Record proposal creation
     * @param user Address of the user
     * @param proposalId ID of the proposal
     */
    function recordProposalCreation(address user, uint256 proposalId) external onlyRole(DAO_ROLE) {
        UserReputation storage userRep = userReputations[user];
        userRep.proposalCreated[proposalId] = true;
        
        recordActivity(user, ActivityType.ProposalCreate, abi.encode(proposalId));
    }
    
    /**
     * @notice Record successful proposal
     * @param user Address of the proposer
     * @param proposalId ID of the proposal
     * @param supportPercentage Percentage of support received
     */
    function recordSuccessfulProposal(
        address user,
        uint256 proposalId,
        uint256 supportPercentage
    ) external onlyRole(DAO_ROLE) {
        recordActivity(user, ActivityType.ProposalPass, abi.encode(proposalId, supportPercentage));
    }
    
    /**
     * @notice Get user reputation data
     */
    function getUserReputationData(address user) external view returns (
        uint256 governanceXP,
        uint256 totalScore,
        uint256 tier,
        uint256 participationScore,
        uint256 qualityScore
    ) {
        UserReputation storage userRep = userReputations[user];
        
        // Calculate participation score (based on activity diversity)
        participationScore = _calculateParticipationScore(user);
        
        // Calculate quality score (based on successful proposals and consistent voting)
        qualityScore = _calculateQualityScore(user);
        
        return (
            userRep.governanceXP,
            userRep.totalScore,
            userRep.tier,
            participationScore,
            qualityScore
        );
    }
    
    /**
     * @notice Calculate participation score
     */
    function _calculateParticipationScore(address user) internal view returns (uint256) {
        UserReputation storage userRep = userReputations[user];
        
        uint256 score = 0;
        uint256 categories = 0;
        
        // Check participation in each category
        for (uint256 i = 0; i <= uint256(ReputationCategory.Innovation); i++) {
            if (userRep.categoryScores[ReputationCategory(i)] > 0) {
                categories++;
                score += userRep.categoryScores[ReputationCategory(i)];
            }
        }
        
        // Bonus for participating in multiple categories
        if (categories >= 4) score = (score * 150) / 100; // 50% bonus
        else if (categories >= 3) score = (score * 125) / 100; // 25% bonus
        else if (categories >= 2) score = (score * 110) / 100; // 10% bonus
        
        return score;
    }
    
    /**
     * @notice Calculate quality score
     */
    function _calculateQualityScore(address user) internal view returns (uint256) {
        UserReputation storage userRep = userReputations[user];
        
        uint256 proposalCount = userRep.activityCounts[ActivityType.ProposalCreate];
        uint256 successfulProposalCount = userRep.activityCounts[ActivityType.ProposalPass];
        uint256 voteCount = userRep.activityCounts[ActivityType.Vote];
        
        uint256 score = 0;
        
        // Proposal success rate
        if (proposalCount > 0) {
            uint256 successRate = (successfulProposalCount * 100) / proposalCount;
            score += successRate * 10; // Up to 1000 points for 100% success rate
        }
        
        // Voting consistency
        if (voteCount > 10) {
            score += voteCount * 2; // 2 points per vote
        }
        
        // Leadership activities
        score += userRep.leadershipXP / 10;
        
        return score;
    }
    
    /**
     * @notice Get voting activity data
     * @param user Address of the user
     */
    function getVotingActivity(address user) external view returns (
        uint256 votesCast,
        uint256 proposalsCreated
    ) {
        UserReputation storage userRep = userReputations[user];
        return (
            userRep.activityCounts[ActivityType.Vote],
            userRep.activityCounts[ActivityType.ProposalCreate]
        );
    }
    
    /**
     * @notice Get governance XP for a user
     * @param user Address of the user
     */
    function getGovernanceXP(address user) external view returns (uint256) {
        return userReputations[user].governanceXP;
    }
    
    /**
     * @notice Get user's reputation breakdown by category
     */
    function getUserCategoryBreakdown(address user) external view returns (
        uint256 governance,
        uint256 validation,
        uint256 community,
        uint256 leadership,
        uint256 innovation
    ) {
        UserReputation storage userRep = userReputations[user];
        return (
            userRep.categoryScores[ReputationCategory.Governance],
            userRep.categoryScores[ReputationCategory.Validation],
            userRep.categoryScores[ReputationCategory.Community],
            userRep.categoryScores[ReputationCategory.Leadership],
            userRep.categoryScores[ReputationCategory.Innovation]
        );
    }
    
    /**
     * @notice Get reputation tier information
     */
    function getReputationTierInfo(uint256 tier) external view returns (
        string memory name,
        uint256 minScore,
        uint256 maxScore,
        uint256 passportTierEquivalent,
        string memory description,
        uint256[] memory benefits
    ) {
        if (tier > maxTier || tier == 0) {
            revert InvalidTier(tier);
        }
        
        ReputationTier storage tierInfo = reputationTiers[tier];
        return (
            tierInfo.name,
            tierInfo.minScore,
            tierInfo.maxScore,
            tierInfo.passportTierEquivalent,
            tierInfo.description,
            tierInfo.benefits
        );
    }
    
    /**
     * @notice Update activity configuration (admin only)
     */
    function updateActivityConfig(
        ActivityType activityType,
        ReputationCategory category,
        uint256 basePoints,
        uint256 maxDailyPoints,
        uint256 decayRate,
        bool isEnabled,
        uint256 cooldownPeriod,
        uint256 stakingMultiplier
    ) external onlyRole(ADMIN_ROLE) {
        activityConfigs[activityType] = ActivityConfig({
            activityType: activityType,
            category: category,
            basePoints: basePoints,
            maxDailyPoints: maxDailyPoints,
            decayRate: decayRate,
            isEnabled: isEnabled,
            cooldownPeriod: cooldownPeriod,
            stakingMultiplier: stakingMultiplier
        });
    }
    
    /**
     * @notice Update reputation tier (admin only)
     */
    function updateReputationTier(
        uint256 tier,
        string memory name,
        uint256 minScore,
        uint256 maxScore,
        uint256 passportTierEquivalent,
        uint256[] memory benefits,
        string memory description
    ) external onlyRole(ADMIN_ROLE) {
        if (tier > maxTier || tier == 0) {
            revert InvalidTier(tier);
        }
        
        reputationTiers[tier] = ReputationTier({
            tier: tier,
            name: name,
            minScore: minScore,
            maxScore: maxScore,
            passportTierEquivalent: passportTierEquivalent,
            benefits: benefits,
            description: description
        });
    }
    
    /**
     * @notice Update decay configuration (admin only)
     */
    function updateDecayConfig(
        uint256 decayStartDelay,
        uint256 dailyDecayRate,
        uint256 minRetentionRate,
        bool decayEnabled
    ) external onlyRole(ADMIN_ROLE) {
        decayConfig = DecayConfig({
            decayStartDelay: decayStartDelay,
            dailyDecayRate: dailyDecayRate,
            minRetentionRate: minRetentionRate,
            decayEnabled: decayEnabled
        });
    }
    
    /**
     * @notice Manually award reputation points (admin only)
     * @param user Address of the user
     * @param category Reputation category
     * @param points Points to award
     * @param reason Reason for the award
     */
    function awardReputationPoints(
        address user,
        ReputationCategory category,
        uint256 points,
        string memory reason
    ) external onlyRole(ADMIN_ROLE) {
        _updateUserReputation(user, category, points);
        emit GovernanceXPAwarded(user, points, reason);
    }
    
    /**
     * @notice Batch update user reputations (for migration or corrections)
     */
    function batchUpdateReputations(
        address[] memory users,
        uint256[] memory scores,
        ReputationCategory[] memory categories
    ) external onlyRole(ADMIN_ROLE) {
        require(
            users.length == scores.length && scores.length == categories.length,
            "Array length mismatch"
        );
        
        for (uint256 i = 0; i < users.length; i++) {
            _updateUserReputation(users[i], categories[i], scores[i]);
        }
    }
    
    /**
     * @notice Apply decay to multiple users (for maintenance)
     * @param users Array of user addresses
     */
    function batchApplyDecay(address[] memory users) external onlyRole(OPERATOR_ROLE) {
        for (uint256 i = 0; i < users.length; i++) {
            _applyDecay(users[i]);
        }
    }
    
    /**
     * @notice Get top users by total reputation score
     * @param limit Number of users to return
     */
    function getTopUsersByReputation(uint256 limit) external view returns (
        address[] memory users,
        uint256[] memory scores,
        uint256[] memory tiers
    ) {
        // Note: This is a simple implementation for demonstration
        // In production, consider maintaining sorted lists for efficiency
        users = new address[](0);
        scores = new uint256[](0);
        tiers = new uint256[](0);
        
        // This would require additional data structures for efficient implementation
        // Consider implementing with events and off-chain indexing for large-scale deployment
    }
    
    /**
     * @notice Get top users by category
     * @param category Reputation category
     * @param limit Number of users to return
     */
    function getTopUsersByCategory(
        ReputationCategory category,
        uint256 limit
    ) external view returns (
        address[] memory users,
        uint256[] memory scores
    ) {
        // Similar to above - simplified implementation
        users = new address[](0);
        scores = new uint256[](0);
        
        // Would require efficient sorting/indexing in production
    }
    
    /**
     * @notice Get user activity summary
     */
    function getUserActivitySummary(address user) external view returns (
        uint256[10] memory activityCounts, // Array of activity counts by type
        uint256 lastActivity,
        uint256 totalActivities,
        bool isActiveUser
    ) {
        UserReputation storage userRep = userReputations[user];
        
        totalActivities = 0;
        for (uint256 i = 0; i <= uint256(ActivityType.Mentorship); i++) {
            activityCounts[i] = userRep.activityCounts[ActivityType(i)];
            totalActivities += activityCounts[i];
        }
        
        return (
            activityCounts,
            userRep.lastUpdateTime,
            totalActivities,
            userRep.isActive && (block.timestamp - userRep.lastUpdateTime <= 30 days)
        );
    }
    
    /**
     * @notice Check if user qualifies for tier upgrade
     * @param user Address of the user
     * @return canUpgrade Whether user can upgrade
     * @return nextTier Next available tier
     * @return requiredScore Score needed for next tier
     */
    function checkTierUpgradeEligibility(address user) external view returns (
        bool canUpgrade,
        uint256 nextTier,
        uint256 requiredScore
    ) {
        UserReputation storage userRep = userReputations[user];
        uint256 currentTier = userRep.tier;
        
        if (currentTier >= maxTier) {
            return (false, currentTier, 0);
        }
        
        nextTier = currentTier + 1;
        requiredScore = reputationTiers[nextTier].minScore;
        canUpgrade = userRep.totalScore >= requiredScore;
    }
    
    /**
     * @notice Get contract statistics
     */
    function getContractStats() external view returns (
        uint256 _totalUsers,
        uint256 _totalActiveUsers,
        uint256 _maxTier,
        uint256 averageReputation,
        uint256 topTierUsers
    ) {
        _totalUsers = totalUsers;
        _totalActiveUsers = totalActiveUsers;
        _maxTier = maxTier;
        
        // These would be expensive to calculate on-chain for large user bases
        // Consider caching or computing off-chain
        averageReputation = 0;
        topTierUsers = 0;
    }
    
    /**
     * @notice Emergency reset user reputation (admin only)
     * @param user Address of the user
     * @param reason Reason for reset
     */
    function emergencyResetReputation(
        address user,
        string memory reason
    ) external onlyRole(ADMIN_ROLE) {
        UserReputation storage userRep = userReputations[user];
        
        // Reset all scores
        userRep.totalScore = 0;
        userRep.governanceXP = 0;
        userRep.validationXP = 0;
        userRep.communityXP = 0;
        userRep.leadershipXP = 0;
        userRep.innovationXP = 0;
        userRep.tier = 1;
        
        // Reset category scores
        for (uint256 i = 0; i <= uint256(ReputationCategory.Innovation); i++) {
            userRep.categoryScores[ReputationCategory(i)] = 0;
        }
        
        // Reset activity counts
        for (uint256 i = 0; i <= uint256(ActivityType.Mentorship); i++) {
            userRep.activityCounts[ActivityType(i)] = 0;
        }
        
        emit GovernanceXPAwarded(user, 0, string(abi.encodePacked("Emergency reset: ", reason)));
    }
    
    /**
     * @notice Set external contract addresses
     */
    function setContracts(
        address _stakeManager,
        address _passportNFT,
        address _experienceSystem
    ) external onlyRole(ADMIN_ROLE) {
        stakeManager = IStakeManager(_stakeManager);
        passportNFT = IPassportNFT(_passportNFT);
        experienceSystem = IExperienceSystem(_experienceSystem);
    }
    
    /**
     * @notice Get all reputation tiers
     */
    function getAllReputationTiers() external view returns (
        uint256[] memory tierNumbers,
        string[] memory names,
        uint256[] memory minScores,
        uint256[] memory maxScores
    ) {
        tierNumbers = new uint256[](maxTier);
        names = new string[](maxTier);
        minScores = new uint256[](maxTier);
        maxScores = new uint256[](maxTier);
        
        for (uint256 i = 1; i <= maxTier; i++) {
            ReputationTier storage tier = reputationTiers[i];
            tierNumbers[i-1] = tier.tier;
            names[i-1] = tier.name;
            minScores[i-1] = tier.minScore;
            maxScores[i-1] = tier.maxScore;
        }
    }
    
    /**
     * @notice Get detailed user reputation info
     */
    function getDetailedUserReputation(address user) external view returns (
        uint256 totalScore,
        uint256 tier,
        string memory tierName,
        uint256 governanceXP,
        uint256 validationXP,
        uint256 communityXP,
        uint256 leadershipXP,
        uint256 innovationXP,
        uint256 lastUpdateTime,
        bool isActive,
        uint256 nextTierScore
    ) {
        UserReputation storage userRep = userReputations[user];
        
        totalScore = userRep.totalScore;
        tier = userRep.tier;
        tierName = reputationTiers[tier].name;
        governanceXP = userRep.governanceXP;
        validationXP = userRep.validationXP;
        communityXP = userRep.communityXP;
        leadershipXP = userRep.leadershipXP;
        innovationXP = userRep.innovationXP;
        lastUpdateTime = userRep.lastUpdateTime;
        isActive = userRep.isActive;
        
        // Calculate score needed for next tier
        if (tier < maxTier) {
            nextTierScore = reputationTiers[tier + 1].minScore;
        } else {
            nextTierScore = 0; // Already at max tier
        }
    }
    
    /**
     * @notice Preview reputation gain for an activity (view function)
     * @param user Address of the user
     * @param activityType Type of activity
     * @param additionalData Additional data for calculation
     */
    function previewReputationGain(
        address user,
        ActivityType activityType,
        bytes memory additionalData
    ) external view returns (
        uint256 points,
        ReputationCategory category,
        bool withinDailyLimit,
        bool cooldownActive
    ) {
        ActivityConfig storage config = activityConfigs[activityType];
        
        if (!config.isEnabled) return (0, config.category, false, true);
        
        // Check cooldown
        cooldownActive = lastActivityTime[user][activityType] + config.cooldownPeriod > block.timestamp;
        
        // Check daily limits
        uint256 today = block.timestamp / 1 days;
        withinDailyLimit = dailyActivityPoints[user][today] + config.basePoints <= config.maxDailyPoints;
        
        // Calculate points
        points = _calculateActivityPoints(user, activityType, additionalData);
        category = config.category;
    }
    
    /**
     * @notice Emergency pause (admin only)
     */
    function emergencyPause() external onlyRole(ADMIN_ROLE) {
        _pause();
    }
    
    /**
     * @notice Emergency unpause (admin only)
     */
    function emergencyUnpause() external onlyRole(ADMIN_ROLE) {
        _unpause();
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