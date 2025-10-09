// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "@openzeppelin/contracts-upgradeable/proxy/utils/Initializable.sol";
import "@openzeppelin/contracts-upgradeable/access/AccessControlUpgradeable.sol";
import "@openzeppelin/contracts-upgradeable/utils/PausableUpgradeable.sol";
import "@openzeppelin/contracts-upgradeable/utils/ReentrancyGuardUpgradeable.sol";
import "@openzeppelin/contracts-upgradeable/proxy/utils/UUPSUpgradeable.sol";
import "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import "./interfaces/IProposalManager.sol";
import "./interfaces/IRewardDistributor.sol";
import "./interfaces/IGovernanceRewards.sol";

/**
 * @title TreasuryManager
 * @notice Enhanced treasury management with streams, escrow, and advanced budgeting
 * @dev Refactored version - removed duplications, fixed struct inconsistencies
 */
contract TreasuryManager is
    Initializable,
    AccessControlUpgradeable,
    PausableUpgradeable,
    ReentrancyGuardUpgradeable,
    UUPSUpgradeable
{
    using SafeERC20 for IERC20;

    // ============ Constants & Roles ============

    bytes32 public constant ADMIN_ROLE = keccak256("ADMIN_ROLE");
    bytes32 public constant TREASURER_ROLE = keccak256("TREASURER_ROLE");
    bytes32 public constant OPERATOR_ROLE = keccak256("OPERATOR_ROLE");
    bytes32 public constant PROPOSAL_EXECUTOR_ROLE = keccak256("PROPOSAL_EXECUTOR_ROLE");
    bytes32 public constant STREAM_MANAGER_ROLE = keccak256("STREAM_MANAGER_ROLE");
    bytes32 public constant UPGRADER_ROLE = keccak256("UPGRADER_ROLE");

    uint256 private constant BASIS_POINTS = 10000;
    uint256 private constant MAX_BATCH_SIZE = 200;

    // ============ Enums ============

    enum AllocationCategory {
        Grants,           // 0
        Marketing,        // 1
        Development,      // 2
        Operations,       // 3
        Rewards,          // 4
        Emergency,        // 5
        Partnerships,     // 6
        Events,           // 7
        Listings,         // 8
        Reserve           // 9
    }

    enum PaymentStatus {
        Pending,          // 0
        Approved,         // 1
        Executed,         // 2
        Rejected,         // 3
        Cancelled,        // 4
        Failed            // 5
    }

    enum StreamStatus {
        Active,           // 0
        Paused,           // 1
        Completed,        // 2
        Cancelled         // 3
    }

    enum EscrowStatus {
        Active,           // 0
        Released,         // 1
        Disputed,         // 2
        Cancelled         // 3
    }

    // ============ Structs ============

    struct TreasuryAllocation {
        AllocationCategory category;
        uint256 totalAllocated;
        uint256 totalSpent;
        uint256 remainingBudget;
        uint256 monthlyLimit;
        uint256 lastResetTime;
        uint256 quarterlyLimit;
        uint256 lastQuarterlyReset;
        bool isActive;
        address[] authorizedSpenders;
    }

    struct PaymentRequest {
        uint256 requestId;
        address recipient;
        address token;
        uint256 amount;
        AllocationCategory category;
        uint256 proposalId;
        string description;
        string justification;
        PaymentStatus status;
        uint256 createdAt;
        uint256 approvedAt;
        uint256 executedAt;
        address[] approvers;
        address[] rejectors;
        bytes executionData;
        bool requiresMultisig;
        uint256 deadline;
        uint256 priority;
        bytes32 referenceHash;
    }

    struct PaymentStream {
        uint256 streamId;
        address recipient;
        address token;
        uint256 totalAmount;
        uint256 claimedAmount;
        uint256 startTime;
        uint256 endTime;
        uint256 lastClaimTime;
        StreamStatus status;
        AllocationCategory category;
        string purpose;
        address creator;
        uint256 cliffPeriod;
    }

    struct EscrowPayment {
        uint256 escrowId;
        address recipient;
        address token;
        uint256 totalAmount;
        uint256 releasedAmount;
        EscrowStatus status;
        bytes32[] milestoneHashes;
        mapping(bytes32 => bool) milestonesCompleted;
        mapping(bytes32 => uint256) milestoneAmounts;
        address arbitrator;
        uint256 createdAt;
        uint256 disputeDeadline;
        string description;
    }

    struct MultiSigConfig {
        uint256 requiredSignatures;
        uint256 totalSigners;
        address[] signers;
        mapping(address => bool) isSigner;
        uint256 largePaymentThreshold;
        uint256 emergencyThreshold;
        uint256 proposalExecutionThreshold;
    }

    struct BudgetLimits {
        uint256 dailyLimit;
        uint256 weeklyLimit;
        uint256 monthlyLimit;
        uint256 yearlyLimit;
        uint256 lastDaySpent;
        uint256 lastWeekSpent;
        uint256 lastMonthSpent;
        uint256 lastYearSpent;
        uint256 lastDayReset;
        uint256 lastWeekReset;
        uint256 lastMonthReset;
        uint256 lastYearReset;
    }

    struct TokenBalance {
        address token;
        uint256 balance;
        uint256 reserved;
        uint256 streamed;
        uint256 escrowed;
        uint256 allocated;
        bool isSupported;
        uint8 decimals;
        string symbol;
        uint256 lastUpdated;
        uint256 chainId;
    }

    struct TreasuryMetrics {
        uint256 totalAssets;
        uint256 totalLiabilities;
        uint256 liquidityRatio;
        uint256 burnRate;
        uint256 runway;
        uint256 diversificationIndex;
        uint256 lastUpdated;
    }

    // ============ State Variables ============

    IProposalManager public proposalManager;
    IGovernanceRewards public governanceRewards;
    IRewardDistributor public rewardDistributor;

    mapping(AllocationCategory => TreasuryAllocation) public allocations;
    mapping(uint256 => PaymentRequest) public paymentRequests;
    mapping(address => TokenBalance) public tokenBalances;
    mapping(address => BudgetLimits) public tokenBudgetLimits;
    mapping(uint256 => mapping(address => bool)) public paymentApprovals;
    mapping(address => bool) public supportedTokens;
    mapping(address => uint256[]) public userPaymentHistory;
    mapping(uint256 => PaymentStream) public paymentStreams;
    mapping(uint256 => EscrowPayment) public escrowPayments;
    mapping(uint256 => uint256[]) public proposalPayments;
    mapping(address => uint256[]) public userStreams;
    mapping(address => uint256[]) public userEscrows;

    MultiSigConfig public multisigConfig;
    TreasuryMetrics public treasuryMetrics;

    uint256 public nextRequestId;
    uint256 public nextStreamId;
    uint256 public nextEscrowId;
    uint256 public totalPaymentsExecuted;
    uint256 public totalAmountDistributed;
    uint256 public totalStreamsCreated;
    uint256 public totalEscrowsCreated;

    address[] public supportedTokenList;
    address public primaryToken;

    bool public emergencyMode;
    uint256 public emergencyModeActivatedAt;
    uint256 public constant EMERGENCY_MODE_DURATION = 7 days;

    uint256 public maxPaymentDelay;
    uint256 public defaultStreamCliff;
    uint256 public escrowDisputePeriod;

    // ============ Events ============

    event PaymentRequested(
        uint256 indexed requestId,
        address indexed recipient,
        address indexed token,
        uint256 amount,
        AllocationCategory category,
        uint256 proposalId,
        string description
    );
    event PaymentApproved(uint256 indexed requestId, address indexed approver, uint256 timestamp);
    event PaymentRejected(uint256 indexed requestId, address indexed rejector, string reason);
    event PaymentExecuted(
        uint256 indexed requestId,
        address indexed recipient,
        address indexed token,
        uint256 amount,
        AllocationCategory category,
        bool success
    );
    event StreamCreated(
        uint256 indexed streamId,
        address indexed recipient,
        address indexed token,
        uint256 totalAmount,
        uint256 duration,
        AllocationCategory category
    );
    event StreamClaimed(
        uint256 indexed streamId,
        address indexed recipient,
        uint256 amount,
        uint256 timestamp
    );
    event StreamStatusChanged(
        uint256 indexed streamId,
        StreamStatus oldStatus,
        StreamStatus newStatus
    );
    event EscrowCreated(
        uint256 indexed escrowId,
        address indexed recipient,
        address indexed token,
        uint256 totalAmount,
        uint256 milestoneCount
    );
    event EscrowMilestoneCompleted(
        uint256 indexed escrowId,
        bytes32 indexed milestoneHash,
        uint256 amount
    );
    event AllocationUpdated(
        AllocationCategory indexed category,
        uint256 oldAllocation,
        uint256 newAllocation,
        uint256 timestamp
    );
    event TokenAdded(address indexed token, string symbol, uint8 decimals, uint256 chainId);
    event TokenRemoved(address indexed token, uint256 timestamp);
    event MultiSigConfigUpdated(uint256 requiredSignatures, uint256 totalSigners, uint256 timestamp);
    event EmergencyModeActivated(address indexed activator, string reason, uint256 timestamp);
    event EmergencyModeDeactivated(address indexed deactivator, uint256 timestamp);
    event TreasuryMetricsUpdated(
        uint256 totalAssets,
        uint256 liquidityRatio,
        uint256 burnRate,
        uint256 runway,
        uint256 timestamp
    );
    event ProposalExecuted(
        uint256 indexed proposalId,
        uint256 indexed paymentRequestId,
        address indexed recipient,
        uint256 amount
    );

    // ============ Errors ============

    error InsufficientFunds(address token, uint256 requested, uint256 available);
    error InsufficientApprovals(uint256 required, uint256 received);
    error PaymentAlreadyProcessed(uint256 requestId);
    error PaymentNotFound(uint256 requestId);
    error InvalidCategory(uint256 category);
    error BudgetExceeded(AllocationCategory category, uint256 requested, uint256 available);
    error TokenNotSupported(address token);
    error UnauthorizedSigner(address signer);
    error InvalidMultiSigConfig();
    error EmergencyModeActive();
    error PaymentTooLarge(uint256 amount, uint256 threshold);
    error BudgetLimitExceeded(string limitType, uint256 amount, uint256 limit);
    error StreamNotFound(uint256 streamId);
    error StreamNotActive(uint256 streamId);
    error NothingToClaim(uint256 streamId);
    error EscrowNotFound(uint256 escrowId);
    error MilestoneAlreadyCompleted(bytes32 milestoneHash);
    error MilestoneNotFound(bytes32 milestoneHash);
    error ProposalNotExecutable(uint256 proposalId);
    error PaymentDeadlineExpired(uint256 requestId, uint256 deadline);
    error InvalidExecutionData(string reason);

    // ============ Modifiers ============

    modifier notInEmergencyMode() {
        if (emergencyMode) revert EmergencyModeActive();
        _;
    }

    modifier validCategory(AllocationCategory category) {
        if (uint256(category) > uint256(AllocationCategory.Reserve)) {
            revert InvalidCategory(uint256(category));
        }
        _;
    }

    /// @custom:oz-upgrades-unsafe-allow constructor
    constructor() {
        _disableInitializers();
    }

    // ============ Initialization ============

    function initialize(
        address admin,
        address _primaryToken,
        address _proposalManager,
        address[] memory _initialSigners,
        uint256 _requiredSignatures
    ) public initializer {
        __AccessControl_init();
        __Pausable_init();
        __ReentrancyGuard_init();
        __UUPSUpgradeable_init();

        _grantRole(DEFAULT_ADMIN_ROLE, admin);
        _grantRole(ADMIN_ROLE, admin);
        _grantRole(TREASURER_ROLE, admin);
        _grantRole(STREAM_MANAGER_ROLE, admin);
        _grantRole(UPGRADER_ROLE, admin);

        primaryToken = _primaryToken;
        proposalManager = IProposalManager(_proposalManager);

        nextRequestId = 1;
        nextStreamId = 1;
        nextEscrowId = 1;

        maxPaymentDelay = 7 days;
        defaultStreamCliff = 30 days;
        escrowDisputePeriod = 14 days;

        _setupMultiSig(_initialSigners, _requiredSignatures);
        _addSupportedToken(_primaryToken, "MAIN", 18, block.chainid);
        _initializeAllocations();
        _initializeBudgetLimits();
        _updateTreasuryMetrics();
    }

    function _setupMultiSig(address[] memory signers, uint256 requiredSigs) internal {
        if (requiredSigs == 0 || requiredSigs > signers.length) {
            revert InvalidMultiSigConfig();
        }

        multisigConfig.requiredSignatures = requiredSigs;
        multisigConfig.totalSigners = signers.length;
        multisigConfig.largePaymentThreshold = 10000 * 10**18;
        multisigConfig.emergencyThreshold = 100000 * 10**18;
        multisigConfig.proposalExecutionThreshold = 50000 * 10**18;

        // Clear existing signers
        for (uint256 i = 0; i < multisigConfig.signers.length;) {
            multisigConfig.isSigner[multisigConfig.signers[i]] = false;
            unchecked { ++i; }
        }
        delete multisigConfig.signers;

        // Add new signers
        for (uint256 i = 0; i < signers.length;) {
            multisigConfig.signers.push(signers[i]);
            multisigConfig.isSigner[signers[i]] = true;
            _grantRole(TREASURER_ROLE, signers[i]);
            unchecked { ++i; }
        }

        emit MultiSigConfigUpdated(requiredSigs, signers.length, block.timestamp);
    }

    function _initializeAllocations() internal {
        allocations[AllocationCategory.Grants] = TreasuryAllocation({
            category: AllocationCategory.Grants,
            totalAllocated: 2000000 * 10**18,
            totalSpent: 0,
            remainingBudget: 2000000 * 10**18,
            monthlyLimit: 100000 * 10**18,
            lastResetTime: block.timestamp,
            quarterlyLimit: 300000 * 10**18,
            lastQuarterlyReset: block.timestamp,
            isActive: true,
            authorizedSpenders: new address[](0)
        });

        allocations[AllocationCategory.Development] = TreasuryAllocation({
            category: AllocationCategory.Development,
            totalAllocated: 3000000 * 10**18,
            totalSpent: 0,
            remainingBudget: 3000000 * 10**18,
            monthlyLimit: 200000 * 10**18,
            lastResetTime: block.timestamp,
            quarterlyLimit: 600000 * 10**18,
            lastQuarterlyReset: block.timestamp,
            isActive: true,
            authorizedSpenders: new address[](0)
        });

        allocations[AllocationCategory.Rewards] = TreasuryAllocation({
            category: AllocationCategory.Rewards,
            totalAllocated: 5000000 * 10**18,
            totalSpent: 0,
            remainingBudget: 5000000 * 10**18,
            monthlyLimit: 300000 * 10**18,
            lastResetTime: block.timestamp,
            quarterlyLimit: 900000 * 10**18,
            lastQuarterlyReset: block.timestamp,
            isActive: true,
            authorizedSpenders: new address[](0)
        });

        allocations[AllocationCategory.Marketing] = TreasuryAllocation({
            category: AllocationCategory.Marketing,
            totalAllocated: 1000000 * 10**18,
            totalSpent: 0,
            remainingBudget: 1000000 * 10**18,
            monthlyLimit: 50000 * 10**18,
            lastResetTime: block.timestamp,
            quarterlyLimit: 150000 * 10**18,
            lastQuarterlyReset: block.timestamp,
            isActive: true,
            authorizedSpenders: new address[](0)
        });

        allocations[AllocationCategory.Emergency] = TreasuryAllocation({
            category: AllocationCategory.Emergency,
            totalAllocated: 1000000 * 10**18,
            totalSpent: 0,
            remainingBudget: 1000000 * 10**18,
            monthlyLimit: 500000 * 10**18,
            lastResetTime: block.timestamp,
            quarterlyLimit: 1000000 * 10**18,
            lastQuarterlyReset: block.timestamp,
            isActive: true,
            authorizedSpenders: new address[](0)
        });
    }

    function _addSupportedToken(
        address token,
        string memory symbol,
        uint8 decimals,
        uint256 chainId
    ) internal {
        if (!supportedTokens[token]) {
            supportedTokens[token] = true;
            supportedTokenList.push(token);

            tokenBalances[token] = TokenBalance({
                token: token,
                balance: 0,
                reserved: 0,
                streamed: 0,
                escrowed: 0,
                allocated: 0,
                isSupported: true,
                decimals: decimals,
                symbol: symbol,
                lastUpdated: block.timestamp,
                chainId: chainId
            });

            emit TokenAdded(token, symbol, decimals, chainId);
        }
    }

    function _initializeBudgetLimits() internal {
        tokenBudgetLimits[primaryToken] = BudgetLimits({
            dailyLimit: 50000 * 10**18,
            weeklyLimit: 200000 * 10**18,
            monthlyLimit: 500000 * 10**18,
            yearlyLimit: 5000000 * 10**18,
            lastDaySpent: 0,
            lastWeekSpent: 0,
            lastMonthSpent: 0,
            lastYearSpent: 0,
            lastDayReset: block.timestamp,
            lastWeekReset: block.timestamp,
            lastMonthReset: block.timestamp,
            lastYearReset: block.timestamp
        });
    }

    // ============ Core Payment Functions ============

    function requestPayment(
        address recipient,
        address token,
        uint256 amount,
        AllocationCategory category,
        uint256 proposalId,
        string memory description,
        string memory justification
    ) external onlyRole(PROPOSAL_EXECUTOR_ROLE) whenNotPaused nonReentrant validCategory(category) returns (uint256) {
        if (emergencyMode && category != AllocationCategory.Emergency) {
            revert EmergencyModeActive();
        }

        if (!supportedTokens[token]) {
            revert TokenNotSupported(token);
        }

        _checkBudgetLimits(token, amount);

        TreasuryAllocation storage allocation = allocations[category];
        if (!allocation.isActive) {
            revert InvalidCategory(uint256(category));
        }

        if (block.timestamp >= allocation.lastResetTime + 30 days) {
            allocation.lastResetTime = block.timestamp;
        }

        if (amount > allocation.remainingBudget) {
            revert BudgetExceeded(category, amount, allocation.remainingBudget);
        }

        TokenBalance storage tokenBalance = tokenBalances[token];
        uint256 availableBalance = tokenBalance.balance - tokenBalance.reserved - tokenBalance.streamed - tokenBalance.escrowed;
        if (amount > availableBalance) {
            revert InsufficientFunds(token, amount, availableBalance);
        }

        uint256 requestId = nextRequestId++;
        bool requiresMultisig = amount >= multisigConfig.largePaymentThreshold;

        paymentRequests[requestId] = PaymentRequest({
            requestId: requestId,
            recipient: recipient,
            token: token,
            amount: amount,
            category: category,
            proposalId: proposalId,
            description: description,
            justification: justification,
            status: PaymentStatus.Pending,
            createdAt: block.timestamp,
            approvedAt: 0,
            executedAt: 0,
            approvers: new address[](0),
            rejectors: new address[](0),
            executionData: "",
            requiresMultisig: requiresMultisig,
            deadline: block.timestamp + maxPaymentDelay,
            priority: proposalId > 0 ? 1 : 3,
            referenceHash: keccak256(abi.encodePacked(description, block.timestamp))
        });

        tokenBalance.reserved += amount;
        userPaymentHistory[recipient].push(requestId);

        emit PaymentRequested(requestId, recipient, token, amount, category, proposalId, description);

        // Auto-approve small payments from executed proposals
        if (!requiresMultisig && proposalId > 0) {
            uint256 proposalStatus = proposalManager.getProposalStatus(proposalId);
            if (proposalStatus == 4) { // Executed status
                _approvePayment(requestId, msg.sender);
            }
        }

        return requestId;
    }

    function approvePayment(uint256 requestId) external onlyRole(TREASURER_ROLE) whenNotPaused {
        if (!multisigConfig.isSigner[msg.sender]) {
            revert UnauthorizedSigner(msg.sender);
        }
        _approvePayment(requestId, msg.sender);
    }

    function _approvePayment(uint256 requestId, address approver) internal {
        PaymentRequest storage request = paymentRequests[requestId];

        if (request.recipient == address(0)) {
            revert PaymentNotFound(requestId);
        }

        if (request.status != PaymentStatus.Pending) {
            revert PaymentAlreadyProcessed(requestId);
        }

        if (block.timestamp > request.deadline) {
            revert PaymentDeadlineExpired(requestId, request.deadline);
        }

        if (paymentApprovals[requestId][approver]) {
            return; // Already approved
        }

        paymentApprovals[requestId][approver] = true;
        request.approvers.push(approver);

        emit PaymentApproved(requestId, approver, block.timestamp);

        bool hasEnoughApprovals = !request.requiresMultisig ||
                                 request.approvers.length >= multisigConfig.requiredSignatures;

        if (hasEnoughApprovals) {
            request.status = PaymentStatus.Approved;
            request.approvedAt = block.timestamp;
            _executePayment(requestId);
        }
    }

    function _executePayment(uint256 requestId) internal {
        PaymentRequest storage request = paymentRequests[requestId];

        if (request.status != PaymentStatus.Approved) {
            return;
        }

        TokenBalance storage tokenBalance = tokenBalances[request.token];

        if (request.amount > tokenBalance.balance) {
            request.status = PaymentStatus.Failed;
            tokenBalance.reserved -= request.amount;
            emit PaymentExecuted(requestId, request.recipient, request.token, request.amount, request.category, false);
            return;
        }

        // Execute transfer (SafeERC20 will revert on failure)
        IERC20(request.token).safeTransfer(request.recipient, request.amount);

        // Update state after successful transfer
        tokenBalance.balance -= request.amount;
        tokenBalance.reserved -= request.amount;

        TreasuryAllocation storage allocation = allocations[request.category];
        allocation.totalSpent += request.amount;
        allocation.remainingBudget -= request.amount;

        _updateBudgetLimits(request.token, request.amount);

        totalPaymentsExecuted++;
        totalAmountDistributed += request.amount;

        request.status = PaymentStatus.Executed;
        request.executedAt = block.timestamp;

        emit PaymentExecuted(requestId, request.recipient, request.token, request.amount, request.category, true);
    }

    function rejectPayment(
        uint256 requestId,
        string memory reason
    ) external onlyRole(TREASURER_ROLE) {
        if (!multisigConfig.isSigner[msg.sender]) {
            revert UnauthorizedSigner(msg.sender);
        }

        PaymentRequest storage request = paymentRequests[requestId];

        if (request.recipient == address(0)) {
            revert PaymentNotFound(requestId);
        }

        if (request.status != PaymentStatus.Pending) {
            revert PaymentAlreadyProcessed(requestId);
        }

        request.status = PaymentStatus.Rejected;
        request.rejectors.push(msg.sender);

        TokenBalance storage tokenBalance = tokenBalances[request.token];
        tokenBalance.reserved -= request.amount;

        emit PaymentRejected(requestId, msg.sender, reason);
    }

    // ============ Streaming Payments ============

    function createPaymentStream(
        address recipient,
        address token,
        uint256 totalAmount,
        uint256 duration,
        AllocationCategory category,
        string memory purpose,
        uint256 cliffPeriod
    ) external onlyRole(STREAM_MANAGER_ROLE) whenNotPaused nonReentrant validCategory(category) returns (uint256) {
        if (!supportedTokens[token]) {
            revert TokenNotSupported(token);
        }

        TreasuryAllocation storage allocation = allocations[category];
        if (totalAmount > allocation.remainingBudget) {
            revert BudgetExceeded(category, totalAmount, allocation.remainingBudget);
        }

        TokenBalance storage tokenBalance = tokenBalances[token];
        uint256 availableBalance = tokenBalance.balance - tokenBalance.reserved - tokenBalance.streamed - tokenBalance.escrowed;
        if (totalAmount > availableBalance) {
            revert InsufficientFunds(token, totalAmount, availableBalance);
        }

        uint256 streamId = nextStreamId++;

        paymentStreams[streamId] = PaymentStream({
            streamId: streamId,
            recipient: recipient,
            token: token,
            totalAmount: totalAmount,
            claimedAmount: 0,
            startTime: block.timestamp + (cliffPeriod > 0 ? cliffPeriod : defaultStreamCliff),
            endTime: block.timestamp + (cliffPeriod > 0 ? cliffPeriod : defaultStreamCliff) + duration,
            lastClaimTime: 0,
            status: StreamStatus.Active,
            category: category,
            purpose: purpose,
            creator: msg.sender,
            cliffPeriod: cliffPeriod
        });

        tokenBalance.streamed += totalAmount;
        allocation.remainingBudget -= totalAmount;

        userStreams[recipient].push(streamId);
        totalStreamsCreated++;

        emit StreamCreated(streamId, recipient, token, totalAmount, duration, category);

        return streamId;
    }

    function claimFromStream(uint256 streamId) external whenNotPaused nonReentrant {
        PaymentStream storage stream = paymentStreams[streamId];

        if (stream.streamId == 0) {
            revert StreamNotFound(streamId);
        }

        if (stream.status != StreamStatus.Active) {
            revert StreamNotActive(streamId);
        }

        if (msg.sender != stream.recipient) {
            revert UnauthorizedSigner(msg.sender);
        }

        uint256 claimableAmount = _calculateStreamClaimable(streamId);

        if (claimableAmount == 0) {
            revert NothingToClaim(streamId);
        }

        stream.claimedAmount += claimableAmount;
        stream.lastClaimTime = block.timestamp;

        TokenBalance storage tokenBalance = tokenBalances[stream.token];
        tokenBalance.streamed -= claimableAmount;
        tokenBalance.balance -= claimableAmount;

        if (stream.claimedAmount >= stream.totalAmount) {
            stream.status = StreamStatus.Completed;
            emit StreamStatusChanged(streamId, StreamStatus.Active, StreamStatus.Completed);
        }

        IERC20(stream.token).safeTransfer(stream.recipient, claimableAmount);

        totalAmountDistributed += claimableAmount;

        emit StreamClaimed(streamId, stream.recipient, claimableAmount, block.timestamp);
    }

    function _calculateStreamClaimable(uint256 streamId) internal view returns (uint256) {
        PaymentStream storage stream = paymentStreams[streamId];

        if (block.timestamp < stream.startTime) {
            return 0;
        }

        if (stream.claimedAmount >= stream.totalAmount) {
            return 0;
        }

        uint256 timeElapsed = block.timestamp - stream.startTime;
        uint256 streamDuration = stream.endTime - stream.startTime;

        uint256 totalVested;
        if (timeElapsed >= streamDuration) {
            totalVested = stream.totalAmount;
        } else {
            totalVested = (stream.totalAmount * timeElapsed) / streamDuration;
        }

        return totalVested - stream.claimedAmount;
    }

    // ============ Escrow Payments ============

    function createEscrowPayment(
        address recipient,
        address token,
        uint256 totalAmount,
        bytes32[] memory milestoneHashes,
        uint256[] memory milestoneAmounts,
        address arbitrator,
        string memory description
    ) external onlyRole(ADMIN_ROLE) whenNotPaused nonReentrant returns (uint256) {
        if (milestoneHashes.length != milestoneAmounts.length) {
            revert InvalidExecutionData("Array length mismatch");
        }

        uint256 totalMilestoneAmount = 0;
        for (uint256 i = 0; i < milestoneAmounts.length;) {
            totalMilestoneAmount += milestoneAmounts[i];
            unchecked { ++i; }
        }

        if (totalMilestoneAmount != totalAmount) {
            revert InvalidExecutionData("Milestone amounts don't match total");
        }

        TokenBalance storage tokenBalance = tokenBalances[token];
        uint256 availableBalance = tokenBalance.balance - tokenBalance.reserved - tokenBalance.streamed - tokenBalance.escrowed;
        if (totalAmount > availableBalance) {
            revert InsufficientFunds(token, totalAmount, availableBalance);
        }

        uint256 escrowId = nextEscrowId++;

        EscrowPayment storage escrow = escrowPayments[escrowId];
        escrow.escrowId = escrowId;
        escrow.recipient = recipient;
        escrow.token = token;
        escrow.totalAmount = totalAmount;
        escrow.releasedAmount = 0;
        escrow.status = EscrowStatus.Active;
        escrow.milestoneHashes = milestoneHashes;
        escrow.arbitrator = arbitrator;
        escrow.createdAt = block.timestamp;
        escrow.disputeDeadline = block.timestamp + escrowDisputePeriod;
        escrow.description = description;

        for (uint256 i = 0; i < milestoneHashes.length;) {
            escrow.milestoneAmounts[milestoneHashes[i]] = milestoneAmounts[i];
            unchecked { ++i; }
        }

        tokenBalance.escrowed += totalAmount;

        userEscrows[recipient].push(escrowId);
        totalEscrowsCreated++;

        emit EscrowCreated(escrowId, recipient, token, totalAmount, milestoneHashes.length);

        return escrowId;
    }

    function completeEscrowMilestone(
        uint256 escrowId,
        bytes32 milestoneHash
    ) external onlyRole(ADMIN_ROLE) whenNotPaused nonReentrant {
        EscrowPayment storage escrow = escrowPayments[escrowId];

        if (escrow.escrowId == 0) {
            revert EscrowNotFound(escrowId);
        }

        if (escrow.status != EscrowStatus.Active) {
            revert InvalidExecutionData("Escrow not active");
        }

        if (escrow.milestonesCompleted[milestoneHash]) {
            revert MilestoneAlreadyCompleted(milestoneHash);
        }

        uint256 milestoneAmount = escrow.milestoneAmounts[milestoneHash];
        if (milestoneAmount == 0) {
            revert MilestoneNotFound(milestoneHash);
        }

        escrow.milestonesCompleted[milestoneHash] = true;
        escrow.releasedAmount += milestoneAmount;

        TokenBalance storage tokenBalance = tokenBalances[escrow.token];
        tokenBalance.escrowed -= milestoneAmount;
        tokenBalance.balance -= milestoneAmount;

        IERC20(escrow.token).safeTransfer(escrow.recipient, milestoneAmount);

        if (escrow.releasedAmount >= escrow.totalAmount) {
            escrow.status = EscrowStatus.Released;
        }

        totalAmountDistributed += milestoneAmount;

        emit EscrowMilestoneCompleted(escrowId, milestoneHash, milestoneAmount);
    }

    // ============ Helper Functions ============

    function _checkBudgetLimits(address token, uint256 amount) internal view {
        BudgetLimits storage limits = tokenBudgetLimits[token];

        if (block.timestamp < limits.lastDayReset + 1 days) {
            if (limits.lastDaySpent + amount > limits.dailyLimit) {
                revert BudgetLimitExceeded("daily", amount, limits.dailyLimit - limits.lastDaySpent);
            }
        }

        if (block.timestamp < limits.lastWeekReset + 7 days) {
            if (limits.lastWeekSpent + amount > limits.weeklyLimit) {
                revert BudgetLimitExceeded("weekly", amount, limits.weeklyLimit - limits.lastWeekSpent);
            }
        }

        if (block.timestamp < limits.lastMonthReset + 30 days) {
            if (limits.lastMonthSpent + amount > limits.monthlyLimit) {
                revert BudgetLimitExceeded("monthly", amount, limits.monthlyLimit - limits.lastMonthSpent);
            }
        }
    }

    function _updateBudgetLimits(address token, uint256 amount) internal {
        BudgetLimits storage limits = tokenBudgetLimits[token];

        if (block.timestamp >= limits.lastDayReset + 1 days) {
            limits.lastDaySpent = amount;
            limits.lastDayReset = block.timestamp;
        } else {
            limits.lastDaySpent += amount;
        }

        if (block.timestamp >= limits.lastWeekReset + 7 days) {
            limits.lastWeekSpent = amount;
            limits.lastWeekReset = block.timestamp;
        } else {
            limits.lastWeekSpent += amount;
        }

        if (block.timestamp >= limits.lastMonthReset + 30 days) {
            limits.lastMonthSpent = amount;
            limits.lastMonthReset = block.timestamp;
        } else {
            limits.lastMonthSpent += amount;
        }

        if (block.timestamp >= limits.lastYearReset + 365 days) {
            limits.lastYearSpent = amount;
            limits.lastYearReset = block.timestamp;
        } else {
            limits.lastYearSpent += amount;
        }
    }

    function _updateTreasuryMetrics() internal {
        uint256 totalAssets = 0;
        uint256 totalLiabilities = 0;
        uint256 tokenCount = 0;

        for (uint256 i = 0; i < supportedTokenList.length;) {
            address token = supportedTokenList[i];
            TokenBalance storage balance = tokenBalances[token];

            if (balance.balance > 0) {
                totalAssets += balance.balance;
                tokenCount++;
            }

            totalLiabilities += balance.reserved + balance.streamed + balance.escrowed;
            unchecked { ++i; }
        }

        uint256 liquidityRatio = totalAssets > 0 ? ((totalAssets - totalLiabilities) * BASIS_POINTS) / totalAssets : 0;
        uint256 burnRate = _calculateBurnRate();
        uint256 runway = burnRate > 0 ? (totalAssets - totalLiabilities) / burnRate : type(uint256).max;
        uint256 diversificationIndex = tokenCount > 1 ? (tokenCount * 1000) / supportedTokenList.length : 0;

        treasuryMetrics = TreasuryMetrics({
            totalAssets: totalAssets,
            totalLiabilities: totalLiabilities,
            liquidityRatio: liquidityRatio,
            burnRate: burnRate,
            runway: runway,
            diversificationIndex: diversificationIndex,
            lastUpdated: block.timestamp
        });

        emit TreasuryMetricsUpdated(totalAssets, liquidityRatio, burnRate, runway, block.timestamp);
    }

    function _calculateBurnRate() internal view returns (uint256) {
        uint256 totalSpent = 0;

        for (uint256 i = 0; i <= uint256(AllocationCategory.Reserve);) {
            totalSpent += allocations[AllocationCategory(i)].totalSpent;
            unchecked { ++i; }
        }

        return totalSpent / 30;
    }

    // ============ View Functions ============

    function getPaymentRequest(uint256 requestId) external view returns (
        address recipient,
        address token,
        uint256 amount,
        AllocationCategory category,
        PaymentStatus status,
        bool requiresMultisig,
        uint256 approvalCount,
        uint256 createdAt
    ) {
        PaymentRequest storage request = paymentRequests[requestId];
        return (
            request.recipient,
            request.token,
            request.amount,
            request.category,
            request.status,
            request.requiresMultisig,
            request.approvers.length,
            request.createdAt
        );
    }

    function getStreamInfo(uint256 streamId) external view returns (
        address recipient,
        address token,
        uint256 totalAmount,
        uint256 claimedAmount,
        uint256 claimableAmount,
        StreamStatus status,
        uint256 startTime,
        uint256 endTime,
        string memory purpose
    ) {
        PaymentStream storage stream = paymentStreams[streamId];
        claimableAmount = _calculateStreamClaimable(streamId);

        return (
            stream.recipient,
            stream.token,
            stream.totalAmount,
            stream.claimedAmount,
            claimableAmount,
            stream.status,
            stream.startTime,
            stream.endTime,
            stream.purpose
        );
    }

    function getTreasuryHealth() external view returns (
        uint256 totalAssets,
        uint256 totalLiabilities,
        uint256 liquidityRatio,
        uint256 burnRate,
        uint256 runway,
        uint256 diversificationIndex
    ) {
        TreasuryMetrics memory metrics = treasuryMetrics;
        return (
            metrics.totalAssets,
            metrics.totalLiabilities,
            metrics.liquidityRatio,
            metrics.burnRate,
            metrics.runway,
            metrics.diversificationIndex
        );
    }

    // ============ Admin Functions ============

    function depositFunds(address token, uint256 amount) external onlyRole(TREASURER_ROLE) {
        if (!supportedTokens[token]) {
            _addSupportedToken(token, "TOKEN", 18, block.chainid);
        }

        IERC20(token).safeTransferFrom(msg.sender, address(this), amount);

        TokenBalance storage tokenBalance = tokenBalances[token];
        tokenBalance.balance += amount;
        tokenBalance.lastUpdated = block.timestamp;

        _updateTreasuryMetrics();
    }

    function setExternalContracts(
        address _governanceRewards,
        address _rewardDistributor
    ) external onlyRole(ADMIN_ROLE) {
        governanceRewards = IGovernanceRewards(_governanceRewards);
        rewardDistributor = IRewardDistributor(_rewardDistributor);
    }

    function activateEmergencyMode(string memory reason) external onlyRole(ADMIN_ROLE) {
        emergencyMode = true;
        emergencyModeActivatedAt = block.timestamp;
        emit EmergencyModeActivated(msg.sender, reason, block.timestamp);
    }

    function deactivateEmergencyMode() external onlyRole(ADMIN_ROLE) {
        emergencyMode = false;
        emergencyModeActivatedAt = 0;
        emit EmergencyModeDeactivated(msg.sender, block.timestamp);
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
        return "2.0.0";
    }

    receive() external payable {}
}
