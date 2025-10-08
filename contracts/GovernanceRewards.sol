// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "@openzeppelin/contracts-upgradeable/proxy/utils/Initializable.sol";
import "@openzeppelin/contracts-upgradeable/access/AccessControlUpgradeable.sol";
import "@openzeppelin/contracts-upgradeable/utils/PausableUpgradeable.sol";
import "@openzeppelin/contracts-upgradeable/utils/ReentrancyGuardUpgradeable.sol";
import "@openzeppelin/contracts-upgradeable/proxy/utils/UUPSUpgradeable.sol";
import "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import "./interfaces/ITreasuryManager.sol";
import "./interfaces/IStakeManager.sol";
import "./interfaces/IPassportNFT.sol";

contract GovernanceRewards is 
    Initializable,
    AccessControlUpgradeable,
    PausableUpgradeable,
    ReentrancyGuardUpgradeable,
    UUPSUpgradeable
{
    bytes32 public constant ADMIN_ROLE = keccak256("ADMIN_ROLE");
    bytes32 public constant OPERATOR_ROLE = keccak256("OPERATOR_ROLE");
    bytes32 public constant DAO_ROLE = keccak256("DAO_ROLE");
    bytes32 public constant TREASURY_ROLE = keccak256("TREASURY_ROLE");
    bytes32 public constant UPGRADER_ROLE = keccak256("UPGRADER_ROLE");
    
    // Reward types
    enum RewardType {
        VoteMining,        // 0 - Rewards for voting on proposals
        ProposalCreation,  // 1 - Rewards for creating successful proposals
        ValidationRewards, // 2 - Validator-specific rewards
        SeasonRewards,     // 3 - End-of-season rewards
        SpecialEvents,     // 4 - Special event rewards
        Airdrop,           // 5 - Airdrop distributions
        GovernanceXP       // 6 - Governance experience rewards
    }
    
    // Structs
    struct RewardClaim {
        address user;
        uint256 amount;
        RewardType rewardType;
        uint256 proposalId;
        string reason;
        uint256 createdAt;
        uint256 claimedAt;
        bool claimed;
        bool approved;
    }
    
    struct UserRewards {
        uint256 totalEarned;
        uint256 totalClaimed;
        uint256 pendingRewards;
        uint256 lastClaimTime;
        uint256 voteMiningRewards;
        uint256 proposalRewards;
        uint256 seasonRewards;
        uint256 specialRewards;
        mapping(uint256 => bool) proposalRewardsClaimed; // proposalId => claimed
    }
    
    struct RewardPool {
        RewardType rewardType;
        uint256 totalPool;
        uint256 distributedAmount;
        uint256 remainingAmount;
        uint256 rewardRate;        // Rewards per action
        uint256 multiplier;        // Multiplier for tier/stake
        bool isActive;
        uint256 startTime;
        uint256 endTime;
    }
    
    struct VoteMiningConfig {
        uint256 baseRewardPerVote;
        uint256 stakeMultiplier;
        uint256 tierMultiplier;
        uint256 validatorBonus;
        uint256 lockDurationBonus;
        uint256 maxRewardPerProposal;
        uint256 proposalSuccessBonus;
    }
    
    // State variables
    IERC20 public rewardToken;
    ITreasuryManager public treasuryManager;
    IStakeManager public stakeManager;
    IPassportNFT public passportNFT;
    
    mapping(address => UserRewards) private userRewards;
    mapping(uint256 => RewardClaim) public rewardClaims;
    mapping(RewardType => RewardPool) public rewardPools;
    mapping(uint256 => uint256) public proposalRewardPools; // proposalId => reward amount
    mapping(address => uint256[]) public userClaimHistory;
    
    VoteMiningConfig public voteMiningConfig;
    uint256 public nextClaimId;
    uint256 public totalRewardsDistributed;
    uint256 public totalRewardsClaimed;
    uint256 public totalActiveUsers;
    
    // Claim settings
    uint256 public minClaimAmount;
    uint256 public claimCooldown;
    bool public autoApproveSmallClaims;
    uint256 public autoApproveLimit;
    
    // Events
    event RewardsClaimed(
        address indexed user,
        uint256 indexed claimId,
        uint256 amount,
        RewardType rewardType
    );
    event VoteMiningRewardsDistributed(
        uint256 indexed proposalId,
        address[] voters,
        uint256[] amounts,
        uint256 totalDistributed
    );
    event RewardPoolUpdated(
        RewardType indexed rewardType,
        uint256 totalPool,
        uint256 rewardRate
    );
    event RewardApproved(uint256 indexed claimId, address indexed approver);
    event RewardRejected(uint256 indexed claimId, address indexed rejector, string reason);
    event ConfigUpdated(string parameter, uint256 oldValue, uint256 newValue);
    
    // Custom errors
    error InsufficientRewardBalance(uint256 requested, uint256 available);
    error ClaimAlreadyProcessed(uint256 claimId);
    error ClaimNotFound(uint256 claimId);
    error InsufficientClaimAmount(uint256 amount, uint256 minimum);
    error ClaimCooldownActive(address user, uint256 remainingTime);
    error RewardPoolInactive(RewardType rewardType);
    error UnauthorizedClaim(address user);
    error InvalidRewardType(uint256 rewardType);
    error RewardAlreadyClaimed(address user, uint256 proposalId);
    
    /// @custom:oz-upgrades-unsafe-allow constructor
    constructor() {
        _disableInitializers();
    }
    
    function initialize(
        address admin,
        address _rewardToken,
        address _treasuryManager,
        address _stakeManager,
        address _passportNFT
    ) public initializer {
        __AccessControl_init();
        __Pausable_init();
        __ReentrancyGuard_init();
        __UUPSUpgradeable_init();
        
        _grantRole(DEFAULT_ADMIN_ROLE, admin);
        _grantRole(ADMIN_ROLE, admin);
        _grantRole(UPGRADER_ROLE, admin);
        
        rewardToken = IERC20(_rewardToken);
        treasuryManager = ITreasuryManager(_treasuryManager);
        stakeManager = IStakeManager(_stakeManager);
        passportNFT = IPassportNFT(_passportNFT);
        
        // Initialize configuration
        voteMiningConfig = VoteMiningConfig({
            baseRewardPerVote: 10 * 10**18,      // 10 tokens base
            stakeMultiplier: 1,                   // 1 token per 1000 staked
            tierMultiplier: 5 * 10**18,          // 5 tokens per tier
            validatorBonus: 20 * 10**18,         // 20 token bonus for validators
            lockDurationBonus: 100,               // 1% bonus per day locked (in basis points)
            maxRewardPerProposal: 1000 * 10**18, // Max 1000 tokens per proposal
            proposalSuccessBonus: 50 * 10**18    // 50 tokens bonus if proposal succeeds
        });
        
        minClaimAmount = 1 * 10**18;  // Min 1 token to claim
        claimCooldown = 1 days;       // 1 day between claims
        autoApproveSmallClaims = true;
        autoApproveLimit = 100 * 10**18; // Auto-approve up to 100 tokens
        
        nextClaimId = 1;
        
        _initializeRewardPools();
    }
    
    /**
     * @notice Initialize reward pools
     */
    function _initializeRewardPools() internal {
        // Vote Mining Pool
        rewardPools[RewardType.VoteMining] = RewardPool({
            rewardType: RewardType.VoteMining,
            totalPool: 1000000 * 10**18,    // 1M tokens
            distributedAmount: 0,
            remainingAmount: 1000000 * 10**18,
            rewardRate: 10 * 10**18,        // 10 tokens per vote
            multiplier: 100,                 // 1x multiplier
            isActive: true,
            startTime: block.timestamp,
            endTime: block.timestamp + 365 days
        });
        
        // Proposal Creation Pool
        rewardPools[RewardType.ProposalCreation] = RewardPool({
            rewardType: RewardType.ProposalCreation,
            totalPool: 500000 * 10**18,     // 500k tokens
            distributedAmount: 0,
            remainingAmount: 500000 * 10**18,
            rewardRate: 100 * 10**18,       // 100 tokens per proposal
            multiplier: 100,
            isActive: true,
            startTime: block.timestamp,
            endTime: block.timestamp + 365 days
        });
        
        // Season Rewards Pool
        rewardPools[RewardType.SeasonRewards] = RewardPool({
            rewardType: RewardType.SeasonRewards,
            totalPool: 2000000 * 10**18,    // 2M tokens
            distributedAmount: 0,
            remainingAmount: 2000000 * 10**18,
            rewardRate: 1000 * 10**18,      // 1000 tokens for top performers
            multiplier: 100,
            isActive: true,
            startTime: block.timestamp,
            endTime: block.timestamp + 365 days
        });
    }
    
    /**
     * @notice Distribute vote mining rewards to voters
     * @param proposalId ID of the proposal
     * @param voters Array of voter addresses
     * @param rewards Array of reward amounts
     */
    function distributeVoteMiningRewards(
        uint256 proposalId,
        address[] memory voters,
        uint256[] memory rewards
    ) external onlyRole(DAO_ROLE) whenNotPaused nonReentrant {
        if (voters.length != rewards.length) {
            revert("Array length mismatch");
        }
        
        RewardPool storage pool = rewardPools[RewardType.VoteMining];
        if (!pool.isActive) {
            revert RewardPoolInactive(RewardType.VoteMining);
        }
        
        uint256 totalDistribution = 0;
        
        for (uint256 i = 0; i < voters.length; i++) {
            address voter = voters[i];
            uint256 rewardAmount = rewards[i];
            
            // Check if reward already claimed for this proposal
            if (userRewards[voter].proposalRewardsClaimed[proposalId]) {
                continue; // Skip if already claimed
            }
            
            // Calculate actual reward based on user profile
            uint256 finalReward = calculateVoteMiningReward(voter, rewardAmount, proposalId);
            
            if (finalReward > 0) {
                // Update user rewards
                UserRewards storage userReward = userRewards[voter];
                userReward.pendingRewards += finalReward;
                userReward.voteMiningRewards += finalReward;
                userReward.totalEarned += finalReward;
                userReward.proposalRewardsClaimed[proposalId] = true;
                
                totalDistribution += finalReward;
                
                // Create automatic claim for small amounts
                if (autoApproveSmallClaims && finalReward <= autoApproveLimit) {
                    _createAutomaticClaim(voter, finalReward, RewardType.VoteMining, proposalId);
                }
            }
        }
        
        // Update pool
        pool.distributedAmount += totalDistribution;
        pool.remainingAmount -= totalDistribution;
        totalRewardsDistributed += totalDistribution;
        
        emit VoteMiningRewardsDistributed(proposalId, voters, rewards, totalDistribution);
    }
    
    /**
     * @notice Calculate vote mining reward for a user
     */
    function calculateVoteMiningReward(
        address user,
        uint256 baseReward,
        uint256 proposalId
    ) public view returns (uint256) {
        VoteMiningConfig memory config = voteMiningConfig;
        
        // Start with base reward
        uint256 reward = baseReward;
        
        // Apply stake multiplier
        uint256 userStake = stakeManager.getTotalStake(user);
        uint256 stakeBonus = (userStake / 1000) * config.stakeMultiplier; // Per 1000 tokens
        reward += stakeBonus;
        
        // Apply tier multiplier
        uint256 userTier = passportNFT.getPassportTier(user);
        reward += userTier * config.tierMultiplier;
        
        // Apply validator bonus
        if (stakeManager.isValidValidator(user)) {
            reward += config.validatorBonus;
        }
        
        // Cap at max reward per proposal
        if (reward > config.maxRewardPerProposal) {
            reward = config.maxRewardPerProposal;
        }
        
        return reward;
    }
    
    /**
     * @notice Create automatic claim for eligible rewards
     */
    function _createAutomaticClaim(
        address user,
        uint256 amount,
        RewardType rewardType,
        uint256 proposalId
    ) internal {
        uint256 claimId = nextClaimId++;
        
        rewardClaims[claimId] = RewardClaim({
            user: user,
            amount: amount,
            rewardType: rewardType,
            proposalId: proposalId,
            reason: "Automatic vote mining reward",
            createdAt: block.timestamp,
            claimedAt: 0,
            claimed: false,
            approved: true // Auto-approved
        });
        
        userClaimHistory[user].push(claimId);
        
        // Process claim immediately
        _processClaim(claimId);
    }
    
    /**
     * @notice Create manual reward claim
     * @param amount Amount to claim
     * @param rewardType Type of reward
     * @param reason Reason for claim
     */
    function createRewardClaim(
        uint256 amount,
        RewardType rewardType,
        string memory reason
    ) external whenNotPaused nonReentrant {
        UserRewards storage userReward = userRewards[msg.sender];
        
        if (amount < minClaimAmount) {
            revert InsufficientClaimAmount(amount, minClaimAmount);
        }
        
        if (amount > userReward.pendingRewards) {
            revert InsufficientRewardBalance(amount, userReward.pendingRewards);
        }
        
        if (block.timestamp < userReward.lastClaimTime + claimCooldown) {
            revert ClaimCooldownActive(
                msg.sender, 
                userReward.lastClaimTime + claimCooldown - block.timestamp
            );
        }
        
        uint256 claimId = nextClaimId++;
        
        rewardClaims[claimId] = RewardClaim({
            user: msg.sender,
            amount: amount,
            rewardType: rewardType,
            proposalId: 0,
            reason: reason,
            createdAt: block.timestamp,
            claimedAt: 0,
            claimed: false,
            approved: autoApproveSmallClaims && amount <= autoApproveLimit
        });
        
        userClaimHistory[msg.sender].push(claimId);
        
        // Deduct from pending rewards
        userReward.pendingRewards -= amount;
        
        // Auto-process if approved
        if (rewardClaims[claimId].approved) {
            _processClaim(claimId);
        }
        
        emit RewardsClaimed(msg.sender, claimId, amount, rewardType);
    }
    
    /**
     * @notice Process approved claim
     */
    function _processClaim(uint256 claimId) internal {
        RewardClaim storage claim = rewardClaims[claimId];
        
        if (claim.claimed) {
            revert ClaimAlreadyProcessed(claimId);
        }
        
        if (!claim.approved) {
            return; // Wait for approval
        }
        
        // Mark as claimed
        claim.claimed = true;
        claim.claimedAt = block.timestamp;
        
        // Update user stats
        UserRewards storage userReward = userRewards[claim.user];
        userReward.totalClaimed += claim.amount;
        userReward.lastClaimTime = block.timestamp;
        
        totalRewardsClaimed += claim.amount;
        
        // Request payment from treasury
        treasuryManager.requestRewardPayment(
            claim.user,
            claim.amount,
            string(abi.encodePacked("Governance reward claim #", _toString(claimId)))
        );
    }
    
    /**
     * @notice Approve reward claim (admin only)
     * @param claimId ID of the claim to approve
     */
    function approveClaim(uint256 claimId) external onlyRole(ADMIN_ROLE) {
        RewardClaim storage claim = rewardClaims[claimId];
        if (claim.user == address(0)) {
            revert ClaimNotFound(claimId);
        }
        
        if (claim.claimed) {
            revert ClaimAlreadyProcessed(claimId);
        }
        
        claim.approved = true;
        _processClaim(claimId);
        
        emit RewardApproved(claimId, msg.sender);
    }
    
    /**
     * @notice Reject reward claim (admin only)
     * @param claimId ID of the claim to reject
     * @param reason Reason for rejection
     */
    function rejectClaim(
        uint256 claimId,
        string memory reason
    ) external onlyRole(ADMIN_ROLE) {
        RewardClaim storage claim = rewardClaims[claimId];
        if (claim.user == address(0)) {
            revert ClaimNotFound(claimId);
        }
        
        if (claim.claimed) {
            revert ClaimAlreadyProcessed(claimId);
        }
        
        // Return rewards to user's pending balance
        UserRewards storage userReward = userRewards[claim.user];
        userReward.pendingRewards += claim.amount;
        
        // Delete the claim
        delete rewardClaims[claimId];
        
        emit RewardRejected(claimId, msg.sender, reason);
    }
    
    /**
     * @notice Distribute season rewards to top performers
     * @param recipients Array of recipient addresses
     * @param amounts Array of reward amounts
     * @param season Season identifier
     */
    function distributeSeasonRewards(
        address[] memory recipients,
        uint256[] memory amounts,
        uint256 season
    ) external onlyRole(ADMIN_ROLE) whenNotPaused {
        if (recipients.length != amounts.length) {
            revert("Array length mismatch");
        }
        
        RewardPool storage pool = rewardPools[RewardType.SeasonRewards];
        if (!pool.isActive) {
            revert RewardPoolInactive(RewardType.SeasonRewards);
        }
        
        uint256 totalDistribution = 0;
        
        for (uint256 i = 0; i < recipients.length; i++) {
            address recipient = recipients[i];
            uint256 amount = amounts[i];
            
            // Update user rewards
            UserRewards storage userReward = userRewards[recipient];
            userReward.pendingRewards += amount;
            userReward.seasonRewards += amount;
            userReward.totalEarned += amount;
            
            totalDistribution += amount;
            
            // Create automatic claim
            _createAutomaticClaim(recipient, amount, RewardType.SeasonRewards, season);
        }
        
        // Update pool
        pool.distributedAmount += totalDistribution;
        pool.remainingAmount -= totalDistribution;
        totalRewardsDistributed += totalDistribution;
    }
    
    /**
     * @notice Award special event rewards
     * @param recipient Address of recipient
     * @param amount Reward amount
     * @param reason Reason for reward
     */
    function awardSpecialReward(
        address recipient,
        uint256 amount,
        string memory reason
    ) external onlyRole(ADMIN_ROLE) whenNotPaused {
        UserRewards storage userReward = userRewards[recipient];
        userReward.pendingRewards += amount;
        userReward.specialRewards += amount;
        userReward.totalEarned += amount;
        
        totalRewardsDistributed += amount;
        
        // Create automatic claim for special rewards
        _createAutomaticClaim(recipient, amount, RewardType.SpecialEvents, 0);
    }
    
    /**
     * @notice Get user reward information
     */
    function getUserRewards(address user) external view returns (
        uint256 totalEarned,
        uint256 totalClaimed,
        uint256 pendingRewards,
        uint256 lastClaimTime,
        uint256 voteMiningRewards,
        uint256 proposalRewards,
        uint256 seasonRewards,
        uint256 specialRewards
    ) {
        UserRewards storage userReward = userRewards[user];
        return (
            userReward.totalEarned,
            userReward.totalClaimed,
            userReward.pendingRewards,
            userReward.lastClaimTime,
            userReward.voteMiningRewards,
            userReward.proposalRewards,
            userReward.seasonRewards,
            userReward.specialRewards
        );
    }
    
    /**
     * @notice Get user's claim history
     */
    function getUserClaimHistory(address user) external view returns (uint256[] memory) {
        return userClaimHistory[user];
    }
    
    /**
     * @notice Get claim details
     */
    function getClaimDetails(uint256 claimId) external view returns (
        address user,
        uint256 amount,
        RewardType rewardType,
        uint256 proposalId,
        string memory reason,
        uint256 createdAt,
        uint256 claimedAt,
        bool claimed,
        bool approved
    ) {
        RewardClaim storage claim = rewardClaims[claimId];
        return (
            claim.user,
            claim.amount,
            claim.rewardType,
            claim.proposalId,
            claim.reason,
            claim.createdAt,
            claim.claimedAt,
            claim.claimed,
            claim.approved
        );
    }
    
    /**
     * @notice Get pending claims (admin view)
     */
    function getPendingClaims() external view returns (uint256[] memory) {
        uint256 pendingCount = 0;
        
        // Count pending claims
        for (uint256 i = 1; i < nextClaimId; i++) {
            if (!rewardClaims[i].claimed && !rewardClaims[i].approved) {
                pendingCount++;
            }
        }
        
        // Build array
        uint256[] memory pendingClaims = new uint256[](pendingCount);
        uint256 index = 0;
        
        for (uint256 i = 1; i < nextClaimId; i++) {
            if (!rewardClaims[i].claimed && !rewardClaims[i].approved) {
                pendingClaims[index] = i;
                index++;
            }
        }
        
        return pendingClaims;
    }
    
    /**
     * @notice Update vote mining configuration (admin only)
     */
    function updateVoteMiningConfig(
        uint256 baseRewardPerVote,
        uint256 stakeMultiplier,
        uint256 tierMultiplier,
        uint256 validatorBonus,
        uint256 lockDurationBonus,
        uint256 maxRewardPerProposal,
        uint256 proposalSuccessBonus
    ) external onlyRole(ADMIN_ROLE) {
        voteMiningConfig.baseRewardPerVote = baseRewardPerVote;
        voteMiningConfig.stakeMultiplier = stakeMultiplier;
        voteMiningConfig.tierMultiplier = tierMultiplier;
        voteMiningConfig.validatorBonus = validatorBonus;
        voteMiningConfig.lockDurationBonus = lockDurationBonus;
        voteMiningConfig.maxRewardPerProposal = maxRewardPerProposal;
        voteMiningConfig.proposalSuccessBonus = proposalSuccessBonus;
    }
    
    /**
     * @notice Update claim settings (admin only)
     */
    function updateClaimSettings(
        uint256 _minClaimAmount,
        uint256 _claimCooldown,
        bool _autoApproveSmallClaims,
        uint256 _autoApproveLimit
    ) external onlyRole(ADMIN_ROLE) {
        minClaimAmount = _minClaimAmount;
        claimCooldown = _claimCooldown;
        autoApproveSmallClaims = _autoApproveSmallClaims;
        autoApproveLimit = _autoApproveLimit;
    }
    
    /**
     * @notice Update reward pool (admin only)
     */
    function updateRewardPool(
        RewardType rewardType,
        uint256 totalPool,
        uint256 rewardRate,
        bool isActive
    ) external onlyRole(ADMIN_ROLE) {
        RewardPool storage pool = rewardPools[rewardType];
        pool.totalPool = totalPool;
        pool.remainingAmount = totalPool - pool.distributedAmount;
        pool.rewardRate = rewardRate;
        pool.isActive = isActive;
        
        emit RewardPoolUpdated(rewardType, totalPool, rewardRate);
    }
    
    /**
     * @notice Get contract statistics
     */
    function getContractStats() external view returns (
        uint256 _totalRewardsDistributed,
        uint256 _totalRewardsClaimed,
        uint256 _totalActiveUsers,
        uint256 pendingClaimsCount,
        uint256 _nextClaimId
    ) {
        _totalRewardsDistributed = totalRewardsDistributed;
        _totalRewardsClaimed = totalRewardsClaimed;
        _totalActiveUsers = totalActiveUsers;
        _nextClaimId = nextClaimId;
        
        // Count pending claims
        for (uint256 i = 1; i < nextClaimId; i++) {
            if (!rewardClaims[i].claimed && !rewardClaims[i].approved) {
                pendingClaimsCount++;
            }
        }
    }
    
    /**
     * @notice Convert uint to string (helper function)
     */
    function _toString(uint256 value) internal pure returns (string memory) {
        if (value == 0) {
            return "0";
        }
        uint256 temp = value;
        uint256 digits;
        while (temp != 0) {
            digits++;
            temp /= 10;
        }
        bytes memory buffer = new bytes(digits);
        while (value != 0) {
            digits -= 1;
            buffer[digits] = bytes1(uint8(48 + uint256(value % 10)));
            value /= 10;
        }
        return string(buffer);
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