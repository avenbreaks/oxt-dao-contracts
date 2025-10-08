// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "@openzeppelin/contracts-upgradeable/proxy/utils/Initializable.sol";
import "@openzeppelin/contracts-upgradeable/access/AccessControlUpgradeable.sol";
import "@openzeppelin/contracts-upgradeable/utils/PausableUpgradeable.sol";
import "@openzeppelin/contracts-upgradeable/utils/ReentrancyGuardUpgradeable.sol";
import "@openzeppelin/contracts-upgradeable/proxy/utils/UUPSUpgradeable.sol";
import "./interfaces/IStakeManager.sol";
import "./interfaces/IExperienceSystem.sol";
import "./interfaces/IPassportNFT.sol";
import "./interfaces/IProposalManager.sol";
import "./interfaces/IVotingSystem.sol";

/// @custom:security-contact joywibowo10@gmail.com
contract DAOCore is 
    Initializable,
    AccessControlUpgradeable,
    PausableUpgradeable,
    ReentrancyGuardUpgradeable,
    UUPSUpgradeable
{
    // Roles
    bytes32 public constant ADMIN_ROLE = keccak256("ADMIN_ROLE");
    bytes32 public constant OPERATOR_ROLE = keccak256("OPERATOR_ROLE");
    bytes32 public constant UPGRADER_ROLE = keccak256("UPGRADER_ROLE");
    bytes32 public constant VALIDATOR_ROLE = keccak256("VALIDATOR_ROLE");
    
    // Contract Registry
    struct ContractRegistry {
        address stakeManager;
        address experienceSystem;
        address passportNFT;
        address proposalManager;
        address votingSystem;
        address governanceRewards;
        address seasonManager;
        address reputationSystem;
        address treasuryManager;
        address rewardDistributor;
    }
    
    ContractRegistry public contracts;
    
    // Constants
    uint256 public constant MIN_VALIDATOR_STAKE = 10000 * 10**18; // 10k tokens
    uint256 public constant MIN_DELEGATOR_STAKE = 1000 * 10**18;  // 1k tokens
    uint256 public constant INITIAL_EXP = 100;
    uint256 public constant INITIAL_LEVEL = 1;
    
    // State variables
    mapping(address => bool) public registeredUsers;
    mapping(address => uint256) public userJoinTime;
    uint256 public totalUsers;
    uint256 public totalValidators;
    uint256 public totalDelegators;
    
    // Events
    event UserRegistered(address indexed user, uint256 userType, uint256 timestamp);
    event ContractUpdated(string contractName, address oldAddress, address newAddress);
    event EmergencyAction(string action, address executor, uint256 timestamp);
    
    // User types
    enum UserType { None, Delegator, Validator }
    
    // Custom errors
    error InsufficientStake(uint256 required, uint256 provided);
    error UserAlreadyRegistered(address user);
    error UserNotRegistered(address user);
    error InvalidContractAddress(address contractAddr);
    error UnauthorizedAccess(address caller);
    
    /// @custom:oz-upgrades-unsafe-allow constructor
    constructor() {
        _disableInitializers();
    }
    
    function initialize(
        address admin,
        ContractRegistry memory _contracts
    ) public initializer {
        __AccessControl_init();
        __Pausable_init();
        __ReentrancyGuard_init();
        __UUPSUpgradeable_init();
        
        _grantRole(DEFAULT_ADMIN_ROLE, admin);
        _grantRole(ADMIN_ROLE, admin);
        _grantRole(UPGRADER_ROLE, admin);
        
        contracts = _contracts;
    }
    
    modifier onlyRegistered() {
        if (!registeredUsers[msg.sender]) {
            revert UserNotRegistered(msg.sender);
        }
        _;
    }
    
    modifier validContract(address contractAddr) {
        if (contractAddr == address(0)) {
            revert InvalidContractAddress(contractAddr);
        }
        _;
    }
    
    /**
     * @notice Register user as validator or delegator
     * @dev Automatically assigns EXP and mints passport NFT based on stake
     */
    function registerUser() external whenNotPaused nonReentrant {
        if (registeredUsers[msg.sender]) {
            revert UserAlreadyRegistered(msg.sender);
        }
        
        IStakeManager stakeManager = IStakeManager(contracts.stakeManager);
        uint256 totalStake = stakeManager.getTotalStake(msg.sender);
        
        UserType userType;
        if (totalStake >= MIN_VALIDATOR_STAKE && stakeManager.isValidValidator(msg.sender)) {
            userType = UserType.Validator;
            totalValidators++;
            _grantRole(VALIDATOR_ROLE, msg.sender);
        } else if (totalStake >= MIN_DELEGATOR_STAKE) {
            userType = UserType.Delegator;
            totalDelegators++;
        } else {
            revert InsufficientStake(MIN_DELEGATOR_STAKE, totalStake);
        }
        
        // Register user
        registeredUsers[msg.sender] = true;
        userJoinTime[msg.sender] = block.timestamp;
        totalUsers++;
        
        // Initialize EXP and Level
        IExperienceSystem(contracts.experienceSystem).updateEXP(msg.sender);
        
        // Mint passport NFT
        _mintInitialPassport(msg.sender, totalStake);
        
        emit UserRegistered(msg.sender, uint256(userType), block.timestamp);
    }
    
    /**
     * @notice Internal function to mint initial passport based on stake
     */
    function _mintInitialPassport(address user, uint256 stake) internal {
        uint256 tier;
        if (stake >= 100000 * 10**18) { // 100k+
            tier = 3; // Celestial Founder
        } else if (stake >= 10000 * 10**18) { // 10k+
            tier = 2; // Sentinel
        } else {
            tier = 1; // Citizen
        }
        
        IPassportNFT(contracts.passportNFT).mintPassport(user, tier);
    }
    
    /**
     * @notice Update user's EXP and potentially upgrade passport
     */
    function updateUserStatus(address user) external onlyRole(OPERATOR_ROLE) {
        if (!registeredUsers[user]) {
            revert UserNotRegistered(user);
        }
        
        // Update EXP
        IExperienceSystem(contracts.experienceSystem).updateEXP(user);
        
        // Check if passport needs upgrade
        uint256 currentLevel = IExperienceSystem(contracts.experienceSystem).getUserLevel(user);
        uint256 currentTier = IPassportNFT(contracts.passportNFT).getPassportTier(user);
        uint256 newTier = _calculateTierFromLevel(currentLevel);
        
        if (newTier > currentTier) {
            IPassportNFT(contracts.passportNFT).upgradePassport(user, newTier);
        }
    }
    
    /**
     * @notice Calculate passport tier from user level
     */
    function _calculateTierFromLevel(uint256 level) internal pure returns (uint256) {
        if (level >= 10) return 3; // Celestial Founder
        if (level >= 5) return 2;  // Sentinel
        return 1; // Citizen
    }
    
    /**
     * @notice Create a new proposal (only registered users)
     */
    function createProposal(
        string memory title,
        string memory description,
        uint256 proposalType,
        bytes memory data
    ) external onlyRegistered whenNotPaused returns (uint256) {
        // Check if user has minimum required stake for proposals
        IStakeManager stakeManager = IStakeManager(contracts.stakeManager);
        uint256 userStake = stakeManager.getTotalStake(msg.sender);
        
        if (userStake < MIN_DELEGATOR_STAKE) {
            revert InsufficientStake(MIN_DELEGATOR_STAKE, userStake);
        }
        
        return IProposalManager(contracts.proposalManager).createProposal(
            title, description, proposalType, data
        );
    }
    
    /**
     * @notice Vote on a proposal
     */
    function voteOnProposal(
        uint256 proposalId,
        bool support,
        string memory reason
    ) external onlyRegistered whenNotPaused {
        IVotingSystem(contracts.votingSystem).vote(proposalId, support, reason);
    }
    
    /**
     * @notice Get user information
     */
    function getUserInfo(address user) external view returns (
        bool isRegistered,
        uint256 joinTime,
        uint256 totalStake,
        uint256 level,
        uint256 experience,
        uint256 passportTier,
        uint256 votingPower
    ) {
        isRegistered = registeredUsers[user];
        joinTime = userJoinTime[user];
        
        if (isRegistered) {
            IStakeManager stakeManager = IStakeManager(contracts.stakeManager);
            IExperienceSystem expSystem = IExperienceSystem(contracts.experienceSystem);
            IPassportNFT passport = IPassportNFT(contracts.passportNFT);
            IVotingSystem voting = IVotingSystem(contracts.votingSystem);
            
            totalStake = stakeManager.getTotalStake(user);
            level = expSystem.getUserLevel(user);
            experience = expSystem.calculateEXP(user);
            passportTier = passport.getPassportTier(user);
            votingPower = voting.getVotingPower(user);
        }
    }
    
    /**
     * @notice Emergency pause (only admin)
     */
    function emergencyPause() external onlyRole(ADMIN_ROLE) {
        _pause();
        emit EmergencyAction("PAUSE", msg.sender, block.timestamp);
    }
    
    /**
     * @notice Emergency unpause (only admin)
     */
    function emergencyUnpause() external onlyRole(ADMIN_ROLE) {
        _unpause();
        emit EmergencyAction("UNPAUSE", msg.sender, block.timestamp);
    }
    
    /**
     * @notice Update contract addresses (only admin)
     */
    function updateContract(
        string memory contractName,
        address newAddress
    ) external onlyRole(ADMIN_ROLE) validContract(newAddress) {
        address oldAddress;
        
        if (keccak256(bytes(contractName)) == keccak256(bytes("stakeManager"))) {
            oldAddress = contracts.stakeManager;
            contracts.stakeManager = newAddress;
        } else if (keccak256(bytes(contractName)) == keccak256(bytes("experienceSystem"))) {
            oldAddress = contracts.experienceSystem;
            contracts.experienceSystem = newAddress;
        } else if (keccak256(bytes(contractName)) == keccak256(bytes("passportNFT"))) {
            oldAddress = contracts.passportNFT;
            contracts.passportNFT = newAddress;
        } else if (keccak256(bytes(contractName)) == keccak256(bytes("proposalManager"))) {
            oldAddress = contracts.proposalManager;
            contracts.proposalManager = newAddress;
        } else if (keccak256(bytes(contractName)) == keccak256(bytes("votingSystem"))) {
            oldAddress = contracts.votingSystem;
            contracts.votingSystem = newAddress;
        } else {
            revert("Invalid contract name");
        }
        
        emit ContractUpdated(contractName, oldAddress, newAddress);
    }
    
    /**
     * @notice Get DAO statistics
     */
    function getDAOStats() external view returns (
        uint256 _totalUsers,
        uint256 _totalValidators,
        uint256 _totalDelegators
    ) {
        return (totalUsers, totalValidators, totalDelegators);
    }
    
    /**
     * @notice Authorize upgrade (only upgrader role)
     */
    function _authorizeUpgrade(address newImplementation)
        internal
        override
        onlyRole(UPGRADER_ROLE)
    {}
    
    /**
     * @notice Get implementation version
     */
    function version() external pure returns (string memory) {
        return "1.0.0";
    }
}