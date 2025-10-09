// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "@openzeppelin/contracts-upgradeable/token/ERC721/ERC721Upgradeable.sol";
import "@openzeppelin/contracts-upgradeable/token/ERC721/extensions/ERC721EnumerableUpgradeable.sol";
import "@openzeppelin/contracts-upgradeable/access/AccessControlUpgradeable.sol";
import "@openzeppelin/contracts-upgradeable/utils/PausableUpgradeable.sol";
import "@openzeppelin/contracts-upgradeable/proxy/utils/UUPSUpgradeable.sol";
import "@openzeppelin/contracts/utils/Strings.sol";
import "@openzeppelin/contracts/utils/Base64.sol";

contract SeasonNFT is
    ERC721Upgradeable,
    ERC721EnumerableUpgradeable,
    AccessControlUpgradeable,
    PausableUpgradeable,
    UUPSUpgradeable
{
    using Strings for uint256;
    
    bytes32 public constant ADMIN_ROLE = keccak256("ADMIN_ROLE");
    bytes32 public constant MINTER_ROLE = keccak256("MINTER_ROLE");
    bytes32 public constant SEASON_MANAGER_ROLE = keccak256("SEASON_MANAGER_ROLE");
    bytes32 public constant UPGRADER_ROLE = keccak256("UPGRADER_ROLE");
    
    // Medal types
    enum MedalType {
        None,           // 0
        PolarisVoter,   // 1 - Top 100 voters
        PolarisValidator, // 2 - Top 10 validators
        CelestialLegend, // 3 - Exceptional achievements
        SeasonChampion,  // 4 - Season winner
        GovernanceHero,  // 5 - Outstanding governance participation
        CommunityBuilder // 6 - Community contributions
    }
    
    // Rarity levels
    enum Rarity {
        Common,     // 0 - Bronze tier
        Uncommon,   // 1 - Silver tier  
        Rare,       // 2 - Gold tier
        Epic,       // 3 - Platinum tier
        Legendary   // 4 - Diamond tier
    }
    
    // Structs
    struct Medal {
        uint256 tokenId;
        MedalType medalType;
        Rarity rarity;
        uint256 season;
        uint256 rank;           // Position in leaderboard
        uint256 score;          // Achievement score
        string achievement;     // Description of achievement
        uint256 mintedAt;
        bool isTransferable;
        string customMetadata;
    }
    
    struct SeasonInfo {
        uint256 seasonNumber;
        string seasonName;
        uint256 startTime;
        uint256 endTime;
        uint256 totalMedals;
        uint256 maxSupplyPerType;
        bool isActive;
        string themeURI;
    }
    
    struct MedalTypeInfo {
        string name;
        string description;
        string imageBaseURI;
        uint256 maxSupply;
        uint256 currentSupply;
        bool isTransferable;
        Rarity defaultRarity;
        uint256 minScore;
        string[] attributes;
    }
    
    // State variables
    uint256 private _tokenIdCounter;
    
    mapping(uint256 => Medal) public medals;
    mapping(uint256 => SeasonInfo) public seasons;
    mapping(MedalType => MedalTypeInfo) public medalTypeInfo;
    mapping(address => mapping(uint256 => uint256[])) public userSeasonMedals; // user => season => tokenIds
    mapping(uint256 => mapping(MedalType => uint256)) public seasonMedalCounts; // season => medalType => count
    mapping(address => uint256) public userTotalMedals;
    
    uint256 public currentSeason;
    uint256 public totalSeasonsCreated;
    string private _baseTokenURI;
    
    // Medal supply limits
    mapping(MedalType => mapping(uint256 => uint256)) public seasonMedalLimits; // medalType => season => limit
    
    // Events
    event MedalMinted(
        address indexed recipient,
        uint256 indexed tokenId,
        MedalType medalType,
        uint256 indexed season,
        uint256 rank,
        Rarity rarity
    );
    event SeasonCreated(uint256 indexed seasonNumber, string seasonName, uint256 startTime, uint256 endTime);
    event SeasonEnded(uint256 indexed seasonNumber, uint256 totalMedals);
    event MedalTypeUpdated(MedalType indexed medalType, string name, uint256 maxSupply);
    event TransferabilityChanged(uint256 indexed tokenId, bool isTransferable);
    
    // Custom errors
    error SeasonNotActive(uint256 season);
    error SeasonAlreadyExists(uint256 season);
    error InvalidMedalType(uint256 medalType);
    error MedalSupplyExceeded(MedalType medalType, uint256 season);
    error InsufficientScore(uint256 provided, uint256 required);
    error InvalidRank(uint256 rank);
    error MedalNotTransferable(uint256 tokenId);
    error SeasonNotFound(uint256 season);
    error UnauthorizedMinter(address minter);
    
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
        __ERC721Enumerable_init();
        __AccessControl_init();
        __Pausable_init();
        __UUPSUpgradeable_init();
        
        _grantRole(DEFAULT_ADMIN_ROLE, admin);
        _grantRole(ADMIN_ROLE, admin);
        _grantRole(MINTER_ROLE, admin);
        _grantRole(UPGRADER_ROLE, admin);
        
        _baseTokenURI = baseURI;
        _tokenIdCounter = 1; // Start from token ID 1
        
        _initializeMedalTypes();
        _createInitialSeason();
    }
    
    /**
     * @notice Initialize medal type configurations
     */
    function _initializeMedalTypes() internal {
        // Polaris Voter Medal - Top 100 voters
        medalTypeInfo[MedalType.PolarisVoter] = MedalTypeInfo({
            name: "Polaris Voter",
            description: "Awarded to top 100 most active voters in the season",
            imageBaseURI: "polaris-voter/",
            maxSupply: 100,
            currentSupply: 0,
            isTransferable: true,
            defaultRarity: Rarity.Rare,
            minScore: 10, // Minimum 10 votes
            attributes: new string[](3)
        });
        medalTypeInfo[MedalType.PolarisVoter].attributes[0] = "Top Voter";
        medalTypeInfo[MedalType.PolarisVoter].attributes[1] = "Governance Active";
        medalTypeInfo[MedalType.PolarisVoter].attributes[2] = "Season Achievement";
        
        // Polaris Validator Medal - Top 10 validators
        medalTypeInfo[MedalType.PolarisValidator] = MedalTypeInfo({
            name: "Polaris Validator",
            description: "Awarded to top 10 validators with best performance",
            imageBaseURI: "polaris-validator/",
            maxSupply: 10,
            currentSupply: 0,
            isTransferable: true,
            defaultRarity: Rarity.Epic,
            minScore: 95, // Minimum 95% uptime
            attributes: new string[](4)
        });
        medalTypeInfo[MedalType.PolarisValidator].attributes[0] = "Top Validator";
        medalTypeInfo[MedalType.PolarisValidator].attributes[1] = "High Performance";
        medalTypeInfo[MedalType.PolarisValidator].attributes[2] = "Network Security";
        medalTypeInfo[MedalType.PolarisValidator].attributes[3] = "Season Achievement";
        
        // Celestial Legend - Ultra rare achievements
        medalTypeInfo[MedalType.CelestialLegend] = MedalTypeInfo({
            name: "Celestial Legend",
            description: "Legendary achievement for exceptional contributions",
            imageBaseURI: "celestial-legend/",
            maxSupply: 1,
            currentSupply: 0,
            isTransferable: false, // Soul-bound
            defaultRarity: Rarity.Legendary,
            minScore: 1000, // Very high threshold
            attributes: new string[](5)
        });
        medalTypeInfo[MedalType.CelestialLegend].attributes[0] = "Legendary";
        medalTypeInfo[MedalType.CelestialLegend].attributes[1] = "Exceptional";
        medalTypeInfo[MedalType.CelestialLegend].attributes[2] = "Soul-bound";
        medalTypeInfo[MedalType.CelestialLegend].attributes[3] = "One of One";
        medalTypeInfo[MedalType.CelestialLegend].attributes[4] = "Hall of Fame";
        
        // Season Champion - #1 overall
        medalTypeInfo[MedalType.SeasonChampion] = MedalTypeInfo({
            name: "Season Champion",
            description: "The ultimate season winner across all categories",
            imageBaseURI: "season-champion/",
            maxSupply: 1,
            currentSupply: 0,
            isTransferable: true,
            defaultRarity: Rarity.Legendary,
            minScore: 500,
            attributes: new string[](4)
        });
        medalTypeInfo[MedalType.SeasonChampion].attributes[0] = "Champion";
        medalTypeInfo[MedalType.SeasonChampion].attributes[1] = "Season Winner";
        medalTypeInfo[MedalType.SeasonChampion].attributes[2] = "Ultimate Achievement";
        medalTypeInfo[MedalType.SeasonChampion].attributes[3] = "Legendary Status";
    }
    
    /**
     * @notice Create initial season
     */
    function _createInitialSeason() internal {
        currentSeason = 1;
        totalSeasonsCreated = 1;
        
        seasons[1] = SeasonInfo({
            seasonNumber: 1,
            seasonName: "Genesis Season",
            startTime: block.timestamp,
            endTime: block.timestamp + 90 days, // 3 months
            totalMedals: 0,
            maxSupplyPerType: 100,
            isActive: true,
            themeURI: "genesis-theme/"
        });
        
        // Set medal limits for this season
        seasonMedalLimits[MedalType.PolarisVoter][1] = 100;
        seasonMedalLimits[MedalType.PolarisValidator][1] = 10;
        seasonMedalLimits[MedalType.CelestialLegend][1] = 1;
        seasonMedalLimits[MedalType.SeasonChampion][1] = 1;
        
        emit SeasonCreated(1, "Genesis Season", block.timestamp, block.timestamp + 90 days);
    }
    
    /**
     * @notice Mint medal to recipient
     * @param recipient Address to receive the medal
     * @param medalType Type of medal to mint
     * @param season Season number
     * @param rank Rank/position achieved
     * @param score Achievement score
     * @param achievement Description of achievement
     * @param rarity Medal rarity (optional, uses default if 0)
     */
    function mintMedal(
        address recipient,
        MedalType medalType,
        uint256 season,
        uint256 rank,
        uint256 score,
        string memory achievement,
        Rarity rarity
    ) public onlyRole(MINTER_ROLE) whenNotPaused returns (uint256) {
        // Validate inputs
        if (uint256(medalType) == 0 || uint256(medalType) > uint256(MedalType.CommunityBuilder)) {
            revert InvalidMedalType(uint256(medalType));
        }
        
        if (seasons[season].seasonNumber == 0) {
            revert SeasonNotFound(season);
        }
        
        // Check medal supply limits
        uint256 currentTypeCount = seasonMedalCounts[season][medalType];
        uint256 maxSupply = seasonMedalLimits[medalType][season];
        
        if (currentTypeCount >= maxSupply) {
            revert MedalSupplyExceeded(medalType, season);
        }
        
        // Check minimum score requirement
        MedalTypeInfo storage typeInfo = medalTypeInfo[medalType];
        if (score < typeInfo.minScore) {
            revert InsufficientScore(score, typeInfo.minScore);
        }
        
        // Use default rarity if not specified
        if (uint256(rarity) == 0) {
            rarity = typeInfo.defaultRarity;
        }
        
        // Mint the NFT
        uint256 tokenId = _tokenIdCounter;
        unchecked { ++_tokenIdCounter; }
        
        _safeMint(recipient, tokenId);
        
        // Set medal data
        medals[tokenId] = Medal({
            tokenId: tokenId,
            medalType: medalType,
            rarity: rarity,
            season: season,
            rank: rank,
            score: score,
            achievement: achievement,
            mintedAt: block.timestamp,
            isTransferable: typeInfo.isTransferable,
            customMetadata: ""
        });
        
        // Update tracking data
        userSeasonMedals[recipient][season].push(tokenId);
        userTotalMedals[recipient]++;
        seasonMedalCounts[season][medalType]++;
        seasons[season].totalMedals++;
        typeInfo.currentSupply++;
        
        emit MedalMinted(recipient, tokenId, medalType, season, rank, rarity);
        
        return tokenId;
    }
    
    /**
     * @notice Batch mint medals (for season end distribution)
     * @param recipients Array of recipient addresses
     * @param medalTypes Array of medal types
     * @param season Season number
     * @param ranks Array of ranks
     * @param scores Array of scores
     * @param achievements Array of achievement descriptions
     */
    function batchMintMedals(
        address[] memory recipients,
        MedalType[] memory medalTypes,
        uint256 season,
        uint256[] memory ranks,
        uint256[] memory scores,
        string[] memory achievements
    ) external onlyRole(MINTER_ROLE) whenNotPaused {
        uint256 length = recipients.length;
        
        require(
            length == medalTypes.length &&
            length == ranks.length &&
            length == scores.length &&
            length == achievements.length,
            "Array length mismatch"
        );
        
        for (uint256 i = 0; i < length; i++) {
            mintMedal(
                recipients[i],
                medalTypes[i],
                season,
                ranks[i],
                scores[i],
                achievements[i],
                Rarity(0) // Use default rarity
            );
        }
    }
    
    /**
     * @notice Create new season
     * @param seasonName Name of the new season
     * @param duration Duration in seconds
     * @param themeURI Theme URI for season assets
     */
    function createNewSeason(
        string memory seasonName,
        uint256 duration,
        string memory themeURI
    ) external onlyRole(ADMIN_ROLE) {
        // End current season if active
        if (seasons[currentSeason].isActive) {
            endCurrentSeason();
        }
        
        uint256 newSeasonNumber = totalSeasonsCreated + 1;
        
        if (seasons[newSeasonNumber].seasonNumber != 0) {
            revert SeasonAlreadyExists(newSeasonNumber);
        }
        
        // Create new season
        seasons[newSeasonNumber] = SeasonInfo({
            seasonNumber: newSeasonNumber,
            seasonName: seasonName,
            startTime: block.timestamp,
            endTime: block.timestamp + duration,
            totalMedals: 0,
            maxSupplyPerType: 100,
            isActive: true,
            themeURI: themeURI
        });
        
        // Set default medal limits
        seasonMedalLimits[MedalType.PolarisVoter][newSeasonNumber] = 100;
        seasonMedalLimits[MedalType.PolarisValidator][newSeasonNumber] = 10;
        seasonMedalLimits[MedalType.CelestialLegend][newSeasonNumber] = 1;
        seasonMedalLimits[MedalType.SeasonChampion][newSeasonNumber] = 1;
        seasonMedalLimits[MedalType.GovernanceHero][newSeasonNumber] = 5;
        seasonMedalLimits[MedalType.CommunityBuilder][newSeasonNumber] = 20;
        
        currentSeason = newSeasonNumber;
        totalSeasonsCreated++;
        
        emit SeasonCreated(newSeasonNumber, seasonName, block.timestamp, block.timestamp + duration);
    }
    
    /**
     * @notice End current season
     */
    function endCurrentSeason() public onlyRole(ADMIN_ROLE) {
        SeasonInfo storage season = seasons[currentSeason];
        season.isActive = false;
        season.endTime = block.timestamp;
        
        emit SeasonEnded(currentSeason, season.totalMedals);
    }
    
    /**
     * @notice Generate token URI with dynamic metadata
     * @param tokenId Token ID
     * @return JSON metadata URI
     */
    function tokenURI(uint256 tokenId) public view override returns (string memory) {
        _requireOwned(tokenId);
        
        Medal storage medal = medals[tokenId];
        MedalTypeInfo storage typeInfo = medalTypeInfo[medal.medalType];
        SeasonInfo storage seasonInfo = seasons[medal.season];
        
        // Get rarity name
        string memory rarityName = _getRarityName(medal.rarity);
        string memory medalTypeName = typeInfo.name;
        
        // Create attributes array
        string memory attributes = string(abi.encodePacked(
            '{"trait_type": "Medal Type", "value": "', medalTypeName, '"},',
            '{"trait_type": "Rarity", "value": "', rarityName, '"},',
            '{"trait_type": "Season", "value": "', seasonInfo.seasonName, '"},',
            '{"trait_type": "Season Number", "value": ', medal.season.toString(), '},',
            '{"trait_type": "Rank", "value": ', medal.rank.toString(), '},',
            '{"trait_type": "Score", "value": ', medal.score.toString(), '},',
            '{"trait_type": "Minted Date", "display_type": "date", "value": ', medal.mintedAt.toString(), '},',
            '{"trait_type": "Transferable", "value": "', medal.isTransferable ? "Yes" : "No", '"}'
        ));
        
        // Add medal type specific attributes
        for (uint256 i = 0; i < typeInfo.attributes.length; i++) {
            attributes = string(abi.encodePacked(
                attributes,
                ',{"trait_type": "Attribute", "value": "', typeInfo.attributes[i], '"}'
            ));
        }
        
        // Create image URI
        string memory imageURI = string(abi.encodePacked(
            _baseTokenURI,
            seasonInfo.themeURI,
            typeInfo.imageBaseURI,
            rarityName,
            ".png"
        ));
        
        // Create metadata JSON
        string memory json = Base64.encode(
            bytes(string(abi.encodePacked(
                '{"name": "', medalTypeName, ' #', tokenId.toString(), ' - ', seasonInfo.seasonName, '",',
                '"description": "', typeInfo.description, ' Achievement: ', medal.achievement, '",',
                '"image": "', imageURI, '",',
                '"external_url": "https://dao.yourchain.com/medals/', tokenId.toString(), '",',
                '"background_color": "', _getRarityColor(medal.rarity), '",',
                '"attributes": [', attributes, ']}'
            )))
        );
        
        return string(abi.encodePacked("data:application/json;base64,", json));
    }
    
    /**
     * @notice Get rarity name string
     */
    function _getRarityName(Rarity rarity) internal pure returns (string memory) {
        if (rarity == Rarity.Common) return "Common";
        if (rarity == Rarity.Uncommon) return "Uncommon";
        if (rarity == Rarity.Rare) return "Rare";
        if (rarity == Rarity.Epic) return "Epic";
        if (rarity == Rarity.Legendary) return "Legendary";
        return "Unknown";
    }
    
    /**
     * @notice Get rarity color
     */
    function _getRarityColor(Rarity rarity) internal pure returns (string memory) {
        if (rarity == Rarity.Common) return "CD7F32";      // Bronze
        if (rarity == Rarity.Uncommon) return "C0C0C0";    // Silver
        if (rarity == Rarity.Rare) return "FFD700";        // Gold
        if (rarity == Rarity.Epic) return "E5E4E2";        // Platinum
        if (rarity == Rarity.Legendary) return "B9F2FF";   // Diamond
        return "FFFFFF";
    }
    
    /**
     * @notice Get user's medals for a season
     * @param user Address of the user
     * @param season Season number
     * @return tokenIds Array of token IDs
     */
    function getUserSeasonMedals(address user, uint256 season) external view returns (uint256[] memory) {
        return userSeasonMedals[user][season];
    }
    
    /**
     * @notice Get medal details
     * @param tokenId Token ID
     */
    function getMedalDetails(uint256 tokenId) external view returns (
        MedalType medalType,
        Rarity rarity,
        uint256 season,
        uint256 rank,
        uint256 score,
        string memory achievement,
        uint256 mintedAt,
        bool isTransferable
    ) {
        Medal storage medal = medals[tokenId];
        return (
            medal.medalType,
            medal.rarity,
            medal.season,
            medal.rank,
            medal.score,
            medal.achievement,
            medal.mintedAt,
            medal.isTransferable
        );
    }
    
    /**
     * @notice Get season information
     * @param season Season number
     */
    function getSeasonInfo(uint256 season) external view returns (
        string memory seasonName,
        uint256 startTime,
        uint256 endTime,
        uint256 totalMedals,
        bool isActive,
        string memory themeURI
    ) {
        SeasonInfo storage seasonInfo = seasons[season];
        return (
            seasonInfo.seasonName,
            seasonInfo.startTime,
            seasonInfo.endTime,
            seasonInfo.totalMedals,
            seasonInfo.isActive,
            seasonInfo.themeURI
        );
    }
    
    /**
     * @notice Override update hook to respect transferability
     */
    function _update(
        address to,
        uint256 tokenId,
        address auth
    ) internal override(ERC721Upgradeable, ERC721EnumerableUpgradeable) returns (address) {
        address from = _ownerOf(tokenId);

        // Check transferability (allow minting from == address(0))
        if (from != address(0) && to != address(0)) {
            if (!medals[tokenId].isTransferable) {
                revert MedalNotTransferable(tokenId);
            }
        }

        return super._update(to, tokenId, auth);
    }

    /**
     * @notice Override _increaseBalance for ERC721Enumerable compatibility
     */
    function _increaseBalance(address account, uint128 value)
        internal
        override(ERC721Upgradeable, ERC721EnumerableUpgradeable)
    {
        super._increaseBalance(account, value);
    }
    
    /**
     * @notice Update medal transferability (admin only)
     * @param tokenId Token ID
     * @param isTransferable New transferability status
     */
    function updateMedalTransferability(
        uint256 tokenId,
        bool isTransferable
    ) external onlyRole(ADMIN_ROLE) {
        medals[tokenId].isTransferable = isTransferable;
        emit TransferabilityChanged(tokenId, isTransferable);
    }
    
    /**
     * @notice Update medal type information (admin only)
     */
    function updateMedalTypeInfo(
        MedalType medalType,
        string memory name,
        string memory description,
        uint256 maxSupply,
        bool isTransferable,
        Rarity defaultRarity,
        uint256 minScore
    ) external onlyRole(ADMIN_ROLE) {
        MedalTypeInfo storage typeInfo = medalTypeInfo[medalType];
        typeInfo.name = name;
        typeInfo.description = description;
        typeInfo.maxSupply = maxSupply;
        typeInfo.isTransferable = isTransferable;
        typeInfo.defaultRarity = defaultRarity;
        typeInfo.minScore = minScore;
        
        emit MedalTypeUpdated(medalType, name, maxSupply);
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
        uint256 totalTokens,
        uint256 _currentSeason,
        uint256 _totalSeasonsCreated,
        uint256 currentSeasonMedals
    ) {
        totalTokens = _tokenIdCounter - 1;
        _currentSeason = currentSeason;
        _totalSeasonsCreated = totalSeasonsCreated;
        currentSeasonMedals = seasons[currentSeason].totalMedals;
    }
    
    /**
     * @notice Check interface support
     */
    function supportsInterface(bytes4 interfaceId)
        public
        view
        override(ERC721Upgradeable, ERC721EnumerableUpgradeable, AccessControlUpgradeable)
        returns (bool)
    {
        return super.supportsInterface(interfaceId);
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