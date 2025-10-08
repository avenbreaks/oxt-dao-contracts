// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "@openzeppelin/contracts-upgradeable/token/ERC721/ERC721Upgradeable.sol";
import "@openzeppelin/contracts-upgradeable/access/AccessControlUpgradeable.sol";
import "@openzeppelin/contracts-upgradeable/utils/PausableUpgradeable.sol";
import "@openzeppelin/contracts-upgradeable/proxy/utils/UUPSUpgradeable.sol";
import "@openzeppelin/contracts/utils/Strings.sol";
import "@openzeppelin/contracts/utils/Base64.sol";

/// @custom:security-contact joywibowo10@gmail.com
contract PassportNFT is 
    ERC721Upgradeable,
    AccessControlUpgradeable,
    PausableUpgradeable,
    UUPSUpgradeable
{
    using Strings for uint256;
    
    bytes32 public constant ADMIN_ROLE = keccak256("ADMIN_ROLE");
    bytes32 public constant MINTER_ROLE = keccak256("MINTER_ROLE");
    bytes32 public constant DAO_ROLE = keccak256("DAO_ROLE");
    bytes32 public constant UPGRADER_ROLE = keccak256("UPGRADER_ROLE");
    
    // Passport tiers
    enum PassportTier {
        None,     // 0
        Citizen,  // 1 - Level 1-5 (1K-10K stake)
        Sentinel, // 2 - Level 5-10 (10K-100K stake) 
        CelestialFounder // 3 - Level 10-15 (100K-10M stake)
    }
    
    // Structs
    struct PassportData {
        PassportTier tier;
        uint256 issuedAt;
        uint256 lastUpgradeAt;
        uint256 level;
        uint256 experience;
        bool isActive;
    }
    
    struct TierInfo {
        string name;
        string description;
        string imageURI;
        uint256 minLevel;
        uint256 maxLevel;
        string[] attributes;
        string color;
    }
    
    // State variables
    uint256 private _nextTokenId;
    
    mapping(address => uint256) public userPassports; // user => tokenId
    mapping(uint256 => PassportData) public passportData; // tokenId => data
    mapping(PassportTier => TierInfo) public tierInfo;
    mapping(address => bool) public hasClaimed; // prevent duplicate minting
    
    string private _baseTokenURI;
    uint256 public totalMinted;
    
    // Events
    event PassportMinted(address indexed user, uint256 indexed tokenId, PassportTier tier);
    event PassportUpgraded(address indexed user, uint256 indexed tokenId, PassportTier oldTier, PassportTier newTier);
    event PassportDeactivated(address indexed user, uint256 indexed tokenId, string reason);
    event PassportReactivated(address indexed user, uint256 indexed tokenId);
    event TierInfoUpdated(PassportTier tier, string name, string description);
    
    // Custom errors
    error PassportAlreadyExists(address user);
    error PassportNotFound(address user);
    error InvalidTier(uint256 tier);
    error TransferNotAllowed();
    error PassportInactive(uint256 tokenId);
    error UnauthorizedUpgrade(address caller);
    error SoulboundToken();
    
    /// @custom:oz-upgrades-unsafe-allow constructor
    constructor() {
        _disableInitializers();
    }
    
    function initialize(
        address admin,
        string memory name,
        string memory symbol,
        string memory baseURI
    ) public initializer {
        __ERC721_init(name, symbol);
        __AccessControl_init();
        __Pausable_init();
        __UUPSUpgradeable_init();
        
        _grantRole(DEFAULT_ADMIN_ROLE, admin);
        _grantRole(ADMIN_ROLE, admin);
        _grantRole(MINTER_ROLE, admin);
        _grantRole(UPGRADER_ROLE, admin);
        
        _baseTokenURI = baseURI;
        _nextTokenId = 1; // Start from token ID 1

        _initializeTierInfo();
    }
    
    /**
     * @notice Initialize tier information
     */
    function _initializeTierInfo() internal {
        // Citizen Tier
        tierInfo[PassportTier.Citizen] = TierInfo({
            name: "Citizen",
            description: "Entry-level governance participant with basic voting rights",
            imageURI: "citizen.png",
            minLevel: 1,
            maxLevel: 5,
            attributes: new string[](3),
            color: "#4A90E2"
        });
        tierInfo[PassportTier.Citizen].attributes[0] = "Basic Voting";
        tierInfo[PassportTier.Citizen].attributes[1] = "Community Access";
        tierInfo[PassportTier.Citizen].attributes[2] = "Proposal Viewing";
        
        // Sentinel Tier
        tierInfo[PassportTier.Sentinel] = TierInfo({
            name: "Sentinel",
            description: "Advanced governance member with enhanced voting power",
            imageURI: "sentinel.png",
            minLevel: 5,
            maxLevel: 10,
            attributes: new string[](4),
            color: "#9B59B6"
        });
        tierInfo[PassportTier.Sentinel].attributes[0] = "Enhanced Voting";
        tierInfo[PassportTier.Sentinel].attributes[1] = "Proposal Creation";
        tierInfo[PassportTier.Sentinel].attributes[2] = "Committee Access";
        tierInfo[PassportTier.Sentinel].attributes[3] = "Priority Support";
        
        // Celestial Founder Tier
        tierInfo[PassportTier.CelestialFounder] = TierInfo({
            name: "Celestial Founder",
            description: "Elite governance leader with maximum privileges and exclusive access",
            imageURI: "celestial_founder.png",
            minLevel: 10,
            maxLevel: 15,
            attributes: new string[](6),
            color: "#F39C12"
        });
        tierInfo[PassportTier.CelestialFounder].attributes[0] = "Maximum Voting Power";
        tierInfo[PassportTier.CelestialFounder].attributes[1] = "Executive Proposals";
        tierInfo[PassportTier.CelestialFounder].attributes[2] = "Founder Benefits";
        tierInfo[PassportTier.CelestialFounder].attributes[3] = "Exclusive Events";
        tierInfo[PassportTier.CelestialFounder].attributes[4] = "Special Airdrops";
        tierInfo[PassportTier.CelestialFounder].attributes[5] = "Governance Advisory";
    }
    
    /**
     * @notice Mint passport NFT for a user
     * @param to Address to mint the passport to
     * @param tier Passport tier to mint
     */
    function mintPassport(address to, uint256 tier) external onlyRole(MINTER_ROLE) whenNotPaused {
        if (hasClaimed[to]) {
            revert PassportAlreadyExists(to);
        }
        
        if (tier == 0 || tier > uint256(PassportTier.CelestialFounder)) {
            revert InvalidTier(tier);
        }
        
        uint256 tokenId = _nextTokenId;
        _nextTokenId++;
        
        // Mint the NFT
        _safeMint(to, tokenId);
        
        // Set passport data
        passportData[tokenId] = PassportData({
            tier: PassportTier(tier),
            issuedAt: block.timestamp,
            lastUpgradeAt: block.timestamp,
            level: tierInfo[PassportTier(tier)].minLevel,
            experience: 0,
            isActive: true
        });
        
        userPassports[to] = tokenId;
        hasClaimed[to] = true;
        totalMinted++;
        
        emit PassportMinted(to, tokenId, PassportTier(tier));
    }
    
    /**
     * @notice Upgrade user's passport to higher tier
     * @param user Address of the user
     * @param newTier New tier to upgrade to
     */
    function upgradePassport(address user, uint256 newTier) external onlyRole(MINTER_ROLE) {
        uint256 tokenId = userPassports[user];
        if (tokenId == 0) {
            revert PassportNotFound(user);
        }
        
        if (newTier == 0 || newTier > uint256(PassportTier.CelestialFounder)) {
            revert InvalidTier(newTier);
        }
        
        PassportData storage passport = passportData[tokenId];
        if (!passport.isActive) {
            revert PassportInactive(tokenId);
        }
        
        PassportTier oldTier = passport.tier;
        PassportTier upgradeTier = PassportTier(newTier);
        
        // Only allow upgrades, not downgrades
        if (uint256(upgradeTier) <= uint256(oldTier)) {
            return; // No change needed
        }
        
        // Update passport data
        passport.tier = upgradeTier;
        passport.lastUpgradeAt = block.timestamp;
        
        emit PassportUpgraded(user, tokenId, oldTier, upgradeTier);
    }
    
    /**
     * @notice Update passport level and experience (called by DAO system)
     * @param user Address of the user
     * @param level New level
     * @param experience New experience amount
     */
    function updatePassportStats(
        address user,
        uint256 level,
        uint256 experience
    ) external onlyRole(DAO_ROLE) {
        uint256 tokenId = userPassports[user];
        if (tokenId == 0) {
            revert PassportNotFound(user);
        }
        
        PassportData storage passport = passportData[tokenId];
        passport.level = level;
        passport.experience = experience;
    }
    
    /**
     * @notice Deactivate passport (admin only)
     * @param user Address of the user
     * @param reason Reason for deactivation
     */
    function deactivatePassport(
        address user,
        string memory reason
    ) external onlyRole(ADMIN_ROLE) {
        uint256 tokenId = userPassports[user];
        if (tokenId == 0) {
            revert PassportNotFound(user);
        }
        
        passportData[tokenId].isActive = false;
        emit PassportDeactivated(user, tokenId, reason);
    }
    
    /**
     * @notice Reactivate passport (admin only)
     * @param user Address of the user
     */
    function reactivatePassport(address user) external onlyRole(ADMIN_ROLE) {
        uint256 tokenId = userPassports[user];
        if (tokenId == 0) {
            revert PassportNotFound(user);
        }
        
        passportData[tokenId].isActive = true;
        emit PassportReactivated(user, tokenId);
    }
    
    /**
     * @notice Get passport tier for a user
     * @param user Address of the user
     * @return tier Passport tier (0 if no passport)
     */
    function getPassportTier(address user) external view returns (uint256) {
        uint256 tokenId = userPassports[user];
        if (tokenId == 0) return 0;
        
        PassportData storage passport = passportData[tokenId];
        if (!passport.isActive) return 0;
        
        return uint256(passport.tier);
    }
    
    /**
     * @notice Get detailed passport information
     * @param user Address of the user
     */
    function getPassportInfo(address user) external view returns (
        uint256 tokenId,
        PassportTier tier,
        string memory tierName,
        uint256 issuedAt,
        uint256 lastUpgradeAt,
        uint256 level,
        uint256 experience,
        bool isActive
    ) {
        tokenId = userPassports[user];
        if (tokenId == 0) {
            return (0, PassportTier.None, "", 0, 0, 0, 0, false);
        }
        
        PassportData storage passport = passportData[tokenId];
        tier = passport.tier;
        tierName = tierInfo[tier].name;
        issuedAt = passport.issuedAt;
        lastUpgradeAt = passport.lastUpgradeAt;
        level = passport.level;
        experience = passport.experience;
        isActive = passport.isActive;
    }
    
    /**
     * @notice Get tier information
     * @param tier Passport tier
     */
    function getTierInfo(uint256 tier) external view returns (
        string memory name,
        string memory description,
        string memory imageURI,
        uint256 minLevel,
        uint256 maxLevel,
        string[] memory attributes,
        string memory color
    ) {
        if (tier == 0 || tier > uint256(PassportTier.CelestialFounder)) {
            revert InvalidTier(tier);
        }
        
        TierInfo storage info = tierInfo[PassportTier(tier)];
        return (
            info.name,
            info.description,
            info.imageURI,
            info.minLevel,
            info.maxLevel,
            info.attributes,
            info.color
        );
    }
    
    /**
     * @notice Update tier information (admin only)
     */
    function updateTierInfo(
        uint256 tier,
        string memory name,
        string memory description,
        string memory imageURI,
        string memory color,
        string[] memory attributes
    ) external onlyRole(ADMIN_ROLE) {
        if (tier == 0 || tier > uint256(PassportTier.CelestialFounder)) {
            revert InvalidTier(tier);
        }
        
        TierInfo storage info = tierInfo[PassportTier(tier)];
        info.name = name;
        info.description = description;
        info.imageURI = imageURI;
        info.color = color;
        info.attributes = attributes;
        
        emit TierInfoUpdated(PassportTier(tier), name, description);
    }
    
    /**
     * @notice Generate token URI with metadata
     * @param tokenId Token ID
     * @return JSON metadata URI
     */
    function tokenURI(uint256 tokenId) public view override returns (string memory) {
        if (_ownerOf(tokenId) == address(0)) {
            revert("ERC721: invalid token ID");
        }
        
        PassportData storage passport = passportData[tokenId];
        TierInfo storage tier = tierInfo[passport.tier];
        address owner = ownerOf(tokenId);
        
        // Create attributes array
        string memory attributes = string(abi.encodePacked(
            '{"trait_type": "Tier", "value": "', tier.name, '"},',
            '{"trait_type": "Level", "value": ', passport.level.toString(), '},',
            '{"trait_type": "Experience", "value": ', passport.experience.toString(), '},',
            '{"trait_type": "Issued At", "display_type": "date", "value": ', passport.issuedAt.toString(), '},',
            '{"trait_type": "Status", "value": "', passport.isActive ? "Active" : "Inactive", '"}'
        ));
        
        // Add tier-specific attributes
        for (uint256 i = 0; i < tier.attributes.length; i++) {
            attributes = string(abi.encodePacked(
                attributes,
                ',{"trait_type": "Benefit", "value": "', tier.attributes[i], '"}'
            ));
        }
        
        // Create metadata JSON
        string memory json = Base64.encode(
            bytes(string(abi.encodePacked(
                '{"name": "', tier.name, ' Passport #', tokenId.toString(), '",',
                '"description": "', tier.description, '",',
                '"image": "', _baseTokenURI, tier.imageURI, '",',
                '"external_url": "https://dao.yourchain.com/passport/', tokenId.toString(), '",',
                '"background_color": "', tier.color, '",',
                '"attributes": [', attributes, ']}'
            )))
        );
        
        return string(abi.encodePacked("data:application/json;base64,", json));
    }
    
    /**
     * @notice Check if user has active passport
     * @param user Address to check
     * @return hasPassport Whether user has active passport
     */
    function hasActivePassport(address user) external view returns (bool) {
        uint256 tokenId = userPassports[user];
        if (tokenId == 0) return false;
        
        return passportData[tokenId].isActive;
    }
    
    /**
     * @notice Get users by tier (for analytics)
     * @param tier Passport tier
     * @return count Number of users with this tier
     */
    function getUsersByTier(uint256 tier) public view returns (uint256 count) {
        // Note: This is a basic implementation. In production, you'd want to maintain
        // separate mappings or use events for efficient querying
        count = 0;
        for (uint256 i = 1; i < _nextTokenId; i++) {
            if (_ownerOf(i) != address(0) && uint256(passportData[i].tier) == tier && passportData[i].isActive) {
                count++;
            }
        }
    }
    
    /**
     * @notice Set base token URI (admin only)
     * @param baseURI New base URI
     */
    function setBaseTokenURI(string memory baseURI) external onlyRole(ADMIN_ROLE) {
        _baseTokenURI = baseURI;
    }
    
    /**
     * @notice Get contract statistics
     */
    function getContractStats() external view returns (
        uint256 _totalMinted,
        uint256 citizenCount,
        uint256 sentinelCount,
        uint256 celestialCount
    ) {
        _totalMinted = totalMinted;
        citizenCount = getUsersByTier(1);
        sentinelCount = getUsersByTier(2);
        celestialCount = getUsersByTier(3);
    }
    
    // Override transfer functions to make tokens soulbound (non-transferable)
    function _update(
        address to,
        uint256 tokenId,
        address auth
    ) internal override returns (address) {
        address from = _ownerOf(tokenId);

        // Allow minting (from == address(0)) but not transfers
        if (from != address(0) && to != address(0)) {
            revert SoulboundToken();
        }

        return super._update(to, tokenId, auth);
    }
    
    function approve(address, uint256) public pure override {
        revert SoulboundToken();
    }

    function setApprovalForAll(address, bool) public pure override {
        revert SoulboundToken();
    }
    
    /**
     * @notice Check if contract supports an interface
     */
    function supportsInterface(bytes4 interfaceId)
        public
        view
        override(ERC721Upgradeable, AccessControlUpgradeable)
        returns (bool)
    {
        return super.supportsInterface(interfaceId);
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