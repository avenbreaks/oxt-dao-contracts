// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "@openzeppelin/contracts-upgradeable/proxy/utils/Initializable.sol";
import "@openzeppelin/contracts-upgradeable/access/AccessControlUpgradeable.sol";
import "@openzeppelin/contracts-upgradeable/utils/PausableUpgradeable.sol";
import "@openzeppelin/contracts-upgradeable/utils/ReentrancyGuardUpgradeable.sol";
import "@openzeppelin/contracts-upgradeable/proxy/utils/UUPSUpgradeable.sol";
import "./interfaces/IStakeManager.sol";
import "./interfaces/IPassportNFT.sol";
import "./interfaces/IProposalManager.sol";
import "./interfaces/IGovernanceRewards.sol";
import "./interfaces/IReputationSystem.sol";

/// @custom:security-contact joywibowo10@gmail.com
contract VotingSystem is 
    Initializable,
    AccessControlUpgradeable,
    PausableUpgradeable,
    ReentrancyGuardUpgradeable,
    UUPSUpgradeable
{
    bytes32 public constant ADMIN_ROLE = keccak256("ADMIN_ROLE");
    bytes32 public constant OPERATOR_ROLE = keccak256("OPERATOR_ROLE");
    bytes32 public constant DAO_ROLE = keccak256("DAO_ROLE");
    bytes32 public constant UPGRADER_ROLE = keccak256("UPGRADER_ROLE");
    
    // Vote types
    enum VoteType { Against, For, Abstain }
    
    // Structs
    struct Vote {
        address voter;
        uint256 proposalId;
        VoteType voteType;
        uint256 votingPower;
        uint256 lockedStake;
        uint256 lockDuration;
        uint256 voteTime;
        string reason;
        bool rewardClaimed;
    }
    
    struct ProposalVoting {
        uint256 proposalId;
        uint256 forVotes;
        uint256 againstVotes;
        uint256 abstainVotes;
        uint256 totalVotingPower;
        uint256 totalVoters;
        address[] voters;
        mapping(address => Vote) votes;
        bool finalized;
        uint256 rewardPool;
    }
    
    struct VotingConfig {
        uint256 baseVotingPower;       // Base voting power multiplier
        uint256 stakeMultiplier;       // Multiplier for stake amount
        uint256 tierMultiplier;        // Multiplier for passport tier
        uint256 validatorBonus;        // Extra power for validators
        uint256 lockBonusMultiplier;   // Bonus for longer locks
        uint256 maxLockDuration;       // Maximum lock duration
        uint256 minVotingPower;        // Minimum required voting power
    }
    
    // State variables
    IStakeManager public stakeManager;
    IPassportNFT public passportNFT;
    IProposalManager public proposalManager;
    IGovernanceRewards public governanceRewards;
    IReputationSystem public reputationSystem;
    
    mapping(uint256 => ProposalVoting) public proposalVotings;
    mapping(address => uint256[]) public userVotes; // user => proposal IDs voted on
    mapping(address => mapping(uint256 => bool)) public hasVoted;
    mapping(address => uint256) public userVotingPower;
    mapping(address => uint256) public totalVotesCast;
    
    VotingConfig public votingConfig;
    uint256 public totalProposalsVoted;
    uint256 public totalVotesCastGlobal;
    
    // Vote mining rewards
    mapping(uint256 => uint256) public proposalRewardPools;
    mapping(address => uint256) public pendingRewards;
    uint256 public rewardPerVote;
    uint256 public totalRewardsDistributed;
    
    // Events
    event VoteCast(
        address indexed voter,
        uint256 indexed proposalId,
        VoteType voteType,
        uint256 votingPower,
        uint256 lockedStake,
        string reason
    );
    event VotingFinalized(
        uint256 indexed proposalId,
        uint256 forVotes,
        uint256 againstVotes,
        uint256 abstainVotes,
        uint256 totalVoters
    );
    event VoteMiningRewardsClaimed(address indexed user, uint256 amount);
    event RewardPoolUpdated(uint256 indexed proposalId, uint256 rewardAmount);
    event VotingConfigUpdated();
    
    // Custom errors
    error ProposalNotFound(uint256 proposalId);
    error ProposalNotActive(uint256 proposalId);
    error AlreadyVoted(address voter, uint256 proposalId);
    error InsufficientVotingPower(uint256 required, uint256 available);
    error InvalidLockDuration(uint256 duration, uint256 maxDuration);
    error VotingAlreadyFinalized(uint256 proposalId);
    error NoActivePassport(address user);
    error InsufficientStake(address user);
    error InvalidVoteType(uint256 voteType);
    error RewardAlreadyClaimed(address user, uint256 proposalId);
    
    /// @custom:oz-upgrades-unsafe-allow constructor
    constructor() {
        _disableInitializers();
    }
    
    function initialize(
        address admin,
        address _stakeManager,
        address _passportNFT,
        address _proposalManager
    ) public initializer {
        __AccessControl_init();
        __Pausable_init();
        __ReentrancyGuard_init();
        __UUPSUpgradeable_init();
        
        _grantRole(DEFAULT_ADMIN_ROLE, admin);
        _grantRole(ADMIN_ROLE, admin);
        _grantRole(UPGRADER_ROLE, admin);
        
        stakeManager = IStakeManager(_stakeManager);
        passportNFT = IPassportNFT(_passportNFT);
        proposalManager = IProposalManager(_proposalManager);
        
        // Initialize voting configuration
        votingConfig = VotingConfig({
            baseVotingPower: 1000,      // Base 1000 power
            stakeMultiplier: 1,         // 1 power per token staked
            tierMultiplier: 2000,       // 2000 power per tier level
            validatorBonus: 5000,       // Extra 5000 power for validators
            lockBonusMultiplier: 100,   // 1% bonus per day locked
            maxLockDuration: 365 days,  // Maximum 1 year lock
            minVotingPower: 1000        // Minimum 1000 power to vote
        });
        
        rewardPerVote = 10 * 10**18; // 10 tokens per vote base reward
    }
    
    /**
     * @notice Cast vote on a proposal
     * @param proposalId ID of the proposal
     * @param support Vote type (0=Against, 1=For, 2=Abstain)
     * @param reason Reason for the vote
     */
    function vote(
        uint256 proposalId,
        bool support,
        string memory reason
    ) external whenNotPaused nonReentrant {
        _vote(proposalId, support ? VoteType.For : VoteType.Against, reason, 0);
    }
    
    /**
     * @notice Cast vote with stake lock for bonus power
     * @param proposalId ID of the proposal
     * @param support Vote type (0=Against, 1=For, 2=Abstain)
     * @param reason Reason for the vote
     * @param lockDuration Duration to lock stake for bonus
     */
    function voteWithLock(
        uint256 proposalId,
        bool support,
        string memory reason,
        uint256 lockDuration
    ) external whenNotPaused nonReentrant {
        if (lockDuration > votingConfig.maxLockDuration) {
            revert InvalidLockDuration(lockDuration, votingConfig.maxLockDuration);
        }
        
        _vote(proposalId, support ? VoteType.For : VoteType.Against, reason, lockDuration);
    }
    
    /**
     * @notice Cast abstain vote
     * @param proposalId ID of the proposal
     * @param reason Reason for abstaining
     */
    function abstain(
        uint256 proposalId,
        string memory reason
    ) external whenNotPaused nonReentrant {
        _vote(proposalId, VoteType.Abstain, reason, 0);
    }
    
    /**
     * @notice Internal vote function
     */
    function _vote(
        uint256 proposalId,
        VoteType voteType,
        string memory reason,
        uint256 lockDuration
    ) internal {
        // Check proposal status
        uint256 proposalStatus = proposalManager.getProposalStatus(proposalId);
        if (proposalStatus != 1) { // 1 = Active status
            revert ProposalNotActive(proposalId);
        }
        
        // Check if user already voted
        if (hasVoted[msg.sender][proposalId]) {
            revert AlreadyVoted(msg.sender, proposalId);
        }
        
        // Check user eligibility
        if (!passportNFT.hasActivePassport(msg.sender)) {
            revert NoActivePassport(msg.sender);
        }
        
        // Calculate voting power
        uint256 votingPower = calculateVotingPower(msg.sender, lockDuration);
        if (votingPower < votingConfig.minVotingPower) {
            revert InsufficientVotingPower(votingConfig.minVotingPower, votingPower);
        }
        
        // Initialize proposal voting if needed
        ProposalVoting storage proposalVoting = proposalVotings[proposalId];
        if (proposalVoting.proposalId == 0) {
            proposalVoting.proposalId = proposalId;
            proposalVoting.rewardPool = rewardPerVote * 100; // Base pool for 100 votes
            totalProposalsVoted++;
        }
        
        // Record vote
        uint256 userStake = stakeManager.getTotalStake(msg.sender);
        Vote memory userVote = Vote({
            voter: msg.sender,
            proposalId: proposalId,
            voteType: voteType,
            votingPower: votingPower,
            lockedStake: userStake,
            lockDuration: lockDuration,
            voteTime: block.timestamp,
            reason: reason,
            rewardClaimed: false
        });
        
        // Update proposal voting data
        proposalVoting.votes[msg.sender] = userVote;
        proposalVoting.voters.push(msg.sender);
        proposalVoting.totalVoters++;
        proposalVoting.totalVotingPower += votingPower;
        
        // Update vote counts
        if (voteType == VoteType.For) {
            proposalVoting.forVotes += votingPower;
        } else if (voteType == VoteType.Against) {
            proposalVoting.againstVotes += votingPower;
        } else {
            proposalVoting.abstainVotes += votingPower;
        }
        
        // Update user data
        hasVoted[msg.sender][proposalId] = true;
        userVotes[msg.sender].push(proposalId);
        totalVotesCast[msg.sender]++;
        totalVotesCastGlobal++;
        userVotingPower[msg.sender] = votingPower;
        
        // Update proposal manager
        proposalManager.updateVotingResults(
            proposalId,
            proposalVoting.forVotes,
            proposalVoting.againstVotes,
            proposalVoting.abstainVotes,
            proposalVoting.totalVotingPower
        );
        
        // Add governance XP
        if (address(reputationSystem) != address(0)) {
            reputationSystem.addGovernanceXP(msg.sender, 10); // 10 XP per vote
            reputationSystem.recordVote(msg.sender, proposalId, voteType == VoteType.For);
        }
        
        emit VoteCast(
            msg.sender,
            proposalId,
            voteType,
            votingPower,
            userStake,
            reason
        );
    }
    
    /**
     * @notice Calculate voting power for a user
     * @param user Address of the user
     * @param lockDuration Duration to lock stake (for bonus)
     * @return votingPower Total voting power
     */
    function calculateVotingPower(
        address user,
        uint256 lockDuration
    ) public view returns (uint256) {
        uint256 userStake = stakeManager.getTotalStake(user);
        if (userStake == 0) return 0;
        
        // Base voting power
        uint256 power = votingConfig.baseVotingPower;
        
        // Add stake-based power
        power += userStake * votingConfig.stakeMultiplier;
        
        // Add tier-based power
        uint256 userTier = passportNFT.getPassportTier(user);
        power += userTier * votingConfig.tierMultiplier;
        
        // Add validator bonus
        if (stakeManager.isValidValidator(user)) {
            power += votingConfig.validatorBonus;
        }
        
        // Add lock duration bonus
        if (lockDuration > 0) {
            uint256 lockDays = lockDuration / 1 days;
            uint256 lockBonus = (power * lockDays * votingConfig.lockBonusMultiplier) / 10000;
            power += lockBonus;
        }
        
        return power;
    }
    
    /**
     * @notice Get voting power for a user (external interface)
     * @param voter Address of the voter
     * @return votingPower Current voting power
     */
    function getVotingPower(address voter) external view returns (uint256) {
        return calculateVotingPower(voter, 0);
    }
    
    /**
     * @notice Finalize voting for a proposal and distribute rewards
     * @param proposalId ID of the proposal
     */
    function finalizeVoting(uint256 proposalId) external nonReentrant {
        ProposalVoting storage proposalVoting = proposalVotings[proposalId];
        if (proposalVoting.proposalId == 0) {
            revert ProposalNotFound(proposalId);
        }
        
        if (proposalVoting.finalized) {
            revert VotingAlreadyFinalized(proposalId);
        }
        
        // Check if proposal voting has ended
        uint256 proposalStatus = proposalManager.getProposalStatus(proposalId);
        if (proposalStatus == 1) { // Still active
            return;
        }
        
        // Finalize voting
        proposalVoting.finalized = true;
        
        // Distribute vote mining rewards
        _distributeVoteMiningRewards(proposalId);
        
        emit VotingFinalized(
            proposalId,
            proposalVoting.forVotes,
            proposalVoting.againstVotes,
            proposalVoting.abstainVotes,
            proposalVoting.totalVoters
        );
    }
    
    /**
     * @notice Internal function to distribute vote mining rewards
     */
    function _distributeVoteMiningRewards(uint256 proposalId) internal {
        ProposalVoting storage proposalVoting = proposalVotings[proposalId];
        
        if (proposalVoting.totalVoters == 0) return;
        
        uint256 totalRewardPool = proposalVoting.rewardPool;
        address[] memory voters = proposalVoting.voters;
        uint256[] memory rewards = new uint256[](voters.length);
        
        // Calculate individual rewards based on voting power, stake, and lock duration
        for (uint256 i = 0; i < voters.length; i++) {
            address voter = voters[i];
            Vote storage vote = proposalVoting.votes[voter];
            
            // Base reward proportional to voting power
            uint256 powerRatio = (vote.votingPower * 10000) / proposalVoting.totalVotingPower;
            uint256 baseReward = (totalRewardPool * powerRatio) / 10000;
            
            // Lock duration bonus
            uint256 lockBonus = 0;
            if (vote.lockDuration > 0) {
                uint256 lockDays = vote.lockDuration / 1 days;
                lockBonus = (baseReward * lockDays) / 365; // Up to 100% bonus for 1 year lock
            }
            
            // Time-based participation bonus (early voters get slight bonus)
            uint256 timeBonus = baseReward / 20; // 5% bonus for participation
            
            uint256 totalReward = baseReward + lockBonus + timeBonus;
            rewards[i] = totalReward;
            
            // Add to user's pending rewards
            pendingRewards[voter] += totalReward;
        }
        
        // Distribute through governance rewards contract if available
        if (address(governanceRewards) != address(0)) {
            governanceRewards.distributeVoteMiningRewards(proposalId, voters, rewards);
        }
        
        totalRewardsDistributed += totalRewardPool;
    }
    
    /**
     * @notice Claim pending vote mining rewards
     */
    function claimVotingRewards() external nonReentrant {
        uint256 rewards = pendingRewards[msg.sender];
        if (rewards == 0) return;
        
        pendingRewards[msg.sender] = 0;
        
        // Transfer through governance rewards contract
        if (address(governanceRewards) != address(0)) {
            // Governanace rewards contract handles the actual token transfer
            // This function just marks rewards as claimed
        }
        
        emit VoteMiningRewardsClaimed(msg.sender, rewards);
    }
    
    /**
     * @notice Get vote information for a user on a proposal
     */
    function getVote(
        uint256 proposalId,
        address voter
    ) external view returns (
        VoteType voteType,
        uint256 votingPower,
        uint256 lockedStake,
        uint256 lockDuration,
        uint256 voteTime,
        string memory reason,
        bool rewardClaimed
    ) {
        ProposalVoting storage proposalVoting = proposalVotings[proposalId];
        Vote storage vote = proposalVoting.votes[voter];
        
        return (
            vote.voteType,
            vote.votingPower,
            vote.lockedStake,
            vote.lockDuration,
            vote.voteTime,
            vote.reason,
            vote.rewardClaimed
        );
    }
    
    /**
     * @notice Get proposal voting summary
     */
    function getProposalVoting(uint256 proposalId) external view returns (
        uint256 forVotes,
        uint256 againstVotes,
        uint256 abstainVotes,
        uint256 totalVotingPower,
        uint256 totalVoters,
        bool finalized,
        uint256 rewardPool
    ) {
        ProposalVoting storage proposalVoting = proposalVotings[proposalId];
        
        return (
            proposalVoting.forVotes,
            proposalVoting.againstVotes,
            proposalVoting.abstainVotes,
            proposalVoting.totalVotingPower,
            proposalVoting.totalVoters,
            proposalVoting.finalized,
            proposalVoting.rewardPool
        );
    }
    
    /**
     * @notice Get all voters for a proposal
     */
    function getProposalVoters(uint256 proposalId) external view returns (address[] memory) {
        return proposalVotings[proposalId].voters;
    }
    
    /**
     * @notice Check if user has voted on a proposal
     */
    function userHasVoted(uint256 proposalId, address voter) external view returns (bool) {
        return hasVoted[voter][proposalId];
    }
    
    /**
     * @notice Get user's voting history
     */
    function getUserVotingHistory(address user) external view returns (
        uint256[] memory proposalIds,
        VoteType[] memory voteTypes,
        uint256[] memory votingPowers,
        uint256[] memory voteTimes
    ) {
        uint256[] memory userProposals = userVotes[user];
        
        proposalIds = new uint256[](userProposals.length);
        voteTypes = new VoteType[](userProposals.length);
        votingPowers = new uint256[](userProposals.length);
        voteTimes = new uint256[](userProposals.length);
        
        for (uint256 i = 0; i < userProposals.length; i++) {
            uint256 proposalId = userProposals[i];
            Vote storage vote = proposalVotings[proposalId].votes[user];
            
            proposalIds[i] = proposalId;
            voteTypes[i] = vote.voteType;
            votingPowers[i] = vote.votingPower;
            voteTimes[i] = vote.voteTime;
        }
    }
    
    /**
     * @notice Get user's voting statistics
     */
    function getUserVotingStats(address user) external view returns (
        uint256 totalVotes,
        uint256 forVotes,
        uint256 againstVotes,
        uint256 abstainVotes,
        uint256 currentVotingPower,
        uint256 _pendingRewards
    ) {
        uint256[] memory userProposals = userVotes[user];
        totalVotes = userProposals.length;
        
        // Count vote types
        for (uint256 i = 0; i < userProposals.length; i++) {
            uint256 proposalId = userProposals[i];
            Vote storage vote = proposalVotings[proposalId].votes[user];
            
            if (vote.voteType == VoteType.For) {
                forVotes++;
            } else if (vote.voteType == VoteType.Against) {
                againstVotes++;
            } else {
                abstainVotes++;
            }
        }
        
        currentVotingPower = calculateVotingPower(user, 0);
        _pendingRewards = pendingRewards[user];
    }
    
    /**
     * @notice Update voting configuration (admin only)
     */
    function updateVotingConfig(
        uint256 baseVotingPower,
        uint256 stakeMultiplier,
        uint256 tierMultiplier,
        uint256 validatorBonus,
        uint256 lockBonusMultiplier,
        uint256 maxLockDuration,
        uint256 minVotingPower
    ) external onlyRole(ADMIN_ROLE) {
        votingConfig.baseVotingPower = baseVotingPower;
        votingConfig.stakeMultiplier = stakeMultiplier;
        votingConfig.tierMultiplier = tierMultiplier;
        votingConfig.validatorBonus = validatorBonus;
        votingConfig.lockBonusMultiplier = lockBonusMultiplier;
        votingConfig.maxLockDuration = maxLockDuration;
        votingConfig.minVotingPower = minVotingPower;
        
        emit VotingConfigUpdated();
    }
    
    /**
     * @notice Update reward per vote (admin only)
     */
    function updateRewardPerVote(uint256 newRewardPerVote) external onlyRole(ADMIN_ROLE) {
        rewardPerVote = newRewardPerVote;
    }
    
    /**
     * @notice Set proposal reward pool (admin only)
     */
    function setProposalRewardPool(
        uint256 proposalId,
        uint256 rewardAmount
    ) external onlyRole(ADMIN_ROLE) {
        ProposalVoting storage proposalVoting = proposalVotings[proposalId];
        if (proposalVoting.proposalId == 0) {
            proposalVoting.proposalId = proposalId;
        }
        
        proposalVoting.rewardPool = rewardAmount;
        emit RewardPoolUpdated(proposalId, rewardAmount);
    }
    
    /**
     * @notice Batch finalize multiple proposals
     */
    function batchFinalizeVoting(uint256[] memory proposalIds) external {
        for (uint256 i = 0; i < proposalIds.length; i++) {
            try this.finalizeVoting(proposalIds[i]) {
                // Success
            } catch {
                // Continue with next proposal if one fails
            }
        }
    }
    
    /**
     * @notice Get voting leaderboard (top voters by total votes)
     */
    function getVotingLeaderboard(uint256 limit) external view returns (
        address[] memory voters,
        uint256[] memory voteCounts,
        uint256[] memory votingPowers
    ) {
        // Note: This is a simple implementation. In production, you'd want to maintain
        // a more efficient leaderboard structure
        voters = new address[](0);
        voteCounts = new uint256[](0);
        votingPowers = new uint256[](0);
        
        // This would require additional indexing for efficient implementation
    }
    
    /**
     * @notice Set governance rewards contract
     */
    function setGovernanceRewards(address _governanceRewards) external onlyRole(ADMIN_ROLE) {
        governanceRewards = IGovernanceRewards(_governanceRewards);
    }
    
    /**
     * @notice Set reputation system contract
     */
    function setReputationSystem(address _reputationSystem) external onlyRole(ADMIN_ROLE) {
        reputationSystem = IReputationSystem(_reputationSystem);
    }
    
    /**
     * @notice Emergency withdraw rewards (admin only)
     */
    function emergencyWithdrawRewards(
        address user,
        uint256 amount
    ) external onlyRole(ADMIN_ROLE) {
        if (amount <= pendingRewards[user]) {
            pendingRewards[user] -= amount;
        } else {
            pendingRewards[user] = 0;
        }
    }
    
    /**
     * @notice Get contract statistics
     */
    function getContractStats() external view returns (
        uint256 _totalProposalsVoted,
        uint256 _totalVotesCastGlobal,
        uint256 _totalRewardsDistributed,
        uint256 activeProposals
    ) {
        _totalProposalsVoted = totalProposalsVoted;
        _totalVotesCastGlobal = totalVotesCastGlobal;
        _totalRewardsDistributed = totalRewardsDistributed;
        
        // Count active proposals (this is expensive, consider caching)
        for (uint256 i = 1; i <= totalProposalsVoted; i++) {
            if (!proposalVotings[i].finalized) {
                activeProposals++;
            }
        }
    }
    
    /**
     * @notice Get voting configuration
     */
    function getVotingConfig() external view returns (
        uint256 baseVotingPower,
        uint256 stakeMultiplier,
        uint256 tierMultiplier,
        uint256 validatorBonus,
        uint256 lockBonusMultiplier,
        uint256 maxLockDuration,
        uint256 minVotingPower
    ) {
        VotingConfig memory config = votingConfig;
        return (
            config.baseVotingPower,
            config.stakeMultiplier,
            config.tierMultiplier,
            config.validatorBonus,
            config.lockBonusMultiplier,
            config.maxLockDuration,
            config.minVotingPower
        );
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