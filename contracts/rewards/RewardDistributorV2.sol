// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "@openzeppelin/contracts-upgradeable/proxy/utils/Initializable.sol";
import "@openzeppelin/contracts-upgradeable/access/AccessControlUpgradeable.sol";
import "@openzeppelin/contracts-upgradeable/utils/PausableUpgradeable.sol";
import "@openzeppelin/contracts-upgradeable/utils/ReentrancyGuardUpgradeable.sol";
import "@openzeppelin/contracts-upgradeable/proxy/utils/UUPSUpgradeable.sol";
import "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import "./RewardTypes.sol";
import "./VestingManager.sol";
import "./RewardPoolManager.sol";

/**
 * @title RewardDistributorV2
 * @notice Simplified reward distributor using modular architecture
 * @dev Delegates vesting to VestingManager and pool management to RewardPoolManager
 */
contract RewardDistributorV2 is
    Initializable,
    AccessControlUpgradeable,
    PausableUpgradeable,
    ReentrancyGuardUpgradeable,
    UUPSUpgradeable
{
    using SafeERC20 for IERC20;
    using RewardTypes for *;

    bytes32 public constant ADMIN_ROLE = keccak256("ADMIN_ROLE");
    bytes32 public constant DISTRIBUTOR_ROLE = keccak256("DISTRIBUTOR_ROLE");
    bytes32 public constant UPGRADER_ROLE = keccak256("UPGRADER_ROLE");

    struct Distribution {
        uint256 id;
        string name;
        string description;
        RewardTypes.RewardType rewardType;
        address token;
        uint256 totalAmount;
        uint256 distributedAmount;
        RewardTypes.VestingType vestingType;
        uint256 startTime;
        uint256 endTime;
        RewardTypes.DistributionStatus status;
        address creator;
        uint256 createdAt;
        address[] recipients;
        mapping(address => uint256) allocations;
        mapping(address => uint256) claimed;
    }

    VestingManager public vestingManager;
    RewardPoolManager public poolManager;

    mapping(uint256 => Distribution) public distributions;
    mapping(address => uint256[]) public userDistributions;

    uint256 public nextDistributionId;
    uint256 public totalDistributions;
    uint256 public totalDistributedAmount;
    uint256 public maxBatchSize;

    // Events
    event DistributionCreated(
        uint256 indexed distributionId,
        RewardTypes.RewardType indexed rewardType,
        uint256 totalAmount,
        uint256 recipientCount
    );
    event RewardClaimed(
        uint256 indexed distributionId,
        address indexed user,
        uint256 amount
    );
    event DistributionCancelled(uint256 indexed distributionId);

    error ArrayLengthMismatch();
    error InvalidBatchSize(uint256 provided, uint256 max);
    error DistributionNotFound(uint256 distributionId);
    error NothingToClaim();
    error DistributionNotActive(uint256 distributionId);

    /// @custom:oz-upgrades-unsafe-allow constructor
    constructor() {
        _disableInitializers();
    }

    function initialize(
        address admin,
        address _vestingManager,
        address _poolManager
    ) public initializer {
        __AccessControl_init();
        __Pausable_init();
        __ReentrancyGuard_init();
        __UUPSUpgradeable_init();

        _grantRole(DEFAULT_ADMIN_ROLE, admin);
        _grantRole(ADMIN_ROLE, admin);
        _grantRole(DISTRIBUTOR_ROLE, admin);
        _grantRole(UPGRADER_ROLE, admin);

        vestingManager = VestingManager(_vestingManager);
        poolManager = RewardPoolManager(_poolManager);

        nextDistributionId = 1;
        maxBatchSize = 500;
    }

    /**
     * @notice Create new distribution
     */
    function createDistribution(RewardTypes.CreateDistributionParams calldata params)
        external
        onlyRole(DISTRIBUTOR_ROLE)
        whenNotPaused
        nonReentrant
        returns (uint256)
    {
        if (params.recipients.length != params.amounts.length) {
            revert ArrayLengthMismatch();
        }

        if (params.recipients.length > maxBatchSize) {
            revert InvalidBatchSize(params.recipients.length, maxBatchSize);
        }

        // Calculate total
        uint256 totalAmount = 0;
        for (uint256 i = 0; i < params.amounts.length;) {
            totalAmount += params.amounts[i];
            unchecked {
                ++i;
            }
        }

        // Allocate from pool
        poolManager.allocateFromPool(params.rewardType, totalAmount);

        uint256 distributionId = nextDistributionId++;

        Distribution storage dist = distributions[distributionId];
        dist.id = distributionId;
        dist.name = params.name;
        dist.description = params.description;
        dist.rewardType = params.rewardType;
        dist.token = params.token;
        dist.totalAmount = totalAmount;
        dist.distributedAmount = 0;
        dist.vestingType = params.vestingType;
        dist.startTime = block.timestamp;
        dist.endTime = block.timestamp + params.vestingDuration + params.cliffDuration;
        dist.status = RewardTypes.DistributionStatus.Active;
        dist.creator = msg.sender;
        dist.createdAt = block.timestamp;
        dist.recipients = params.recipients;

        // Set allocations
        for (uint256 i = 0; i < params.recipients.length;) {
            address recipient = params.recipients[i];
            uint256 amount = params.amounts[i];

            dist.allocations[recipient] = amount;
            userDistributions[recipient].push(distributionId);

            // Create vesting schedule if needed
            if (params.vestingType != RewardTypes.VestingType.None) {
                vestingManager.createVestingSchedule(
                    distributionId,
                    recipient,
                    amount,
                    params.vestingType,
                    block.timestamp,
                    params.vestingDuration,
                    params.cliffDuration
                );
            }

            unchecked {
                ++i;
            }
        }

        totalDistributions++;

        emit DistributionCreated(
            distributionId,
            params.rewardType,
            totalAmount,
            params.recipients.length
        );

        return distributionId;
    }

    /**
     * @notice Claim rewards from distribution
     */
    function claimRewards(uint256 distributionId)
        external
        whenNotPaused
        nonReentrant
    {
        Distribution storage dist = distributions[distributionId];

        if (dist.id == 0) {
            revert DistributionNotFound(distributionId);
        }

        if (dist.status != RewardTypes.DistributionStatus.Active) {
            revert DistributionNotActive(distributionId);
        }

        uint256 claimable = _calculateClaimable(distributionId, msg.sender);

        if (claimable == 0) {
            revert NothingToClaim();
        }

        // Update claimed amount
        dist.claimed[msg.sender] += claimable;
        dist.distributedAmount += claimable;

        // Mark in vesting manager
        if (dist.vestingType != RewardTypes.VestingType.None) {
            vestingManager.markClaimed(distributionId, msg.sender, claimable);
        }

        // Transfer tokens
        IERC20(dist.token).safeTransfer(msg.sender, claimable);

        // Mark distributed in pool
        poolManager.markDistributed(dist.rewardType, claimable);

        totalDistributedAmount += claimable;

        // Check if distribution completed
        if (dist.distributedAmount >= dist.totalAmount) {
            dist.status = RewardTypes.DistributionStatus.Completed;
        }

        emit RewardClaimed(distributionId, msg.sender, claimable);
    }

    /**
     * @notice Calculate claimable amount
     */
    function _calculateClaimable(uint256 distributionId, address user)
        internal
        view
        returns (uint256)
    {
        Distribution storage dist = distributions[distributionId];

        uint256 allocated = dist.allocations[user];
        if (allocated == 0) return 0;

        uint256 alreadyClaimed = dist.claimed[user];

        if (dist.vestingType == RewardTypes.VestingType.None) {
            return allocated - alreadyClaimed;
        }

        uint256 vested = vestingManager.calculateClaimable(distributionId, user);
        return vested;
    }

    /**
     * @notice Batch claim from multiple distributions
     */
    function batchClaimRewards(uint256[] calldata distributionIds)
        external
        whenNotPaused
        nonReentrant
    {
        for (uint256 i = 0; i < distributionIds.length;) {
            uint256 claimable = _calculateClaimable(distributionIds[i], msg.sender);

            if (claimable > 0) {
                Distribution storage dist = distributions[distributionIds[i]];

                dist.claimed[msg.sender] += claimable;
                dist.distributedAmount += claimable;

                if (dist.vestingType != RewardTypes.VestingType.None) {
                    vestingManager.markClaimed(distributionIds[i], msg.sender, claimable);
                }

                IERC20(dist.token).safeTransfer(msg.sender, claimable);
                poolManager.markDistributed(dist.rewardType, claimable);

                totalDistributedAmount += claimable;

                if (dist.distributedAmount >= dist.totalAmount) {
                    dist.status = RewardTypes.DistributionStatus.Completed;
                }

                emit RewardClaimed(distributionIds[i], msg.sender, claimable);
            }

            unchecked {
                ++i;
            }
        }
    }

    /**
     * @notice Cancel distribution (admin only)
     */
    function cancelDistribution(uint256 distributionId)
        external
        onlyRole(ADMIN_ROLE)
    {
        Distribution storage dist = distributions[distributionId];

        if (dist.status != RewardTypes.DistributionStatus.Active) {
            revert DistributionNotActive(distributionId);
        }

        dist.status = RewardTypes.DistributionStatus.Cancelled;

        // Return unallocated amount to pool
        uint256 undistributed = dist.totalAmount - dist.distributedAmount;
        if (undistributed > 0) {
            poolManager.returnAllocation(dist.rewardType, undistributed);
        }

        emit DistributionCancelled(distributionId);
    }

    /**
     * @notice Get distribution info
     */
    function getDistributionInfo(uint256 distributionId)
        external
        view
        returns (RewardTypes.DistributionInfo memory)
    {
        Distribution storage dist = distributions[distributionId];

        return
            RewardTypes.DistributionInfo({
                distributionId: dist.id,
                name: dist.name,
                description: dist.description,
                rewardType: dist.rewardType,
                token: dist.token,
                totalAmount: dist.totalAmount,
                distributedAmount: dist.distributedAmount,
                remainingAmount: dist.totalAmount - dist.distributedAmount,
                vestingType: dist.vestingType,
                startTime: dist.startTime,
                endTime: dist.endTime,
                cliffDuration: 0, // Can add if needed
                vestingDuration: dist.endTime - dist.startTime,
                status: dist.status,
                creator: dist.creator,
                createdAt: dist.createdAt
            });
    }

    /**
     * @notice Get user allocation in distribution
     */
    function getUserAllocation(uint256 distributionId, address user)
        external
        view
        returns (uint256 allocated, uint256 claimed, uint256 claimable)
    {
        Distribution storage dist = distributions[distributionId];
        allocated = dist.allocations[user];
        claimed = dist.claimed[user];
        claimable = _calculateClaimable(distributionId, user);
    }

    /**
     * @notice Get user's distributions
     */
    function getUserDistributions(address user)
        external
        view
        returns (uint256[] memory)
    {
        return userDistributions[user];
    }

    /**
     * @notice Set max batch size
     */
    function setMaxBatchSize(uint256 newSize) external onlyRole(ADMIN_ROLE) {
        maxBatchSize = newSize;
    }

    /**
     * @notice Get contract stats
     */
    function getStats()
        external
        view
        returns (
            uint256 totalDists,
            uint256 totalDistributed,
            uint256 nextId
        )
    {
        return (totalDistributions, totalDistributedAmount, nextDistributionId);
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
}
