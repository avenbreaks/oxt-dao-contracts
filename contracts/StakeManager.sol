// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "@openzeppelin/contracts-upgradeable/proxy/utils/Initializable.sol";
import "@openzeppelin/contracts-upgradeable/access/AccessControlUpgradeable.sol";
import "@openzeppelin/contracts-upgradeable/utils/PausableUpgradeable.sol";
import "@openzeppelin/contracts-upgradeable/utils/ReentrancyGuardUpgradeable.sol";
import "@openzeppelin/contracts-upgradeable/proxy/utils/UUPSUpgradeable.sol";
import "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import "./interfaces/ISubgraphConnector.sol";
import "./interfaces/IDAOCore.sol";

contract StakeManager is 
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
    
    // Constants
    uint256 public constant MIN_VALIDATOR_STAKE = 10000 * 10**18;
    uint256 public constant MIN_DELEGATOR_STAKE = 1000 * 10**18;
    uint256 public constant STAKE_LOCK_PERIOD = 7 days;
    uint256 public constant VALIDATOR_COMMISSION_MAX = 10000; // 100% in basis points
    
    // Structs
    struct ValidatorInfo {
        bool isActive;
        uint256 selfStake;
        uint256 delegatedStake;
        uint256 commission; // in basis points (1% = 100)
        uint256 lastActivityTime;
        uint256 totalRewards;
        uint256 slashCount;
        string metadataURI;
    }
    
    struct DelegatorInfo {
        uint256 totalStaked;
        mapping(address => uint256) validatorStakes;
        address[] validatorList;
        uint256 lastStakeTime;
        uint256 totalRewards;
    }
    
    struct StakeRequest {
        address user;
        address validator;
        uint256 amount;
        uint256 requestTime;
        bool isWithdrawal;
        bool processed;
    }
    
    // State variables
    IERC20 public stakingToken;
    ISubgraphConnector public subgraphConnector;
    IDAOCore public daoCore;
    
    mapping(address => ValidatorInfo) public validators;
    mapping(address => DelegatorInfo) private delegators;
    mapping(uint256 => StakeRequest) public stakeRequests;
    mapping(address => uint256[]) public userStakeRequests;
    
    uint256 public nextRequestId;
    uint256 public totalStaked;
    uint256 public totalValidators;
    uint256 public totalDelegators;
    
    address[] public validatorList;
    
    // Events
    event ValidatorRegistered(address indexed validator, uint256 selfStake, uint256 commission);
    event ValidatorDeactivated(address indexed validator, string reason);
    event StakeAdded(address indexed user, address indexed validator, uint256 amount);
    event StakeWithdrawn(address indexed user, address indexed validator, uint256 amount);
    event DelegationCreated(address indexed delegator, address indexed validator, uint256 amount);
    event DelegationWithdrawn(address indexed delegator, address indexed validator, uint256 amount);
    event StakeSlashed(address indexed validator, uint256 amount, string reason);
    event RewardsDistributed(address indexed user, uint256 amount);
    event CommissionUpdated(address indexed validator, uint256 oldCommission, uint256 newCommission);
    
    // Custom errors
    error InsufficientStake(uint256 required, uint256 provided);
    error ValidatorNotActive(address validator);
    error ValidatorAlreadyExists(address validator);
    error InsufficientBalance(uint256 required, uint256 available);
    error StakeLocked(uint256 unlockTime);
    error InvalidCommission(uint256 commission);
    error UnauthorizedValidator(address validator);
    error RequestNotFound(uint256 requestId);
    error RequestAlreadyProcessed(uint256 requestId);
    
    /// @custom:oz-upgrades-unsafe-allow constructor
    constructor() {
        _disableInitializers();
    }
    
    function initialize(
        address admin,
        address _stakingToken,
        address _subgraphConnector
    ) public initializer {
        __AccessControl_init();
        __Pausable_init();
        __ReentrancyGuard_init();
        __UUPSUpgradeable_init();
        
        _grantRole(DEFAULT_ADMIN_ROLE, admin);
        _grantRole(ADMIN_ROLE, admin);
        _grantRole(UPGRADER_ROLE, admin);
        
        stakingToken = IERC20(_stakingToken);
        subgraphConnector = ISubgraphConnector(_subgraphConnector);
        nextRequestId = 1;
    }
    
    modifier onlyActiveValidator(address validator) {
        if (!validators[validator].isActive) {
            revert ValidatorNotActive(validator);
        }
        _;
    }
    
    modifier onlyValidator() {
        if (!validators[msg.sender].isActive) {
            revert UnauthorizedValidator(msg.sender);
        }
        _;
    }
    
    /**
     * @notice Register as a validator
     * @param selfStake Amount to self-stake
     * @param commission Commission rate in basis points (1% = 100)
     * @param metadataURI URI for validator metadata
     */
    function registerValidator(
        uint256 selfStake,
        uint256 commission,
        string memory metadataURI
    ) external whenNotPaused nonReentrant {
        if (validators[msg.sender].isActive) {
            revert ValidatorAlreadyExists(msg.sender);
        }
        
        if (selfStake < MIN_VALIDATOR_STAKE) {
            revert InsufficientStake(MIN_VALIDATOR_STAKE, selfStake);
        }
        
        if (commission > VALIDATOR_COMMISSION_MAX) {
            revert InvalidCommission(commission);
        }
        
        // Transfer tokens from user
        if (!stakingToken.transferFrom(msg.sender, address(this), selfStake)) {
            revert InsufficientBalance(selfStake, stakingToken.balanceOf(msg.sender));
        }
        
        // Register validator
        validators[msg.sender] = ValidatorInfo({
            isActive: true,
            selfStake: selfStake,
            delegatedStake: 0,
            commission: commission,
            lastActivityTime: block.timestamp,
            totalRewards: 0,
            slashCount: 0,
            metadataURI: metadataURI
        });
        
        validatorList.push(msg.sender);
        totalValidators++;
        totalStaked += selfStake;
        
        // Update DAO status if connected
        if (address(daoCore) != address(0)) {
            daoCore.updateUserStatus(msg.sender);
        }
        
        emit ValidatorRegistered(msg.sender, selfStake, commission);
    }
    
    /**
     * @notice Delegate tokens to a validator
     * @param validator Address of the validator
     * @param amount Amount to delegate
     */
    function delegate(
        address validator,
        uint256 amount
    ) external whenNotPaused nonReentrant onlyActiveValidator(validator) {
        if (amount < MIN_DELEGATOR_STAKE && delegators[msg.sender].totalStaked == 0) {
            revert InsufficientStake(MIN_DELEGATOR_STAKE, amount);
        }
        
        // Transfer tokens from user
        if (!stakingToken.transferFrom(msg.sender, address(this), amount)) {
            revert InsufficientBalance(amount, stakingToken.balanceOf(msg.sender));
        }
        
        // Update delegator info
        DelegatorInfo storage delegator = delegators[msg.sender];
        
        if (delegator.validatorStakes[validator] == 0) {
            delegator.validatorList.push(validator);
            if (delegator.totalStaked == 0) {
                totalDelegators++;
            }
        }
        
        delegator.totalStaked += amount;
        delegator.validatorStakes[validator] += amount;
        delegator.lastStakeTime = block.timestamp;
        
        // Update validator info
        validators[validator].delegatedStake += amount;
        totalStaked += amount;
        
        // Update DAO status if connected
        if (address(daoCore) != address(0)) {
            daoCore.updateUserStatus(msg.sender);
        }
        
        emit DelegationCreated(msg.sender, validator, amount);
    }
    
    /**
     * @notice Request withdrawal of delegated stake
     * @param validator Address of the validator
     * @param amount Amount to withdraw
     */
    function requestWithdrawal(
        address validator,
        uint256 amount
    ) external whenNotPaused nonReentrant {
        DelegatorInfo storage delegator = delegators[msg.sender];
        
        if (delegator.validatorStakes[validator] < amount) {
            revert InsufficientBalance(amount, delegator.validatorStakes[validator]);
        }
        
        // Create withdrawal request
        StakeRequest storage request = stakeRequests[nextRequestId];
        request.user = msg.sender;
        request.validator = validator;
        request.amount = amount;
        request.requestTime = block.timestamp;
        request.isWithdrawal = true;
        request.processed = false;
        
        userStakeRequests[msg.sender].push(nextRequestId);
        nextRequestId++;
        
        // Lock the stake immediately
        delegator.validatorStakes[validator] -= amount;
        validators[validator].delegatedStake -= amount;
        
        emit DelegationWithdrawn(msg.sender, validator, amount);
    }
    
    /**
     * @notice Process withdrawal request after lock period
     * @param requestId ID of the withdrawal request
     */
    function processWithdrawal(uint256 requestId) external nonReentrant {
        StakeRequest storage request = stakeRequests[requestId];
        
        if (request.user == address(0)) {
            revert RequestNotFound(requestId);
        }
        
        if (request.processed) {
            revert RequestAlreadyProcessed(requestId);
        }
        
        if (request.user != msg.sender && !hasRole(OPERATOR_ROLE, msg.sender)) {
            revert UnauthorizedValidator(msg.sender);
        }
        
        if (block.timestamp < request.requestTime + STAKE_LOCK_PERIOD) {
            revert StakeLocked(request.requestTime + STAKE_LOCK_PERIOD);
        }
        
        request.processed = true;
        totalStaked -= request.amount;
        
        // Transfer tokens back to user
        require(stakingToken.transfer(request.user, request.amount), "Transfer failed");
        
        // Update delegator total
        delegators[request.user].totalStaked -= request.amount;
    }
    
    /**
     * @notice Update validator commission
     * @param newCommission New commission rate in basis points
     */
    function updateCommission(uint256 newCommission) external onlyValidator {
        if (newCommission > VALIDATOR_COMMISSION_MAX) {
            revert InvalidCommission(newCommission);
        }
        
        uint256 oldCommission = validators[msg.sender].commission;
        validators[msg.sender].commission = newCommission;
        
        emit CommissionUpdated(msg.sender, oldCommission, newCommission);
    }
    
    /**
     * @notice Deactivate validator (admin only)
     * @param validator Address of the validator
     * @param reason Reason for deactivation
     */
    function deactivateValidator(
        address validator,
        string memory reason
    ) external onlyRole(ADMIN_ROLE) {
        validators[validator].isActive = false;
        totalValidators--;
        
        emit ValidatorDeactivated(validator, reason);
    }
    
    /**
     * @notice Slash validator stake (admin only)
     * @param validator Address of the validator
     * @param amount Amount to slash
     * @param reason Reason for slashing
     */
    function slashValidator(
        address validator,
        uint256 amount,
        string memory reason
    ) external onlyRole(ADMIN_ROLE) {
        ValidatorInfo storage validatorInfo = validators[validator];
        
        if (amount > validatorInfo.selfStake) {
            amount = validatorInfo.selfStake;
        }
        
        validatorInfo.selfStake -= amount;
        validatorInfo.slashCount++;
        totalStaked -= amount;
        
        emit StakeSlashed(validator, amount, reason);
    }
    
    /**
     * @notice Get validator information
     */
    function getValidatorInfo(address validator) external view returns (
        bool isActive,
        uint256 selfStake,
        uint256 delegatedStake,
        uint256 totalStake,
        uint256 commission,
        uint256 lastActivityTime,
        string memory metadataURI
    ) {
        ValidatorInfo storage info = validators[validator];
        return (
            info.isActive,
            info.selfStake,
            info.delegatedStake,
            info.selfStake + info.delegatedStake,
            info.commission,
            info.lastActivityTime,
            info.metadataURI
        );
    }
    
    /**
     * @notice Get delegator information
     */
    function getDelegatorInfo(address delegator) external view returns (
        uint256 totalStaked,
        address[] memory validatorList,
        uint256[] memory stakes
    ) {
        DelegatorInfo storage info = delegators[delegator];
        uint256[] memory stakeAmounts = new uint256[](info.validatorList.length);
        
        for (uint256 i = 0; i < info.validatorList.length; i++) {
            stakeAmounts[i] = info.validatorStakes[info.validatorList[i]];
        }
        
        return (info.totalStaked, info.validatorList, stakeAmounts);
    }
    
    /**
     * @notice Get total stake for a user (validator + delegator)
     */
    function getTotalStake(address user) external view returns (uint256) {
        return validators[user].selfStake + delegators[user].totalStaked;
    }
    
    /**
     * @notice Get validator stake only
     */
    function getValidatorStake(address validator) external view returns (uint256) {
        return validators[validator].selfStake;
    }
    
    /**
     * @notice Get delegator stake only  
     */
    function getDelegatorStake(address delegator) external view returns (uint256) {
        return delegators[delegator].totalStaked;
    }
    
    /**
     * @notice Check if address is active validator
     */
    function isValidValidator(address validator) external view returns (bool) {
        return validators[validator].isActive;
    }
    
    /**
     * @notice Get all active validators
     */
    function getActiveValidators() external view returns (address[] memory activeValidators) {
        uint256 activeCount = 0;
        
        // Count active validators
        for (uint256 i = 0; i < validatorList.length; i++) {
            if (validators[validatorList[i]].isActive) {
                activeCount++;
            }
        }
        
        // Build array of active validators
        activeValidators = new address[](activeCount);
        uint256 index = 0;
        
        for (uint256 i = 0; i < validatorList.length; i++) {
            if (validators[validatorList[i]].isActive) {
                activeValidators[index] = validatorList[i];
                index++;
            }
        }
    }
    
    /**
     * @notice Get user's pending withdrawal requests
     */
    function getPendingWithdrawals(address user) external view returns (
        uint256[] memory requestIds,
        uint256[] memory amounts,
        uint256[] memory unlockTimes,
        address[] memory validatorAddresses
    ) {
        uint256[] memory userRequests = userStakeRequests[user];
        uint256 pendingCount = 0;
        
        // Count pending requests
        for (uint256 i = 0; i < userRequests.length; i++) {
            if (!stakeRequests[userRequests[i]].processed) {
                pendingCount++;
            }
        }
        
        // Build arrays
        requestIds = new uint256[](pendingCount);
        amounts = new uint256[](pendingCount);
        unlockTimes = new uint256[](pendingCount);
        validatorAddresses = new address[](pendingCount);
        
        uint256 index = 0;
        for (uint256 i = 0; i < userRequests.length; i++) {
            StakeRequest storage request = stakeRequests[userRequests[i]];
            if (!request.processed) {
                requestIds[index] = userRequests[i];
                amounts[index] = request.amount;
                unlockTimes[index] = request.requestTime + STAKE_LOCK_PERIOD;
                validatorAddresses[index] = request.validator;
                index++;
            }
        }
    }
    
    /**
     * @notice Set DAO Core contract address
     */
    function setDAOCore(address _daoCore) external onlyRole(ADMIN_ROLE) {
        daoCore = IDAOCore(_daoCore);
    }
    
    /**
     * @notice Update subgraph connector
     */
    function setSubgraphConnector(address _subgraphConnector) external onlyRole(ADMIN_ROLE) {
        subgraphConnector = ISubgraphConnector(_subgraphConnector);
    }
    
    /**
     * @notice Emergency withdrawal (admin only)
     */
    function emergencyWithdraw(
        address token,
        address to,
        uint256 amount
    ) external onlyRole(ADMIN_ROLE) {
        IERC20(token).transfer(to, amount);
    }
    
    /**
     * @notice Get contract stats
     */
    function getContractStats() external view returns (
        uint256 _totalStaked,
        uint256 _totalValidators,
        uint256 _totalDelegators,
        uint256 _nextRequestId
    ) {
        return (totalStaked, totalValidators, totalDelegators, nextRequestId);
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