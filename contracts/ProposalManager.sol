// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "@openzeppelin/contracts-upgradeable/proxy/utils/Initializable.sol";
import "@openzeppelin/contracts-upgradeable/access/AccessControlUpgradeable.sol";
import "@openzeppelin/contracts-upgradeable/utils/PausableUpgradeable.sol";
import "@openzeppelin/contracts-upgradeable/utils/ReentrancyGuardUpgradeable.sol";
import "@openzeppelin/contracts-upgradeable/proxy/utils/UUPSUpgradeable.sol";
import "./interfaces/IStakeManager.sol";
import "./interfaces/IPassportNFT.sol";
import "./interfaces/ITreasuryManager.sol";

contract ProposalManager is 
    Initializable,
    AccessControlUpgradeable,
    PausableUpgradeable,
    ReentrancyGuardUpgradeable,
    UUPSUpgradeable
{
    bytes32 public constant ADMIN_ROLE = keccak256("ADMIN_ROLE");
    bytes32 public constant OPERATOR_ROLE = keccak256("OPERATOR_ROLE");
    bytes32 public constant DAO_ROLE = keccak256("DAO_ROLE");
    bytes32 public constant EXECUTOR_ROLE = keccak256("EXECUTOR_ROLE");
    bytes32 public constant UPGRADER_ROLE = keccak256("UPGRADER_ROLE");
    
    // Proposal types
    enum ProposalType {
        TreasuryAllocation,    // 0 - Allocate funds from treasury
        GrantDistribution,     // 1 - Distribute grants to projects
        EcosystemProgram,      // 2 - Launch ecosystem programs
        MarketingCampaign,     // 3 - Marketing and promotion campaigns
        Partnership,           // 4 - Strategic partnerships
        TokenListing,          // 5 - Exchange listings
        AirdropDistribution,   // 6 - Airdrop campaigns
        CommunityEvent,        // 7 - Community events and meetings
        ParameterUpdate,       // 8 - Update system parameters
        Emergency              // 9 - Emergency proposals
    }
    
    // Proposal status
    enum ProposalStatus {
        Pending,     // 0 - Just created, voting not started
        Active,      // 1 - Currently being voted on
        Succeeded,   // 2 - Passed the vote
        Failed,      // 3 - Failed the vote
        Executed,    // 4 - Successfully executed
        Expired,     // 5 - Voting period expired
        Cancelled    // 6 - Cancelled by admin or proposer
    }
    
    // Structs
    struct Proposal {
        uint256 id;
        address proposer;
        string title;
        string description;
        ProposalType proposalType;
        bytes executionData;
        uint256 createdAt;
        uint256 votingStartTime;
        uint256 votingEndTime;
        uint256 executionTime;
        ProposalStatus status;
        uint256 forVotes;
        uint256 againstVotes;
        uint256 abstainVotes;
        uint256 totalVotingPower;
        bool executed;
        string metadataURI;
    }
    
    struct ProposalConfig {
        uint256 minStakeToPropose;
        uint256 minPassportTier;
        uint256 votingDelay;      // Time before voting starts
        uint256 votingPeriod;     // Duration of voting
        uint256 executionDelay;   // Time after voting ends before execution
        uint256 quorumPercentage; // Required participation (basis points)
        uint256 thresholdPercentage; // Required approval (basis points)
    }
    
    struct TypeConfig {
        bool enabled;
        uint256 minStakeRequired;
        uint256 minTierRequired;
        uint256 customVotingPeriod;
        uint256 customQuorum;
        uint256 customThreshold;
        bool requiresExecution;
    }
    
    // State variables
    IStakeManager public stakeManager;
    IPassportNFT public passportNFT;
    ITreasuryManager public treasuryManager;
    
    mapping(uint256 => Proposal) public proposals;
    mapping(ProposalType => TypeConfig) public typeConfigs;
    mapping(address => uint256[]) public userProposals;
    mapping(address => mapping(uint256 => bool)) public hasVoted;
    mapping(uint256 => mapping(address => bool)) public proposalVotes;
    
    ProposalConfig public defaultConfig;
    uint256 public proposalCounter;
    uint256 public activeProposals;
    
    // Events
    event ProposalCreated(
        uint256 indexed proposalId,
        address indexed proposer,
        string title,
        ProposalType proposalType,
        uint256 votingStartTime,
        uint256 votingEndTime
    );
    event ProposalStatusChanged(uint256 indexed proposalId, ProposalStatus oldStatus, ProposalStatus newStatus);
    event ProposalExecuted(uint256 indexed proposalId, bool success, bytes returnData);
    event ProposalCancelled(uint256 indexed proposalId, address cancelledBy, string reason);
    event ConfigUpdated(string configType, uint256 oldValue, uint256 newValue);
    event TypeConfigUpdated(ProposalType proposalType, bool enabled);
    
    // Custom errors
    error InsufficientStake(uint256 required, uint256 provided);
    error InsufficientPassportTier(uint256 required, uint256 provided);
    error ProposalNotFound(uint256 proposalId);
    error ProposalNotActive(uint256 proposalId);
    error VotingPeriodEnded(uint256 proposalId);
    error VotingPeriodNotStarted(uint256 proposalId);
    error ProposalAlreadyExecuted(uint256 proposalId);
    error ExecutionDelayNotMet(uint256 proposalId, uint256 requiredTime);
    error ProposalExecutionFailed(uint256 proposalId);
    error ProposalTypeDisabled(ProposalType proposalType);
    error UnauthorizedCancellation(address caller);
    error InvalidProposalData();
    error QuorumNotReached(uint256 proposalId);
    error ThresholdNotMet(uint256 proposalId);
    
    /// @custom:oz-upgrades-unsafe-allow constructor
    constructor() {
        _disableInitializers();
    }
    
    function initialize(
        address admin,
        address _stakeManager,
        address _passportNFT
    ) public initializer {
        __AccessControl_init();
        __Pausable_init();
        __ReentrancyGuard_init();
        __UUPSUpgradeable_init();
        
        _grantRole(DEFAULT_ADMIN_ROLE, admin);
        _grantRole(ADMIN_ROLE, admin);
        _grantRole(EXECUTOR_ROLE, admin);
        _grantRole(UPGRADER_ROLE, admin);
        
        stakeManager = IStakeManager(_stakeManager);
        passportNFT = IPassportNFT(_passportNFT);
        
        // Initialize default configuration
        defaultConfig = ProposalConfig({
            minStakeToPropose: 1000 * 10**18,  // 1k tokens
            minPassportTier: 1,                 // Citizen tier
            votingDelay: 2 days,                // 2 days delay
            votingPeriod: 7 days,               // 7 days voting
            executionDelay: 1 days,             // 1 day execution delay
            quorumPercentage: 1000,             // 10% quorum (basis points)
            thresholdPercentage: 5100           // 51% approval (basis points)
        });
        
        _initializeTypeConfigs();
    }
    
    /**
     * @notice Initialize proposal type configurations
     */
    function _initializeTypeConfigs() internal {
        // Treasury Allocation - High stakes
        typeConfigs[ProposalType.TreasuryAllocation] = TypeConfig({
            enabled: true,
            minStakeRequired: 10000 * 10**18,   // 10k tokens
            minTierRequired: 2,                 // Sentinel tier
            customVotingPeriod: 10 days,
            customQuorum: 2000,                 // 20% quorum
            customThreshold: 6000,              // 60% approval
            requiresExecution: true
        });
        
        // Grant Distribution - Medium stakes
        typeConfigs[ProposalType.GrantDistribution] = TypeConfig({
            enabled: true,
            minStakeRequired: 5000 * 10**18,
            minTierRequired: 2,
            customVotingPeriod: 7 days,
            customQuorum: 1500,                 // 15% quorum
            customThreshold: 5500,              // 55% approval
            requiresExecution: true
        });
        
        // Ecosystem Program - Medium stakes
        typeConfigs[ProposalType.EcosystemProgram] = TypeConfig({
            enabled: true,
            minStakeRequired: 5000 * 10**18,
            minTierRequired: 1,
            customVotingPeriod: 7 days,
            customQuorum: 1000,                 // 10% quorum
            customThreshold: 5100,              // 51% approval
            requiresExecution: true
        });
        
        // Marketing Campaign - Low stakes
        typeConfigs[ProposalType.MarketingCampaign] = TypeConfig({
            enabled: true,
            minStakeRequired: 1000 * 10**18,
            minTierRequired: 1,
            customVotingPeriod: 5 days,
            customQuorum: 500,                  // 5% quorum
            customThreshold: 5100,              // 51% approval
            requiresExecution: true
        });
        
        // Community Event - Low stakes
        typeConfigs[ProposalType.CommunityEvent] = TypeConfig({
            enabled: true,
            minStakeRequired: 1000 * 10**18,
            minTierRequired: 1,
            customVotingPeriod: 3 days,
            customQuorum: 300,                  // 3% quorum
            customThreshold: 5100,              // 51% approval
            requiresExecution: false
        });
        
        // Emergency - Very high stakes, fast execution
        typeConfigs[ProposalType.Emergency] = TypeConfig({
            enabled: true,
            minStakeRequired: 50000 * 10**18,   // 50k tokens
            minTierRequired: 3,                 // Celestial Founder only
            customVotingPeriod: 1 days,         // Fast voting
            customQuorum: 3000,                 // 30% quorum
            customThreshold: 7500,              // 75% approval
            requiresExecution: true
        });
    }
    
    /**
     * @notice Create a new proposal
     * @param title Proposal title
     * @param description Proposal description
     * @param proposalType Type of proposal
     * @param executionData Data for execution (if applicable)
     * @return proposalId ID of the created proposal
     */
    function createProposal(
        string memory title,
        string memory description,
        uint256 proposalType,
        bytes memory executionData
    ) external whenNotPaused nonReentrant returns (uint256) {
        ProposalType pType = ProposalType(proposalType);
        TypeConfig storage typeConfig = typeConfigs[pType];
        
        if (!typeConfig.enabled) {
            revert ProposalTypeDisabled(pType);
        }
        
        // Check proposer requirements
        uint256 userStake = stakeManager.getTotalStake(msg.sender);
        uint256 requiredStake = typeConfig.minStakeRequired > 0 ? 
            typeConfig.minStakeRequired : defaultConfig.minStakeToPropose;
        
        if (userStake < requiredStake) {
            revert InsufficientStake(requiredStake, userStake);
        }
        
        uint256 userTier = passportNFT.getPassportTier(msg.sender);
        uint256 requiredTier = typeConfig.minTierRequired > 0 ? 
            typeConfig.minTierRequired : defaultConfig.minPassportTier;
        
        if (userTier < requiredTier) {
            revert InsufficientPassportTier(requiredTier, userTier);
        }
        
        if (!passportNFT.hasActivePassport(msg.sender)) {
            revert InsufficientPassportTier(1, 0);
        }
        
        // Create proposal
        uint256 proposalId = ++proposalCounter;
        
        uint256 votingStart = block.timestamp + defaultConfig.votingDelay;
        uint256 votingPeriod = typeConfig.customVotingPeriod > 0 ? 
            typeConfig.customVotingPeriod : defaultConfig.votingPeriod;
        uint256 votingEnd = votingStart + votingPeriod;
        
        proposals[proposalId] = Proposal({
            id: proposalId,
            proposer: msg.sender,
            title: title,
            description: description,
            proposalType: pType,
            executionData: executionData,
            createdAt: block.timestamp,
            votingStartTime: votingStart,
            votingEndTime: votingEnd,
            executionTime: 0,
            status: ProposalStatus.Pending,
            forVotes: 0,
            againstVotes: 0,
            abstainVotes: 0,
            totalVotingPower: 0,
            executed: false,
            metadataURI: ""
        });
        
        userProposals[msg.sender].push(proposalId);
        activeProposals++;
        
        emit ProposalCreated(
            proposalId,
            msg.sender,
            title,
            pType,
            votingStart,
            votingEnd
        );
        
        return proposalId;
    }
    
    /**
     * @notice Start voting period for a proposal (called automatically or by admin)
     * @param proposalId ID of the proposal
     */
    function startVoting(uint256 proposalId) external {
        Proposal storage proposal = proposals[proposalId];
        if (proposal.id == 0) {
            revert ProposalNotFound(proposalId);
        }
        
        if (proposal.status != ProposalStatus.Pending) {
            return; // Already started or finished
        }
        
        if (block.timestamp >= proposal.votingStartTime) {
            proposal.status = ProposalStatus.Active;
            emit ProposalStatusChanged(proposalId, ProposalStatus.Pending, ProposalStatus.Active);
        }
    }
    
    /**
     * @notice End voting for a proposal and determine outcome
     * @param proposalId ID of the proposal
     */
    function endVoting(uint256 proposalId) external {
        Proposal storage proposal = proposals[proposalId];
        if (proposal.id == 0) {
            revert ProposalNotFound(proposalId);
        }
        
        if (proposal.status != ProposalStatus.Active) {
            return;
        }
        
        if (block.timestamp < proposal.votingEndTime) {
            return; // Voting period not ended
        }
        
        // Calculate results
        TypeConfig storage typeConfig = typeConfigs[proposal.proposalType];
        uint256 quorum = typeConfig.customQuorum > 0 ? typeConfig.customQuorum : defaultConfig.quorumPercentage;
        uint256 threshold = typeConfig.customThreshold > 0 ? typeConfig.customThreshold : defaultConfig.thresholdPercentage;
        
        // Check quorum (participation requirement)
        uint256 totalVotes = proposal.forVotes + proposal.againstVotes + proposal.abstainVotes;
        bool quorumReached = (totalVotes * 10000) >= (proposal.totalVotingPower * quorum);
        
        // Check threshold (approval requirement)
        bool thresholdMet = false;
        if (totalVotes > 0) {
            thresholdMet = (proposal.forVotes * 10000) >= (totalVotes * threshold);
        }
        
        ProposalStatus newStatus;
        if (quorumReached && thresholdMet) {
            newStatus = ProposalStatus.Succeeded;
            proposal.executionTime = block.timestamp + defaultConfig.executionDelay;
        } else {
            newStatus = ProposalStatus.Failed;
            activeProposals--;
        }
        
        proposal.status = newStatus;
        emit ProposalStatusChanged(proposalId, ProposalStatus.Active, newStatus);
    }
    
    /**
     * @notice Execute a successful proposal
     * @param proposalId ID of the proposal to execute
     */
    function executeProposal(uint256 proposalId) external nonReentrant {
        Proposal storage proposal = proposals[proposalId];
        if (proposal.id == 0) {
            revert ProposalNotFound(proposalId);
        }
        
        if (proposal.status != ProposalStatus.Succeeded) {
            revert ProposalNotActive(proposalId);
        }
        
        if (proposal.executed) {
            revert ProposalAlreadyExecuted(proposalId);
        }
        
        if (block.timestamp < proposal.executionTime) {
            revert ExecutionDelayNotMet(proposalId, proposal.executionTime);
        }
        
        // Check if execution is required for this proposal type
        TypeConfig storage typeConfig = typeConfigs[proposal.proposalType];
        if (!typeConfig.requiresExecution) {
            proposal.executed = true;
            proposal.status = ProposalStatus.Executed;
            activeProposals--;
            emit ProposalStatusChanged(proposalId, ProposalStatus.Succeeded, ProposalStatus.Executed);
            return;
        }
        
        // Execute the proposal
        bool success = false;
        bytes memory returnData;
        
        if (proposal.proposalType == ProposalType.TreasuryAllocation || 
            proposal.proposalType == ProposalType.GrantDistribution) {
            // Decode treasury execution data
            (address recipient, uint256 amount, string memory reason) = 
                abi.decode(proposal.executionData, (address, uint256, string));
            
            try treasuryManager.executePayment(recipient, amount, reason) {
                success = true;
            } catch Error(string memory err) {
                returnData = bytes(err);
            } catch {
                returnData = bytes("Treasury execution failed");
            }
        } else {
            // For other proposal types, mark as executed (implementation depends on specific needs)
            success = true;
        }
        
        proposal.executed = true;
        if (success) {
            proposal.status = ProposalStatus.Executed;
        } else {
            proposal.status = ProposalStatus.Failed;
        }
        
        activeProposals--;
        
        emit ProposalExecuted(proposalId, success, returnData);
        emit ProposalStatusChanged(proposalId, ProposalStatus.Succeeded, proposal.status);
    }
    
    /**
     * @notice Cancel a proposal (only proposer or admin)
     * @param proposalId ID of the proposal
     * @param reason Reason for cancellation
     */
    function cancelProposal(
        uint256 proposalId,
        string memory reason
    ) external {
        Proposal storage proposal = proposals[proposalId];
        if (proposal.id == 0) {
            revert ProposalNotFound(proposalId);
        }
        
        if (msg.sender != proposal.proposer && !hasRole(ADMIN_ROLE, msg.sender)) {
            revert UnauthorizedCancellation(msg.sender);
        }
        
        if (proposal.status == ProposalStatus.Executed || 
            proposal.status == ProposalStatus.Cancelled) {
            return;
        }
        
        ProposalStatus oldStatus = proposal.status;
        proposal.status = ProposalStatus.Cancelled;
        
        if (oldStatus == ProposalStatus.Active || oldStatus == ProposalStatus.Pending) {
            activeProposals--;
        }
        
        emit ProposalCancelled(proposalId, msg.sender, reason);
        emit ProposalStatusChanged(proposalId, oldStatus, ProposalStatus.Cancelled);
    }
    
    /**
     * @notice Update voting power for a proposal (called by VotingSystem)
     * @param proposalId ID of the proposal
     * @param forVotes Votes in favor
     * @param againstVotes Votes against
     * @param abstainVotes Abstain votes
     * @param totalPower Total voting power
     */
    function updateVotingResults(
        uint256 proposalId,
        uint256 forVotes,
        uint256 againstVotes,
        uint256 abstainVotes,
        uint256 totalPower
    ) external onlyRole(DAO_ROLE) {
        Proposal storage proposal = proposals[proposalId];
        if (proposal.id == 0) {
            revert ProposalNotFound(proposalId);
        }
        
        proposal.forVotes = forVotes;
        proposal.againstVotes = againstVotes;
        proposal.abstainVotes = abstainVotes;
        proposal.totalVotingPower = totalPower;
    }
    
    /**
     * @notice Get proposal details
     * @param proposalId ID of the proposal
     */
    function getProposal(uint256 proposalId) external view returns (
        address proposer,
        string memory title,
        string memory description,
        ProposalType proposalType,
        uint256 createdAt,
        uint256 votingStartTime,
        uint256 votingEndTime,
        ProposalStatus status,
        uint256 forVotes,
        uint256 againstVotes,
        uint256 abstainVotes,
        bool executed
    ) {
        Proposal storage proposal = proposals[proposalId];
        if (proposal.id == 0) {
            revert ProposalNotFound(proposalId);
        }
        
        return (
            proposal.proposer,
            proposal.title,
            proposal.description,
            proposal.proposalType,
            proposal.createdAt,
            proposal.votingStartTime,
            proposal.votingEndTime,
            proposal.status,
            proposal.forVotes,
            proposal.againstVotes,
            proposal.abstainVotes,
            proposal.executed
        );
    }
    
    /**
     * @notice Get proposal status
     * @param proposalId ID of the proposal
     */
    function getProposalStatus(uint256 proposalId) external view returns (uint256) {
        Proposal storage proposal = proposals[proposalId];
        if (proposal.id == 0) {
            revert ProposalNotFound(proposalId);
        }
        
        // Auto-update status if needed
        if (proposal.status == ProposalStatus.Pending && block.timestamp >= proposal.votingStartTime) {
            return uint256(ProposalStatus.Active);
        }
        
        if (proposal.status == ProposalStatus.Active && block.timestamp >= proposal.votingEndTime) {
            return uint256(ProposalStatus.Succeeded); // This would need proper calculation
        }
        
        return uint256(proposal.status);
    }
    
    /**
     * @notice Get proposals by user
     * @param user Address of the user
     */
    function getUserProposals(address user) external view returns (uint256[] memory) {
        return userProposals[user];
    }
    
    /**
     * @notice Get active proposals (paginated)
     * @param offset Starting index
     * @param limit Maximum number of results
     */
    function getActiveProposals(
        uint256 offset,
        uint256 limit
    ) external view returns (
        uint256[] memory proposalIds,
        ProposalStatus[] memory statuses,
        string[] memory titles
    ) {
        uint256 activeCount = 0;
        uint256 totalChecked = 0;
        
        // Count active proposals within range
        for (uint256 i = 1; i <= proposalCounter && activeCount < limit; i++) {
            if (totalChecked < offset) {
                totalChecked++;
                continue;
            }
            
            if (proposals[i].status == ProposalStatus.Active || 
                proposals[i].status == ProposalStatus.Pending) {
                activeCount++;
            }
            totalChecked++;
        }
        
        // Build result arrays
        proposalIds = new uint256[](activeCount);
        statuses = new ProposalStatus[](activeCount);
        titles = new string[](activeCount);
        
        uint256 index = 0;
        totalChecked = 0;
        
        for (uint256 i = 1; i <= proposalCounter && index < activeCount; i++) {
            if (totalChecked < offset) {
                totalChecked++;
                continue;
            }
            
            if (proposals[i].status == ProposalStatus.Active || 
                proposals[i].status == ProposalStatus.Pending) {
                proposalIds[index] = i;
                statuses[index] = proposals[i].status;
                titles[index] = proposals[i].title;
                index++;
            }
            totalChecked++;
        }
    }
    
    /**
     * @notice Update default configuration (admin only)
     */
    function updateDefaultConfig(
        uint256 minStakeToPropose,
        uint256 minPassportTier,
        uint256 votingDelay,
        uint256 votingPeriod,
        uint256 executionDelay,
        uint256 quorumPercentage,
        uint256 thresholdPercentage
    ) external onlyRole(ADMIN_ROLE) {
        defaultConfig.minStakeToPropose = minStakeToPropose;
        defaultConfig.minPassportTier = minPassportTier;
        defaultConfig.votingDelay = votingDelay;
        defaultConfig.votingPeriod = votingPeriod;
        defaultConfig.executionDelay = executionDelay;
        defaultConfig.quorumPercentage = quorumPercentage;
        defaultConfig.thresholdPercentage = thresholdPercentage;
        
        emit ConfigUpdated("defaultConfig", 0, block.timestamp);
    }
    
    /**
     * @notice Update proposal type configuration (admin only)
     */
    function updateTypeConfig(
        ProposalType proposalType,
        bool enabled,
        uint256 minStakeRequired,
        uint256 minTierRequired,
        uint256 customVotingPeriod,
        uint256 customQuorum,
        uint256 customThreshold,
        bool requiresExecution
    ) external onlyRole(ADMIN_ROLE) {
        TypeConfig storage config = typeConfigs[proposalType];
        config.enabled = enabled;
        config.minStakeRequired = minStakeRequired;
        config.minTierRequired = minTierRequired;
        config.customVotingPeriod = customVotingPeriod;
        config.customQuorum = customQuorum;
        config.customThreshold = customThreshold;
        config.requiresExecution = requiresExecution;
        
        emit TypeConfigUpdated(proposalType, enabled);
    }
    
    /**
     * @notice Set treasury manager contract
     */
    function setTreasuryManager(address _treasuryManager) external onlyRole(ADMIN_ROLE) {
        treasuryManager = ITreasuryManager(_treasuryManager);
    }
    
    /**
     * @notice Batch update proposal statuses (for automation)
     */
    function batchUpdateProposalStatuses(uint256[] memory proposalIds) external {
        for (uint256 i = 0; i < proposalIds.length; i++) {
            uint256 proposalId = proposalIds[i];
            Proposal storage proposal = proposals[proposalId];
            
            if (proposal.id == 0) continue;
            
            // Start voting if ready
            if (proposal.status == ProposalStatus.Pending && 
                block.timestamp >= proposal.votingStartTime) {
                proposal.status = ProposalStatus.Active;
                emit ProposalStatusChanged(proposalId, ProposalStatus.Pending, ProposalStatus.Active);
            }
            
            // End voting if time expired
            if (proposal.status == ProposalStatus.Active && 
                block.timestamp >= proposal.votingEndTime) {
                this.endVoting(proposalId);
            }
        }
    }
    
    /**
     * @notice Get contract statistics
     */
    function getContractStats() external view returns (
        uint256 totalProposals,
        uint256 _activeProposals,
        uint256 executedProposals,
        uint256 failedProposals
    ) {
        totalProposals = proposalCounter;
        _activeProposals = activeProposals;
        
        // Count executed and failed (this is expensive, consider caching)
        for (uint256 i = 1; i <= proposalCounter; i++) {
            if (proposals[i].status == ProposalStatus.Executed) {
                executedProposals++;
            } else if (proposals[i].status == ProposalStatus.Failed) {
                failedProposals++;
            }
        }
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