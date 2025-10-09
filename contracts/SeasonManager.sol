// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "@openzeppelin/contracts-upgradeable/proxy/utils/Initializable.sol";
import "@openzeppelin/contracts-upgradeable/access/AccessControlUpgradeable.sol";
import "@openzeppelin/contracts-upgradeable/utils/PausableUpgradeable.sol";
import "@openzeppelin/contracts-upgradeable/utils/ReentrancyGuardUpgradeable.sol";
import "@openzeppelin/contracts-upgradeable/proxy/utils/UUPSUpgradeable.sol";
import "@openzeppelin/contracts/utils/Strings.sol";

interface IVotingSystem {
    function getUserVotingStats(address user) external view returns (
        uint256 totalVotes,
        uint256 forVotes,
        uint256 againstVotes,
        uint256 abstainVotes,
        uint256 currentVotingPower,
        uint256 pendingRewards
    );
}

interface IStakeManager {
    function getValidatorInfo(address validator) external view returns (
        bool isActive,
        uint256 selfStake,
        uint256 delegatedStake,
        uint256 totalStake,
        uint256 commission,
        uint256 lastActivityTime,
        string memory metadataURI
    );
    function getActiveValidators() external view returns (address[] memory);
}

interface IReputationSystem {
    function getUserReputationData(address user) external view returns (
        uint256 governanceXP,
        uint256 totalScore,
        uint256 tier,
        uint256 participationScore,
        uint256 qualityScore
    );
}

interface ISeasonNFT {
    function mintMedal(
        address recipient,
        uint8 medalType, // MedalType enum
        uint256 season,
        uint256 rank,
        uint256 score,
        string memory achievement,
        uint8 rarity // Rarity enum
    ) external returns (uint256);
    function batchMintMedals(
        address[] memory recipients,
        uint8[] memory medalTypes,
        uint256 season,
        uint256[] memory ranks,
        uint256[] memory scores,
        string[] memory achievements
    ) external;
    function createNewSeason(
        string memory seasonName,
        uint256 duration,
        string memory themeURI
    ) external;
}

interface IGovernanceRewards {
    function distributeSeasonRewards(
        address[] memory recipients,
        uint256[] memory amounts,
        uint256 season
    ) external;
}

contract SeasonManager is
    Initializable,
    AccessControlUpgradeable,
    PausableUpgradeable,
    ReentrancyGuardUpgradeable,
    UUPSUpgradeable
{
    using Strings for uint256;
    bytes32 public constant ADMIN_ROLE = keccak256("ADMIN_ROLE");
    bytes32 public constant OPERATOR_ROLE = keccak256("OPERATOR_ROLE");
    bytes32 public constant DAO_ROLE = keccak256("DAO_ROLE");
    bytes32 public constant UPGRADER_ROLE = keccak256("UPGRADER_ROLE");
    
    // Season duration (3 months)
    uint256 public constant SEASON_DURATION = 90 days;
    uint256 public constant LEADERBOARD_SIZE = 100;
    uint256 public constant TOP_VALIDATORS = 10;
    
    // Medal types (matching SeasonNFT)
    enum MedalType {
        None,           // 0
        PolarisVoter,   // 1 - Top 100 voters
        PolarisValidator, // 2 - Top 10 validators
        CelestialLegend, // 3 - Exceptional achievements
        SeasonChampion,  // 4 - Season winner
        GovernanceHero,  // 5 - Outstanding governance participation
        CommunityBuilder // 6 - Community contributions
    }
    
    // Rarity levels (matching SeasonNFT)
    enum Rarity {
        Common,     // 0
        Uncommon,   // 1
        Rare,       // 2
        Epic,       // 3
        Legendary   // 4
    }
    
    // Structs
    struct Season {
        uint256 seasonNumber;
        string name;
        uint256 startTime;
        uint256 endTime;
        bool isActive;
        bool isFinalized;
        uint256 totalParticipants;
        uint256 totalVotes;
        uint256 totalRewardsDistributed;
        string themeURI;
        mapping(address => UserSeasonData) userData;
        address[] participants;
    }
    
    struct UserSeasonData {
        address user;
        uint256 voteCount;
        uint256 votingPower;
        uint256 proposalsCreated;
        uint256 governanceXP;
        uint256 validatorScore;
        uint256 delegatorScore;
        uint256 totalScore;
        uint256 rank;
        bool hasParticipated;
        bool rewardsDistributed;
        uint256[] earnedMedals;
    }
    
    struct LeaderboardEntry {
        address user;
        uint256 score;
        uint256 rank;
        string category;
    }
    
    struct SeasonConfig {
        uint256 votingWeight;        // Weight for voting activity
        uint256 proposalWeight;      // Weight for proposal creation
        uint256 governanceWeight;    // Weight for governance XP
        uint256 validatorWeight;     // Weight for validator performance
        uint256 delegatorWeight;     // Weight for delegator activity
        uint256 minParticipation;    // Minimum actions to qualify
    }
    
    struct RewardDistribution {
        uint256[] voterRewards;      // Rewards for top voters
        uint256[] validatorRewards;  // Rewards for top validators
        uint256 championReward;      // Reward for season champion
        uint256 totalRewardPool;     // Total rewards for season
    }
    
    // State variables
    IVotingSystem public votingSystem;
    IStakeManager public stakeManager;
    IReputationSystem public reputationSystem;
    ISeasonNFT public seasonNFT;
    IGovernanceRewards public governanceRewards;
    
    mapping(uint256 => Season) public seasons;
    mapping(address => mapping(uint256 => UserSeasonData)) public userSeasonData;
    mapping(uint256 => SeasonConfig) public seasonConfigs;
    mapping(uint256 => RewardDistribution) public seasonRewards;
    
    uint256 public currentSeason;
    uint256 public totalSeasonsCreated;
    SeasonConfig public defaultConfig;
    
    // Leaderboards (stored for historical purposes)
    mapping(uint256 => LeaderboardEntry[]) public voterLeaderboards;
    mapping(uint256 => LeaderboardEntry[]) public validatorLeaderboards;
    mapping(uint256 => address) public seasonChampions;
    
    // Events
    event SeasonStarted(uint256 indexed seasonNumber, string name, uint256 startTime, uint256 endTime);
    event SeasonEnded(uint256 indexed seasonNumber, uint256 totalParticipants, uint256 totalVotes);
    event SeasonFinalized(uint256 indexed seasonNumber, address champion, uint256 totalRewards);
    event LeaderboardUpdated(uint256 indexed seasonNumber, string category, uint256 timestamp);
    event UserScoreUpdated(uint256 indexed seasonNumber, address indexed user, uint256 newScore);
    event MedalsDistributed(uint256 indexed seasonNumber, uint256 totalMedals);
    event SeasonRewardsDistributed(uint256 indexed seasonNumber, uint256 totalAmount);
    
    // Custom errors
    error SeasonNotActive(uint256 season);
    error SeasonAlreadyFinalized(uint256 season);
    error SeasonNotFound(uint256 season);
    error InsufficientParticipation(address user, uint256 required, uint256 actual);
    error LeaderboardNotReady(uint256 season);
    error RewardsAlreadyDistributed(uint256 season);
    error InvalidSeasonConfig();
    
    /// @custom:oz-upgrades-unsafe-allow constructor
    constructor() {
        _disableInitializers();
    }
    
    function initialize(
        address admin,
        address _votingSystem,
        address _stakeManager,
        address _reputationSystem
    ) public initializer {
        __AccessControl_init();
        __Pausable_init();
        __ReentrancyGuard_init();
        __UUPSUpgradeable_init();
        
        _grantRole(DEFAULT_ADMIN_ROLE, admin);
        _grantRole(ADMIN_ROLE, admin);
        _grantRole(UPGRADER_ROLE, admin);
        
        votingSystem = IVotingSystem(_votingSystem);
        stakeManager = IStakeManager(_stakeManager);
        reputationSystem = IReputationSystem(_reputationSystem);
        
        // Initialize default configuration
        defaultConfig = SeasonConfig({
            votingWeight: 40,        // 40% weight for voting
            proposalWeight: 20,      // 20% weight for proposals
            governanceWeight: 25,    // 25% weight for governance XP
            validatorWeight: 10,     // 10% weight for validator performance
            delegatorWeight: 5,      // 5% weight for delegator activity
            minParticipation: 5      // Minimum 5 actions to qualify
        });
        
        _createInitialSeason();
    }
    
    /**
     * @notice Create initial season
     */
    function _createInitialSeason() internal {
        currentSeason = 1;
        totalSeasonsCreated = 1;
        
        Season storage season = seasons[1];
        season.seasonNumber = 1;
        season.name = "Genesis Season";
        season.startTime = block.timestamp;
        season.endTime = block.timestamp + SEASON_DURATION;
        season.isActive = true;
        season.isFinalized = false;
        season.themeURI = "genesis/";
        
        // Set season configuration
        seasonConfigs[1] = defaultConfig;
        
        // Initialize reward distribution
        seasonRewards[1] = RewardDistribution({
            voterRewards: new uint256[](LEADERBOARD_SIZE),
            validatorRewards: new uint256[](TOP_VALIDATORS),
            championReward: 10000 * 10**18, // 10k tokens for champion
            totalRewardPool: 100000 * 10**18 // 100k total pool
        });
        
        // Set graduated rewards for voters (top gets most)
        for (uint256 i = 0; i < LEADERBOARD_SIZE; i++) {
            seasonRewards[1].voterRewards[i] = 1000 * 10**18 - (i * 5 * 10**18); // 1000 down to 505 tokens
        }
        
        // Set validator rewards
        for (uint256 i = 0; i < TOP_VALIDATORS; i++) {
            seasonRewards[1].validatorRewards[i] = 5000 * 10**18 - (i * 200 * 10**18); // 5000 down to 3200 tokens
        }
        
        emit SeasonStarted(1, "Genesis Season", season.startTime, season.endTime);
    }
    
    /**
     * @notice Update user score for current season
     * @param user Address of the user
     */
    function updateUserScore(address user) external onlyRole(DAO_ROLE) {
        _updateUserScore(user, currentSeason);
    }
    
    /**
     * @notice Internal function to update user score
     */
    function _updateUserScore(address user, uint256 seasonNumber) internal {
        Season storage season = seasons[seasonNumber];
        if (!season.isActive) {
            revert SeasonNotActive(seasonNumber);
        }
        
        UserSeasonData storage userData = season.userData[user];
        
        // Get user data from external contracts
        (uint256 totalVotes,,,, uint256 votingPower,) = votingSystem.getUserVotingStats(user);
        (uint256 govXP, uint256 totalRepScore, uint256 tier,,) = reputationSystem.getUserReputationData(user);
        
        // Get validator data if applicable
        uint256 validatorScore = 0;
        (bool isActive,,,, uint256 commission,,) = stakeManager.getValidatorInfo(user);
        if (isActive) {
            // Score based on uptime, low commission, etc.
            validatorScore = (10000 - commission) / 100; // Convert commission to score
        }
        
        // Calculate total score using weights
        SeasonConfig storage config = seasonConfigs[seasonNumber];
        uint256 newScore = 
            (totalVotes * config.votingWeight) +
            (govXP * config.governanceWeight / 100) +
            (validatorScore * config.validatorWeight) +
            (totalRepScore * config.delegatorWeight / 100);
        
        // Update user data
        if (!userData.hasParticipated) {
            season.participants.push(user);
            season.totalParticipants++;
            userData.hasParticipated = true;
        }
        
        userData.user = user;
        userData.voteCount = totalVotes;
        userData.votingPower = votingPower;
        userData.governanceXP = govXP;
        userData.validatorScore = validatorScore;
        userData.totalScore = newScore;
        
        emit UserScoreUpdated(seasonNumber, user, newScore);
    }
    
    /**
     * @notice Batch update multiple user scores
     * @param users Array of user addresses
     */
    function batchUpdateUserScores(address[] memory users) external onlyRole(OPERATOR_ROLE) {
        for (uint256 i = 0; i < users.length; i++) {
            _updateUserScore(users[i], currentSeason);
        }
    }
    
    /**
     * @notice End current season and start new one
     * @param newSeasonName Name for the new season
     * @param newThemeURI Theme URI for new season
     */
    function endSeasonAndStartNew(
        string memory newSeasonName,
        string memory newThemeURI
    ) external onlyRole(ADMIN_ROLE) nonReentrant {
        // End current season
        Season storage currentSeasonData = seasons[currentSeason];
        currentSeasonData.isActive = false;
        currentSeasonData.endTime = block.timestamp;
        
        emit SeasonEnded(currentSeason, currentSeasonData.totalParticipants, currentSeasonData.totalVotes);
        
        // Create new season
        uint256 newSeasonNumber = totalSeasonsCreated + 1;
        Season storage newSeason = seasons[newSeasonNumber];
        
        newSeason.seasonNumber = newSeasonNumber;
        newSeason.name = newSeasonName;
        newSeason.startTime = block.timestamp;
        newSeason.endTime = block.timestamp + SEASON_DURATION;
        newSeason.isActive = true;
        newSeason.isFinalized = false;
        newSeason.themeURI = newThemeURI;
        
        // Copy configuration from previous season
        seasonConfigs[newSeasonNumber] = seasonConfigs[currentSeason];
        
        // Initialize new season rewards
        seasonRewards[newSeasonNumber] = seasonRewards[currentSeason]; // Copy structure
        
        currentSeason = newSeasonNumber;
        totalSeasonsCreated++;
        
        // Create new season in NFT contract
        if (address(seasonNFT) != address(0)) {
            seasonNFT.createNewSeason(newSeasonName, SEASON_DURATION, newThemeURI);
        }
        
        emit SeasonStarted(newSeasonNumber, newSeasonName, block.timestamp, block.timestamp + SEASON_DURATION);
    }
    
    /**
     * @notice Generate leaderboards for ended season
     * @param seasonNumber Season to generate leaderboards for
     */
    function generateLeaderboards(uint256 seasonNumber) external onlyRole(OPERATOR_ROLE) {
        Season storage season = seasons[seasonNumber];
        if (season.isActive) {
            revert SeasonNotActive(seasonNumber);
        }
        
        if (season.isFinalized) {
            revert SeasonAlreadyFinalized(seasonNumber);
        }
        
        // Generate voter leaderboard
        _generateVoterLeaderboard(seasonNumber);
        
        // Generate validator leaderboard
        _generateValidatorLeaderboard(seasonNumber);
        
        // Determine season champion (highest overall score)
        _determineSeasonChampion(seasonNumber);
        
        emit LeaderboardUpdated(seasonNumber, "all", block.timestamp);
    }
    
    /**
     * @notice Generate voter leaderboard
     */
    function _generateVoterLeaderboard(uint256 seasonNumber) internal {
        Season storage season = seasons[seasonNumber];
        address[] memory participants = season.participants;
        
        // Create temporary array for sorting
        LeaderboardEntry[] memory entries = new LeaderboardEntry[](participants.length);
        uint256 validCount = 0;
        
        // Collect scores from eligible voters
        for (uint256 i = 0; i < participants.length; i++) {
            address user = participants[i];
            UserSeasonData storage userData = season.userData[user];
            
            // Check minimum participation
            if (userData.voteCount >= seasonConfigs[seasonNumber].minParticipation) {
                entries[validCount] = LeaderboardEntry({
                    user: user,
                    score: userData.totalScore,
                    rank: 0, // Will be set after sorting
                    category: "voter"
                });
                validCount++;
            }
        }
        
        // Sort by score (bubble sort for simplicity, consider more efficient for production)
        for (uint256 i = 0; i < validCount - 1; i++) {
            for (uint256 j = 0; j < validCount - i - 1; j++) {
                if (entries[j].score < entries[j + 1].score) {
                    LeaderboardEntry memory temp = entries[j];
                    entries[j] = entries[j + 1];
                    entries[j + 1] = temp;
                }
            }
        }
        
        // Store top 100 and assign ranks
        uint256 leaderboardSize = validCount > LEADERBOARD_SIZE ? LEADERBOARD_SIZE : validCount;
        delete voterLeaderboards[seasonNumber]; // Clear existing
        
        for (uint256 i = 0; i < leaderboardSize; i++) {
            entries[i].rank = i + 1;
            voterLeaderboards[seasonNumber].push(entries[i]);
            
            // Update user rank in season data
            season.userData[entries[i].user].rank = i + 1;
        }
    }
    
    /**
     * @notice Generate validator leaderboard
     */
    function _generateValidatorLeaderboard(uint256 seasonNumber) internal {
        address[] memory validators = stakeManager.getActiveValidators();
        
        // Create temporary array for validator scores
        LeaderboardEntry[] memory entries = new LeaderboardEntry[](validators.length);
        uint256 validCount = 0;
        
        for (uint256 i = 0; i < validators.length; i++) {
            address validator = validators[i];
            UserSeasonData storage userData = seasons[seasonNumber].userData[validator];
            
            if (userData.hasParticipated && userData.validatorScore > 0) {
                entries[validCount] = LeaderboardEntry({
                    user: validator,
                    score: userData.validatorScore,
                    rank: 0,
                    category: "validator"
                });
                validCount++;
            }
        }
        
        // Sort validator entries
        for (uint256 i = 0; i < validCount - 1; i++) {
            for (uint256 j = 0; j < validCount - i - 1; j++) {
                if (entries[j].score < entries[j + 1].score) {
                    LeaderboardEntry memory temp = entries[j];
                    entries[j] = entries[j + 1];
                    entries[j + 1] = temp;
                }
            }
        }
        
        // Store top 10 validators
        uint256 leaderboardSize = validCount > TOP_VALIDATORS ? TOP_VALIDATORS : validCount;
        delete validatorLeaderboards[seasonNumber];
        
        for (uint256 i = 0; i < leaderboardSize; i++) {
            entries[i].rank = i + 1;
            validatorLeaderboards[seasonNumber].push(entries[i]);
        }
    }
    
    /**
     * @notice Determine season champion (highest overall score)
     */
    function _determineSeasonChampion(uint256 seasonNumber) internal {
        LeaderboardEntry[] memory voterBoard = voterLeaderboards[seasonNumber];
        
        if (voterBoard.length > 0) {
            seasonChampions[seasonNumber] = voterBoard[0].user; // Top voter becomes champion
        }
    }
    
    /**
     * @notice Distribute season rewards and medals
     * @param seasonNumber Season to distribute rewards for
     */
    function distributeSeasonRewards(uint256 seasonNumber) external onlyRole(ADMIN_ROLE) nonReentrant {
        Season storage season = seasons[seasonNumber];
        
        if (season.isActive) {
            revert SeasonNotActive(seasonNumber);
        }
        
        if (season.isFinalized) {
            revert RewardsAlreadyDistributed(seasonNumber);
        }
        
        // Generate leaderboards if not done
        if (voterLeaderboards[seasonNumber].length == 0) {
            _generateVoterLeaderboard(seasonNumber);
            _generateValidatorLeaderboard(seasonNumber);
            _determineSeasonChampion(seasonNumber);
        }
        
        // Distribute medals
        _distributeMedals(seasonNumber);
        
        // Distribute token rewards
        _distributeTokenRewards(seasonNumber);
        
        // Mark season as finalized
        season.isFinalized = true;
        
        emit SeasonFinalized(
            seasonNumber, 
            seasonChampions[seasonNumber], 
            seasonRewards[seasonNumber].totalRewardPool
        );
    }
    
    /**
     * @notice Distribute NFT medals
     */
    function _distributeMedals(uint256 seasonNumber) internal {
        if (address(seasonNFT) == address(0)) return;
        
        uint256 totalMedals = 0;
        
        // Distribute Polaris Voter medals (top 100)
        LeaderboardEntry[] memory voters = voterLeaderboards[seasonNumber];
        for (uint256 i = 0; i < voters.length && i < LEADERBOARD_SIZE; i++) {
            Rarity rarity = _getRarityByRank(i + 1, LEADERBOARD_SIZE);
            
            seasonNFT.mintMedal(
                voters[i].user,
                uint8(MedalType.PolarisVoter),
                seasonNumber,
                i + 1,
                voters[i].score,
                string(abi.encodePacked("Top ", (i + 1).toString(), " Voter of Season")),
                uint8(rarity)
            );
            totalMedals++;
        }
        
        // Distribute Polaris Validator medals (top 10)
        LeaderboardEntry[] memory validators = validatorLeaderboards[seasonNumber];
        for (uint256 i = 0; i < validators.length && i < TOP_VALIDATORS; i++) {
            Rarity rarity = _getRarityByRank(i + 1, TOP_VALIDATORS);
            
            seasonNFT.mintMedal(
                validators[i].user,
                uint8(MedalType.PolarisValidator),
                seasonNumber,
                i + 1,
                validators[i].score,
                string(abi.encodePacked("Top ", (i + 1).toString(), " Validator of Season")),
                uint8(rarity)
            );
            totalMedals++;
        }
        
        // Distribute Season Champion medal
        address champion = seasonChampions[seasonNumber];
        if (champion != address(0)) {
            seasonNFT.mintMedal(
                champion,
                uint8(MedalType.SeasonChampion),
                seasonNumber,
                1,
                seasons[seasonNumber].userData[champion].totalScore,
                "Season Champion - Ultimate Achievement",
                uint8(Rarity.Legendary)
            );
            totalMedals++;
        }
        
        emit MedalsDistributed(seasonNumber, totalMedals);
    }
    
    /**
     * @notice Distribute token rewards
     */
    function _distributeTokenRewards(uint256 seasonNumber) internal {
        if (address(governanceRewards) == address(0)) return;
        
        RewardDistribution storage rewards = seasonRewards[seasonNumber];
        LeaderboardEntry[] memory voters = voterLeaderboards[seasonNumber];
        LeaderboardEntry[] memory validators = validatorLeaderboards[seasonNumber];
        
        // Prepare voter rewards
        address[] memory voterAddresses = new address[](voters.length);
        uint256[] memory voterAmounts = new uint256[](voters.length);
        
        for (uint256 i = 0; i < voters.length; i++) {
            voterAddresses[i] = voters[i].user;
            voterAmounts[i] = rewards.voterRewards[i];
        }
        
        // Prepare validator rewards
        address[] memory validatorAddresses = new address[](validators.length);
        uint256[] memory validatorAmounts = new uint256[](validators.length);
        
        for (uint256 i = 0; i < validators.length; i++) {
            validatorAddresses[i] = validators[i].user;
            validatorAmounts[i] = rewards.validatorRewards[i];
        }
        
        // Distribute voter rewards
        if (voterAddresses.length > 0) {
            governanceRewards.distributeSeasonRewards(voterAddresses, voterAmounts, seasonNumber);
        }
        
        // Distribute validator rewards
        if (validatorAddresses.length > 0) {
            governanceRewards.distributeSeasonRewards(validatorAddresses, validatorAmounts, seasonNumber);
        }
        
        // Distribute champion reward
        address champion = seasonChampions[seasonNumber];
        if (champion != address(0)) {
            address[] memory championArray = new address[](1);
            uint256[] memory championAmount = new uint256[](1);
            championArray[0] = champion;
            championAmount[0] = rewards.championReward;
            
            governanceRewards.distributeSeasonRewards(championArray, championAmount, seasonNumber);
        }
        
        emit SeasonRewardsDistributed(seasonNumber, rewards.totalRewardPool);
    }
    
    /**
     * @notice Get rarity based on rank
     */
    function _getRarityByRank(uint256 rank, uint256 total) internal pure returns (Rarity) {
        uint256 percentile = (rank * 100) / total;
        
        if (rank == 1) return Rarity.Legendary;         // #1
        if (percentile <= 5) return Rarity.Epic;        // Top 5%
        if (percentile <= 15) return Rarity.Rare;       // Top 15%
        if (percentile <= 40) return Rarity.Uncommon;   // Top 40%
        return Rarity.Common;                           // Rest
    }
    
    /**
     * @notice Get season information
     */
    function getSeasonInfo(uint256 seasonNumber) external view returns (
        string memory name,
        uint256 startTime,
        uint256 endTime,
        bool isActive,
        bool isFinalized,
        uint256 totalParticipants,
        address champion
    ) {
        Season storage season = seasons[seasonNumber];
        return (
            season.name,
            season.startTime,
            season.endTime,
            season.isActive,
            season.isFinalized,
            season.totalParticipants,
            seasonChampions[seasonNumber]
        );
    }
    
    /**
     * @notice Get user season data
     */
    function getUserSeasonData(uint256 seasonNumber, address user) external view returns (
        uint256 voteCount,
        uint256 totalScore,
        uint256 rank,
        bool hasParticipated,
        bool rewardsDistributed,
        uint256[] memory earnedMedals
    ) {
        UserSeasonData storage userData = seasons[seasonNumber].userData[user];
        return (
            userData.voteCount,
            userData.totalScore,
            userData.rank,
            userData.hasParticipated,
            userData.rewardsDistributed,
            userData.earnedMedals
        );
    }
    
    /**
     * @notice Get voter leaderboard
     */
    function getVoterLeaderboard(uint256 seasonNumber) external view returns (
        address[] memory users,
        uint256[] memory scores,
        uint256[] memory ranks
    ) {
        LeaderboardEntry[] memory entries = voterLeaderboards[seasonNumber];
        
        users = new address[](entries.length);
        scores = new uint256[](entries.length);
        ranks = new uint256[](entries.length);
        
        for (uint256 i = 0; i < entries.length; i++) {
            users[i] = entries[i].user;
            scores[i] = entries[i].score;
            ranks[i] = entries[i].rank;
        }
    }
    
    /**
     * @notice Get validator leaderboard
     */
    function getValidatorLeaderboard(uint256 seasonNumber) external view returns (
        address[] memory validators,
        uint256[] memory scores,
        uint256[] memory ranks
    ) {
        LeaderboardEntry[] memory entries = validatorLeaderboards[seasonNumber];
        
        validators = new address[](entries.length);
        scores = new uint256[](entries.length);
        ranks = new uint256[](entries.length);
        
        for (uint256 i = 0; i < entries.length; i++) {
            validators[i] = entries[i].user;
            scores[i] = entries[i].score;
            ranks[i] = entries[i].rank;
        }
    }
    
    /**
     * @notice Update season configuration
     */
    function updateSeasonConfig(
        uint256 seasonNumber,
        uint256 votingWeight,
        uint256 proposalWeight,
        uint256 governanceWeight,
        uint256 validatorWeight,
        uint256 delegatorWeight,
        uint256 minParticipation
    ) external onlyRole(ADMIN_ROLE) {
        if (votingWeight + proposalWeight + governanceWeight + validatorWeight + delegatorWeight != 100) {
            revert InvalidSeasonConfig();
        }
        
        seasonConfigs[seasonNumber] = SeasonConfig({
            votingWeight: votingWeight,
            proposalWeight: proposalWeight,
            governanceWeight: governanceWeight,
            validatorWeight: validatorWeight,
            delegatorWeight: delegatorWeight,
            minParticipation: minParticipation
        });
    }
    
    /**
     * @notice Set external contract addresses
     */
    function setContracts(
        address _seasonNFT,
        address _governanceRewards
    ) external onlyRole(ADMIN_ROLE) {
        seasonNFT = ISeasonNFT(_seasonNFT);
        governanceRewards = IGovernanceRewards(_governanceRewards);
    }
    
    /**
     * @notice Get contract statistics
     */
    function getContractStats() external view returns (
        uint256 _currentSeason,
        uint256 _totalSeasonsCreated,
        uint256 currentSeasonParticipants,
        bool currentSeasonActive
    ) {
        _currentSeason = currentSeason;
        _totalSeasonsCreated = totalSeasonsCreated;
        currentSeasonParticipants = seasons[currentSeason].totalParticipants;
        currentSeasonActive = seasons[currentSeason].isActive;
    }
    
    /**
     * @notice Emergency pause
     */
    function emergencyPause() external onlyRole(ADMIN_ROLE) {
        _pause();
    }
    
    /**
     * @notice Emergency unpause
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