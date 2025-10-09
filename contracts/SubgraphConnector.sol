// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "@openzeppelin/contracts-upgradeable/proxy/utils/Initializable.sol";
import "@openzeppelin/contracts-upgradeable/access/AccessControlUpgradeable.sol";
import "@openzeppelin/contracts-upgradeable/utils/PausableUpgradeable.sol";
import "@openzeppelin/contracts-upgradeable/proxy/utils/UUPSUpgradeable.sol";
import "./interfaces/IChainlinkOracle.sol";

contract SubgraphConnector is 
    Initializable,
    AccessControlUpgradeable,
    PausableUpgradeable,
    UUPSUpgradeable
{
    bytes32 public constant ADMIN_ROLE = keccak256("ADMIN_ROLE");
    bytes32 public constant OPERATOR_ROLE = keccak256("OPERATOR_ROLE");
    bytes32 public constant ORACLE_ROLE = keccak256("ORACLE_ROLE");
    bytes32 public constant UPGRADER_ROLE = keccak256("UPGRADER_ROLE");
    
    // Structs for validator data
    struct ValidatorData {
        address validatorAddress;
        bool isActive;
        uint256 stakedAmount;
        uint256 delegatedAmount;
        uint256 commission;
        uint256 lastActivityBlock;
        uint256 uptimePercentage;
        uint256 slashCount;
        string moniker;
        string website;
        uint256 lastUpdated;
        bool dataValid;
    }
    
    // Structs for delegator data
    struct DelegatorData {
        address delegatorAddress;
        uint256 totalDelegated;
        address[] validators;
        uint256[] delegatedAmounts;
        uint256 pendingRewards;
        uint256 lastClaimTime;
        uint256 lastUpdated;
        bool dataValid;
    }
    
    // Structs for network data
    struct NetworkData {
        uint256 totalStaked;
        uint256 totalValidators;
        uint256 totalDelegators;
        uint256 averageBlockTime;
        uint256 currentBlockHeight;
        uint256 networkUptime;
        uint256 lastUpdated;
    }
    
    // Oracle configuration
    struct OracleConfig {
        address oracleAddress;
        uint256 updateInterval;
        uint256 maxDeviation;
        bool isActive;
    }
    
    // State variables
    mapping(address => ValidatorData) public validatorData;
    mapping(address => DelegatorData) public delegatorData;
    mapping(address => bool) public trustedOracles;
    mapping(bytes32 => uint256) public dataHashes; // For data integrity
    
    NetworkData public networkData;
    OracleConfig public oracleConfig;
    
    address[] public validatorList;
    address[] public delegatorList;
    
    uint256 public dataUpdateInterval;
    uint256 public lastGlobalUpdate;
    uint256 public maxDataAge;
    uint256 public totalDataUpdates;
    
    // Events
    event ValidatorDataUpdated(
        address indexed validator,
        uint256 stakedAmount,
        uint256 delegatedAmount,
        bool isActive
    );
    event DelegatorDataUpdated(
        address indexed delegator,
        uint256 totalDelegated,
        uint256 pendingRewards
    );
    event NetworkDataUpdated(
        uint256 totalStaked,
        uint256 totalValidators,
        uint256 currentBlockHeight
    );
    event OracleUpdated(address indexed oracle, bool isActive);
    event DataValidationFailed(address indexed target, string reason);
    event EmergencyDataReset(address indexed admin, string reason);
    
    // Custom errors
    error UnauthorizedOracle(address oracle);
    error DataTooOld(uint256 age, uint256 maxAge);
    error InvalidValidatorData(address validator);
    error InvalidDelegatorData(address delegator);
    error OracleNotActive(address oracle);
    error DataValidationFailedOracle(string reason);
    error InsufficientDataQuality();
    
    /// @custom:oz-upgrades-unsafe-allow constructor
    constructor() {
        _disableInitializers();
    }
    
    function initialize(
        address admin,
        uint256 _dataUpdateInterval,
        uint256 _maxDataAge
    ) public initializer {
        __AccessControl_init();
        __Pausable_init();
        __UUPSUpgradeable_init();
        
        _grantRole(DEFAULT_ADMIN_ROLE, admin);
        _grantRole(ADMIN_ROLE, admin);
        _grantRole(OPERATOR_ROLE, admin);
        _grantRole(UPGRADER_ROLE, admin);
        
        dataUpdateInterval = _dataUpdateInterval;
        maxDataAge = _maxDataAge;
        lastGlobalUpdate = block.timestamp;
        
        // Initialize oracle config
        oracleConfig = OracleConfig({
            oracleAddress: address(0),
            updateInterval: 300, // 5 minutes
            maxDeviation: 500,   // 5% in basis points
            isActive: false
        });
    }
    
    modifier onlyTrustedOracle() {
        if (!trustedOracles[msg.sender]) {
            revert UnauthorizedOracle(msg.sender);
        }
        _;
    }
    
    modifier validData(uint256 timestamp) {
        if (block.timestamp - timestamp > maxDataAge) {
            revert DataTooOld(block.timestamp - timestamp, maxDataAge);
        }
        _;
    }
    
    /**
     * @notice Update validator data from subgraph/oracle
     * @param validator Address of the validator
     * @param isActive Whether validator is active
     * @param stakedAmount Self-staked amount
     * @param delegatedAmount Total delegated amount
     * @param commission Commission rate
     * @param lastActivityBlock Last activity block
     * @param uptimePercentage Uptime percentage
     * @param moniker Validator name
     * @param website Validator website
     */
    function updateValidatorData(
        address validator,
        bool isActive,
        uint256 stakedAmount,
        uint256 delegatedAmount,
        uint256 commission,
        uint256 lastActivityBlock,
        uint256 uptimePercentage,
        string memory moniker,
        string memory website
    ) external onlyTrustedOracle whenNotPaused {
        // Validate input data
        if (validator == address(0)) {
            revert InvalidValidatorData(validator);
        }
        
        if (commission > 10000) { // Max 100% commission
            revert DataValidationFailedOracle("Commission exceeds maximum");
        }

        if (uptimePercentage > 10000) { // Max 100% uptime
            revert DataValidationFailedOracle("Invalid uptime percentage");
        }
        
        // Check if this is a new validator
        bool isNewValidator = !validatorData[validator].dataValid;
        
        // Update validator data
        ValidatorData storage data = validatorData[validator];
        data.validatorAddress = validator;
        data.isActive = isActive;
        data.stakedAmount = stakedAmount;
        data.delegatedAmount = delegatedAmount;
        data.commission = commission;
        data.lastActivityBlock = lastActivityBlock;
        data.uptimePercentage = uptimePercentage;
        data.moniker = moniker;
        data.website = website;
        data.lastUpdated = block.timestamp;
        data.dataValid = true;
        
        // Add to validator list if new
        if (isNewValidator) {
            validatorList.push(validator);
        }
        
        // Update slash count based on activity
        if (!isActive && data.slashCount == 0) {
            data.slashCount = 1; // Mark as potentially slashed
        }
        
        totalDataUpdates++;
        
        emit ValidatorDataUpdated(validator, stakedAmount, delegatedAmount, isActive);
    }
    
    /**
     * @notice Update delegator data from subgraph/oracle
     * @param delegator Address of the delegator
     * @param totalDelegated Total delegated amount
     * @param validators Array of validators delegated to
     * @param delegatedAmounts Array of amounts delegated to each validator
     * @param pendingRewards Pending reward amount
     * @param lastClaimTime Last reward claim time
     */
    function updateDelegatorData(
        address delegator,
        uint256 totalDelegated,
        address[] memory validators,
        uint256[] memory delegatedAmounts,
        uint256 pendingRewards,
        uint256 lastClaimTime
    ) external onlyTrustedOracle whenNotPaused {
        // Validate input data
        if (delegator == address(0)) {
            revert InvalidDelegatorData(delegator);
        }
        
        if (validators.length != delegatedAmounts.length) {
            revert DataValidationFailedOracle("Array length mismatch");
        }

        // Validate total delegated matches sum of individual amounts
        uint256 calculatedTotal = 0;
        for (uint256 i = 0; i < delegatedAmounts.length; i++) {
            calculatedTotal += delegatedAmounts[i];
        }

        if (calculatedTotal != totalDelegated) {
            revert DataValidationFailedOracle("Total delegation mismatch");
        }
        
        // Check if this is a new delegator
        bool isNewDelegator = !delegatorData[delegator].dataValid;
        
        // Update delegator data
        DelegatorData storage data = delegatorData[delegator];
        data.delegatorAddress = delegator;
        data.totalDelegated = totalDelegated;
        data.validators = validators;
        data.delegatedAmounts = delegatedAmounts;
        data.pendingRewards = pendingRewards;
        data.lastClaimTime = lastClaimTime;
        data.lastUpdated = block.timestamp;
        data.dataValid = true;
        
        // Add to delegator list if new
        if (isNewDelegator) {
            delegatorList.push(delegator);
        }
        
        totalDataUpdates++;
        
        emit DelegatorDataUpdated(delegator, totalDelegated, pendingRewards);
    }
    
    /**
     * @notice Update network-wide data
     * @param totalStaked Total network stake
     * @param totalValidators Total number of validators
     * @param totalDelegators Total number of delegators
     * @param averageBlockTime Average block time
     * @param currentBlockHeight Current block height
     * @param networkUptime Network uptime percentage
     */
    function updateNetworkData(
        uint256 totalStaked,
        uint256 totalValidators,
        uint256 totalDelegators,
        uint256 averageBlockTime,
        uint256 currentBlockHeight,
        uint256 networkUptime
    ) external onlyTrustedOracle whenNotPaused {
        // Validate network data
        if (networkUptime > 10000) {
            revert DataValidationFailedOracle("Invalid network uptime");
        }

        if (currentBlockHeight <= networkData.currentBlockHeight) {
            revert DataValidationFailedOracle("Block height must increase");
        }
        
        // Update network data
        networkData.totalStaked = totalStaked;
        networkData.totalValidators = totalValidators;
        networkData.totalDelegators = totalDelegators;
        networkData.averageBlockTime = averageBlockTime;
        networkData.currentBlockHeight = currentBlockHeight;
        networkData.networkUptime = networkUptime;
        networkData.lastUpdated = block.timestamp;
        
        lastGlobalUpdate = block.timestamp;
        
        emit NetworkDataUpdated(totalStaked, totalValidators, currentBlockHeight);
    }
    
    /**
     * @notice Batch update multiple validators
     * @param validators Array of validator addresses
     * @param validatorDataArray Array of validator data
     */
    function batchUpdateValidators(
        address[] memory validators,
        ValidatorData[] memory validatorDataArray
    ) external onlyTrustedOracle whenNotPaused {
        if (validators.length != validatorDataArray.length) {
            revert DataValidationFailedOracle("Array length mismatch");
        }

        for (uint256 i = 0; i < validators.length; i++) {
            ValidatorData memory data = validatorDataArray[i];

            this.updateValidatorData(
                validators[i],
                data.isActive,
                data.stakedAmount,
                data.delegatedAmount,
                data.commission,
                data.lastActivityBlock,
                data.uptimePercentage,
                data.moniker,
                data.website
            );
        }
    }
    
    /**
     * @notice Get validator information (interface for other contracts)
     * @param validator Address of the validator
     */
    function getValidatorInfo(address validator) external view returns (
        bool isActive,
        uint256 stakedAmount,
        uint256 delegatedAmount,
        uint256 commission
    ) {
        ValidatorData storage data = validatorData[validator];
        
        // Check data freshness
        if (!data.dataValid || block.timestamp - data.lastUpdated > maxDataAge) {
            return (false, 0, 0, 0);
        }
        
        return (data.isActive, data.stakedAmount, data.delegatedAmount, data.commission);
    }
    
    /**
     * @notice Get delegator information (interface for other contracts)
     * @param delegator Address of the delegator
     */
    function getDelegatorInfo(address delegator) external view returns (
        uint256 totalDelegated,
        address[] memory validators
    ) {
        DelegatorData storage data = delegatorData[delegator];
        
        // Check data freshness
        if (!data.dataValid || block.timestamp - data.lastUpdated > maxDataAge) {
            return (0, new address[](0));
        }
        
        return (data.totalDelegated, data.validators);
    }
    
    /**
     * @notice Get detailed validator data
     * @param validator Address of the validator
     */
    function getDetailedValidatorData(address validator) external view returns (
        ValidatorData memory
    ) {
        return validatorData[validator];
    }
    
    /**
     * @notice Get detailed delegator data
     * @param delegator Address of the delegator
     */
    function getDetailedDelegatorData(address delegator) external view returns (
        DelegatorData memory
    ) {
        return delegatorData[delegator];
    }
    
    /**
     * @notice Get network data
     */
    function getNetworkData() external view returns (NetworkData memory) {
        return networkData;
    }
    
    /**
     * @notice Get all active validators
     */
    function getActiveValidators() external view returns (address[] memory activeValidators) {
        uint256 activeCount = 0;
        
        // Count active validators
        for (uint256 i = 0; i < validatorList.length; i++) {
            ValidatorData storage data = validatorData[validatorList[i]];
            if (data.isActive && data.dataValid && 
                block.timestamp - data.lastUpdated <= maxDataAge) {
                activeCount++;
            }
        }
        
        // Build active validators array
        activeValidators = new address[](activeCount);
        uint256 index = 0;
        
        for (uint256 i = 0; i < validatorList.length; i++) {
            ValidatorData storage data = validatorData[validatorList[i]];
            if (data.isActive && data.dataValid && 
                block.timestamp - data.lastUpdated <= maxDataAge) {
                activeValidators[index] = validatorList[i];
                index++;
            }
        }
    }
    
    /**
     * @notice Check if data is fresh for a validator
     * @param validator Address of the validator
     */
    function isDataFresh(address validator) external view returns (bool) {
        ValidatorData storage data = validatorData[validator];
        return data.dataValid && (block.timestamp - data.lastUpdated <= maxDataAge);
    }
    
    /**
     * @notice Add trusted oracle (admin only)
     * @param oracle Address of the oracle
     */
    function addTrustedOracle(address oracle) external onlyRole(ADMIN_ROLE) {
        trustedOracles[oracle] = true;
        _grantRole(ORACLE_ROLE, oracle);
        emit OracleUpdated(oracle, true);
    }
    
    /**
     * @notice Remove trusted oracle (admin only)
     * @param oracle Address of the oracle
     */
    function removeTrustedOracle(address oracle) external onlyRole(ADMIN_ROLE) {
        trustedOracles[oracle] = false;
        _revokeRole(ORACLE_ROLE, oracle);
        emit OracleUpdated(oracle, false);
    }
    
    /**
     * @notice Update oracle configuration (admin only)
     */
    function updateOracleConfig(
        address oracleAddress,
        uint256 updateInterval,
        uint256 maxDeviation,
        bool isActive
    ) external onlyRole(ADMIN_ROLE) {
        oracleConfig.oracleAddress = oracleAddress;
        oracleConfig.updateInterval = updateInterval;
        oracleConfig.maxDeviation = maxDeviation;
        oracleConfig.isActive = isActive;
    }
    
    /**
     * @notice Update data age limits (admin only)
     * @param _maxDataAge Maximum age for data to be considered valid
     * @param _dataUpdateInterval Recommended update interval
     */
    function updateDataLimits(
        uint256 _maxDataAge,
        uint256 _dataUpdateInterval
    ) external onlyRole(ADMIN_ROLE) {
        maxDataAge = _maxDataAge;
        dataUpdateInterval = _dataUpdateInterval;
    }
    
    /**
     * @notice Emergency reset validator data (admin only)
     * @param validator Address of the validator
     * @param reason Reason for reset
     */
    function emergencyResetValidatorData(
        address validator,
        string memory reason
    ) external onlyRole(ADMIN_ROLE) {
        delete validatorData[validator];
        
        // Remove from validator list
        for (uint256 i = 0; i < validatorList.length; i++) {
            if (validatorList[i] == validator) {
                validatorList[i] = validatorList[validatorList.length - 1];
                validatorList.pop();
                break;
            }
        }
        
        emit EmergencyDataReset(msg.sender, reason);
    }
    
    /**
     * @notice Emergency reset delegator data (admin only)
     * @param delegator Address of the delegator
     * @param reason Reason for reset
     */
    function emergencyResetDelegatorData(
        address delegator,
        string memory reason
    ) external onlyRole(ADMIN_ROLE) {
        delete delegatorData[delegator];
        
        // Remove from delegator list
        for (uint256 i = 0; i < delegatorList.length; i++) {
            if (delegatorList[i] == delegator) {
                delegatorList[i] = delegatorList[delegatorList.length - 1];
                delegatorList.pop();
                break;
            }
        }
        
        emit EmergencyDataReset(msg.sender, reason);
    }
    
    /**
     * @notice Get contract statistics
     */
    function getContractStats() external view returns (
        uint256 totalValidators,
        uint256 totalDelegators,
        uint256 _totalDataUpdates,
        uint256 _lastGlobalUpdate,
        uint256 activeOracles
    ) {
        totalValidators = validatorList.length;
        totalDelegators = delegatorList.length;
        _totalDataUpdates = totalDataUpdates;
        _lastGlobalUpdate = lastGlobalUpdate;
        
        // Count active oracles
        // Note: This would require additional tracking for efficiency
        activeOracles = 0;
    }
    
    /**
     * @notice Get data freshness statistics
     */
    function getDataFreshnessStats() external view returns (
        uint256 freshValidators,
        uint256 staleValidators,
        uint256 freshDelegators,
        uint256 staleDelegators
    ) {
        for (uint256 i = 0; i < validatorList.length; i++) {
            ValidatorData storage data = validatorData[validatorList[i]];
            if (data.dataValid && block.timestamp - data.lastUpdated <= maxDataAge) {
                freshValidators++;
            } else {
                staleValidators++;
            }
        }
        
        for (uint256 i = 0; i < delegatorList.length; i++) {
            DelegatorData storage data = delegatorData[delegatorList[i]];
            if (data.dataValid && block.timestamp - data.lastUpdated <= maxDataAge) {
                freshDelegators++;
            } else {
                staleDelegators++;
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