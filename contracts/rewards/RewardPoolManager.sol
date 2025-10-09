// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "@openzeppelin/contracts-upgradeable/proxy/utils/Initializable.sol";
import "@openzeppelin/contracts-upgradeable/access/AccessControlUpgradeable.sol";
import "@openzeppelin/contracts-upgradeable/utils/PausableUpgradeable.sol";
import "@openzeppelin/contracts-upgradeable/proxy/utils/UUPSUpgradeable.sol";
import "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import "./RewardTypes.sol";

/**
 * @title RewardPoolManager
 * @notice Manages reward pools and budgets
 */
contract RewardPoolManager is
    Initializable,
    AccessControlUpgradeable,
    PausableUpgradeable,
    UUPSUpgradeable
{
    using SafeERC20 for IERC20;
    using RewardTypes for *;

    bytes32 public constant ADMIN_ROLE = keccak256("ADMIN_ROLE");
    bytes32 public constant POOL_MANAGER_ROLE = keccak256("POOL_MANAGER_ROLE");
    bytes32 public constant UPGRADER_ROLE = keccak256("UPGRADER_ROLE");

    mapping(RewardTypes.RewardType => RewardTypes.RewardPool) public rewardPools;
    mapping(address => bool) public supportedTokens;

    // Events
    event PoolCreated(
        RewardTypes.RewardType indexed rewardType,
        address indexed token,
        uint256 totalPool
    );
    event PoolFunded(
        RewardTypes.RewardType indexed rewardType,
        uint256 amount
    );
    event AllocationMade(
        RewardTypes.RewardType indexed rewardType,
        uint256 amount
    );
    event DistributionCompleted(
        RewardTypes.RewardType indexed rewardType,
        uint256 amount
    );

    error InsufficientPoolBalance(RewardTypes.RewardType rewardType, uint256 requested, uint256 available);
    error DailyLimitExceeded(RewardTypes.RewardType rewardType, uint256 requested, uint256 limit);
    error PoolNotActive(RewardTypes.RewardType rewardType);

    /// @custom:oz-upgrades-unsafe-allow constructor
    constructor() {
        _disableInitializers();
    }

    function initialize(address admin) public initializer {
        __AccessControl_init();
        __Pausable_init();
        __UUPSUpgradeable_init();

        _grantRole(DEFAULT_ADMIN_ROLE, admin);
        _grantRole(ADMIN_ROLE, admin);
        _grantRole(POOL_MANAGER_ROLE, admin);
        _grantRole(UPGRADER_ROLE, admin);
    }

    /**
     * @notice Create reward pool
     */
    function createRewardPool(
        RewardTypes.RewardType rewardType,
        address token,
        uint256 totalPool,
        uint256 dailyLimit
    ) external onlyRole(ADMIN_ROLE) {
        RewardTypes.RewardPool storage pool = rewardPools[rewardType];

        pool.rewardType = rewardType;
        pool.token = token;
        pool.totalPool = totalPool;
        pool.allocatedAmount = 0;
        pool.distributedAmount = 0;
        pool.remainingAmount = totalPool;
        pool.isActive = true;
        pool.dailyLimit = dailyLimit;
        pool.lastDayDistributed = 0;
        pool.lastDayReset = block.timestamp;
        pool.manager = msg.sender;

        supportedTokens[token] = true;

        emit PoolCreated(rewardType, token, totalPool);
    }

    /**
     * @notice Fund reward pool
     */
    function fundPool(RewardTypes.RewardType rewardType, uint256 amount)
        external
        onlyRole(POOL_MANAGER_ROLE)
    {
        RewardTypes.RewardPool storage pool = rewardPools[rewardType];
        require(pool.isActive, "Pool not active");

        pool.totalPool += amount;
        pool.remainingAmount += amount;

        emit PoolFunded(rewardType, amount);
    }

    /**
     * @notice Allocate from pool (reserve amount)
     */
    function allocateFromPool(RewardTypes.RewardType rewardType, uint256 amount)
        external
        onlyRole(POOL_MANAGER_ROLE)
        returns (bool)
    {
        RewardTypes.RewardPool storage pool = rewardPools[rewardType];

        if (!pool.isActive) {
            revert PoolNotActive(rewardType);
        }

        if (amount > pool.remainingAmount) {
            revert InsufficientPoolBalance(rewardType, amount, pool.remainingAmount);
        }

        // Check daily limit
        _checkAndResetDailyLimit(pool);

        if (pool.lastDayDistributed + amount > pool.dailyLimit) {
            revert DailyLimitExceeded(
                rewardType,
                amount,
                pool.dailyLimit - pool.lastDayDistributed
            );
        }

        pool.allocatedAmount += amount;
        pool.remainingAmount -= amount;
        pool.lastDayDistributed += amount;

        emit AllocationMade(rewardType, amount);
        return true;
    }

    /**
     * @notice Mark distribution as completed
     */
    function markDistributed(RewardTypes.RewardType rewardType, uint256 amount)
        external
        onlyRole(POOL_MANAGER_ROLE)
    {
        RewardTypes.RewardPool storage pool = rewardPools[rewardType];

        pool.distributedAmount += amount;
        pool.allocatedAmount -= amount;

        emit DistributionCompleted(rewardType, amount);
    }

    /**
     * @notice Return allocated amount back to pool
     */
    function returnAllocation(RewardTypes.RewardType rewardType, uint256 amount)
        external
        onlyRole(POOL_MANAGER_ROLE)
    {
        RewardTypes.RewardPool storage pool = rewardPools[rewardType];

        pool.allocatedAmount -= amount;
        pool.remainingAmount += amount;
    }

    /**
     * @notice Check and reset daily limit if needed
     */
    function _checkAndResetDailyLimit(RewardTypes.RewardPool storage pool) internal {
        if (block.timestamp >= pool.lastDayReset + 1 days) {
            pool.lastDayDistributed = 0;
            pool.lastDayReset = block.timestamp;
        }
    }

    /**
     * @notice Get pool info
     */
    function getPoolInfo(RewardTypes.RewardType rewardType)
        external
        view
        returns (
            address token,
            uint256 totalPool,
            uint256 allocated,
            uint256 distributed,
            uint256 remaining,
            bool isActive,
            uint256 dailyLimit,
            uint256 dailyUsed
        )
    {
        RewardTypes.RewardPool storage pool = rewardPools[rewardType];
        return (
            pool.token,
            pool.totalPool,
            pool.allocatedAmount,
            pool.distributedAmount,
            pool.remainingAmount,
            pool.isActive,
            pool.dailyLimit,
            pool.lastDayDistributed
        );
    }

    /**
     * @notice Update daily limit
     */
    function updateDailyLimit(RewardTypes.RewardType rewardType, uint256 newLimit)
        external
        onlyRole(ADMIN_ROLE)
    {
        rewardPools[rewardType].dailyLimit = newLimit;
    }

    /**
     * @notice Activate/deactivate pool
     */
    function setPoolActive(RewardTypes.RewardType rewardType, bool active)
        external
        onlyRole(ADMIN_ROLE)
    {
        rewardPools[rewardType].isActive = active;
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
        return "1.0.0";
    }
}
