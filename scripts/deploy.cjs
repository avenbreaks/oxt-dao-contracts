const { ethers, upgrades } = require("hardhat");
const fs = require("fs");

// ============================================
// 🎨 CONFIGURATION
// ============================================
const CONFIG = {
  IPFS_BASE_URI: "https://violet-random-thrush-499.mypinata.cloud/ipfs/bafybeiazre55pueut3u7hugyrapeaqe6ys5kwtjlbou46fuxik7yownsbu/",

  PASSPORT_NFT: {
    name: "OnchainID Passport",
    symbol: "NID"
  },

  // SubgraphConnector settings
  DATA_UPDATE_INTERVAL: 3600, // 1 hour
  MAX_DATA_AGE: 86400, // 24 hours
};

async function main() {
  console.log("\n" + "=".repeat(70));
  console.log("🚀 DAO CONTRACTS COMPLETE DEPLOYMENT");
  console.log("=".repeat(70) + "\n");

  const [deployer] = await ethers.getSigners();
  console.log("📍 Deploying with account:", deployer.address);
  console.log("💰 Account balance:", ethers.formatEther(await ethers.provider.getBalance(deployer.address)), "ETH");
  console.log("🌐 Network:", (await ethers.provider.getNetwork()).name);
  console.log("⛓️  Chain ID:", (await ethers.provider.getNetwork()).chainId.toString());
  console.log("\n" + "=".repeat(70) + "\n");

  const deployedContracts = {};

  try {
    // ============================================
    // PHASE 1: CORE DAO CONTRACTS
    // ============================================
    console.log("📦 PHASE 1: DEPLOYING CORE DAO CONTRACTS\n");

    // 1️⃣ Deploy DAOCore
    console.log("1️⃣  Deploying DAOCore...");
    const DAOCore = await ethers.getContractFactory("DAOCore");
    const emptyRegistry = {
      stakeManager: ethers.ZeroAddress,
      experienceSystem: ethers.ZeroAddress,
      passportNFT: ethers.ZeroAddress,
      proposalManager: ethers.ZeroAddress,
      votingSystem: ethers.ZeroAddress,
      governanceRewards: ethers.ZeroAddress,
      seasonManager: ethers.ZeroAddress,
      reputationSystem: ethers.ZeroAddress,
      treasuryManager: ethers.ZeroAddress,
      rewardDistributor: ethers.ZeroAddress
    };

    const daoCore = await upgrades.deployProxy(
      DAOCore,
      [deployer.address, emptyRegistry],
      { initializer: "initialize", kind: "uups" }
    );
    await daoCore.waitForDeployment();
    deployedContracts.daoCore = await daoCore.getAddress();
    console.log("   ✅ DAOCore deployed:", deployedContracts.daoCore);

    // 2️⃣ Deploy PassportNFT
    console.log("\n2️⃣  Deploying PassportNFT...");
    const PassportNFT = await ethers.getContractFactory("PassportNFT");
    const passportNFT = await upgrades.deployProxy(
      PassportNFT,
      [deployer.address, CONFIG.PASSPORT_NFT.name, CONFIG.PASSPORT_NFT.symbol, CONFIG.IPFS_BASE_URI],
      { initializer: "initialize", kind: "uups" }
    );
    await passportNFT.waitForDeployment();
    deployedContracts.passportNFT = await passportNFT.getAddress();
    console.log("   ✅ PassportNFT deployed:", deployedContracts.passportNFT);

    // 3️⃣ Deploy SubgraphConnector
    console.log("\n3️⃣  Deploying SubgraphConnector...");
    const SubgraphConnector = await ethers.getContractFactory("SubgraphConnector");
    const subgraphConnector = await upgrades.deployProxy(
      SubgraphConnector,
      [deployer.address, CONFIG.DATA_UPDATE_INTERVAL, CONFIG.MAX_DATA_AGE],
      { initializer: "initialize", kind: "uups" }
    );
    await subgraphConnector.waitForDeployment();
    deployedContracts.subgraphConnector = await subgraphConnector.getAddress();
    console.log("   ✅ SubgraphConnector deployed:", deployedContracts.subgraphConnector);

    // 4️⃣ Deploy StakeManager
    console.log("\n4️⃣  Deploying StakeManager...");
    const StakeManager = await ethers.getContractFactory("StakeManager");
    const stakeManager = await upgrades.deployProxy(
      StakeManager,
      [deployer.address, deployedContracts.daoCore, deployedContracts.subgraphConnector],
      { initializer: "initialize", kind: "uups" }
    );
    await stakeManager.waitForDeployment();
    deployedContracts.stakeManager = await stakeManager.getAddress();
    console.log("   ✅ StakeManager deployed:", deployedContracts.stakeManager);

    // 5️⃣ Deploy ExperienceSystem
    console.log("\n5️⃣  Deploying ExperienceSystem...");
    const ExperienceSystem = await ethers.getContractFactory("ExperienceSystem");
    const experienceSystem = await upgrades.deployProxy(
      ExperienceSystem,
      [deployer.address, deployedContracts.stakeManager],
      { initializer: "initialize", kind: "uups" }
    );
    await experienceSystem.waitForDeployment();
    deployedContracts.experienceSystem = await experienceSystem.getAddress();
    console.log("   ✅ ExperienceSystem deployed:", deployedContracts.experienceSystem);

    // 6️⃣ Deploy ProposalManager
    console.log("\n6️⃣  Deploying ProposalManager...");
    const ProposalManager = await ethers.getContractFactory("ProposalManager");
    const proposalManager = await upgrades.deployProxy(
      ProposalManager,
      [deployer.address, deployedContracts.stakeManager, deployedContracts.passportNFT],
      { initializer: "initialize", kind: "uups" }
    );
    await proposalManager.waitForDeployment();
    deployedContracts.proposalManager = await proposalManager.getAddress();
    console.log("   ✅ ProposalManager deployed:", deployedContracts.proposalManager);

    // 7️⃣ Deploy VotingSystem
    console.log("\n7️⃣  Deploying VotingSystem...");
    const VotingSystem = await ethers.getContractFactory("VotingSystem");
    const votingSystem = await upgrades.deployProxy(
      VotingSystem,
      [deployer.address, deployedContracts.stakeManager, deployedContracts.passportNFT, deployedContracts.proposalManager],
      { initializer: "initialize", kind: "uups" }
    );
    await votingSystem.waitForDeployment();
    deployedContracts.votingSystem = await votingSystem.getAddress();
    console.log("   ✅ VotingSystem deployed:", deployedContracts.votingSystem);

    // 8️⃣ Deploy TreasuryManager
    console.log("\n8️⃣  Deploying TreasuryManager...");
    const TreasuryManager = await ethers.getContractFactory("TreasuryManager");
    const treasuryManager = await upgrades.deployProxy(
      TreasuryManager,
      [
        deployer.address,
        deployedContracts.daoCore,
        deployedContracts.proposalManager,
        [deployer.address],
        1
      ],
      { initializer: "initialize", kind: "uups" }
    );
    await treasuryManager.waitForDeployment();
    deployedContracts.treasuryManager = await treasuryManager.getAddress();
    console.log("   ✅ TreasuryManager deployed:", deployedContracts.treasuryManager);

    // 9️⃣ Deploy GovernanceRewards
    console.log("\n9️⃣  Deploying GovernanceRewards...");
    const GovernanceRewards = await ethers.getContractFactory("GovernanceRewards");
    const governanceRewards = await upgrades.deployProxy(
      GovernanceRewards,
      [
        deployer.address,
        deployedContracts.daoCore,
        deployedContracts.treasuryManager,
        deployedContracts.stakeManager,
        deployedContracts.passportNFT
      ],
      { initializer: "initialize", kind: "uups" }
    );
    await governanceRewards.waitForDeployment();
    deployedContracts.governanceRewards = await governanceRewards.getAddress();
    console.log("   ✅ GovernanceRewards deployed:", deployedContracts.governanceRewards);

    // ============================================
    // PHASE 2: REWARDS SYSTEM CONTRACTS
    // ============================================
    console.log("\n" + "=".repeat(70));
    console.log("💰 PHASE 2: DEPLOYING REWARDS SYSTEM CONTRACTS\n");

    // 🔟 Deploy VestingManager
    console.log("🔟 Deploying VestingManager...");
    const VestingManager = await ethers.getContractFactory("VestingManager");
    const vestingManager = await upgrades.deployProxy(
      VestingManager,
      [deployer.address],
      { initializer: "initialize", kind: "uups" }
    );
    await vestingManager.waitForDeployment();
    deployedContracts.vestingManager = await vestingManager.getAddress();
    console.log("   ✅ VestingManager deployed:", deployedContracts.vestingManager);

    // 1️⃣1️⃣ Deploy RewardPoolManager
    console.log("\n1️⃣1️⃣ Deploying RewardPoolManager...");
    const RewardPoolManager = await ethers.getContractFactory("RewardPoolManager");
    const rewardPoolManager = await upgrades.deployProxy(
      RewardPoolManager,
      [deployer.address],
      { initializer: "initialize", kind: "uups" }
    );
    await rewardPoolManager.waitForDeployment();
    deployedContracts.rewardPoolManager = await rewardPoolManager.getAddress();
    console.log("   ✅ RewardPoolManager deployed:", deployedContracts.rewardPoolManager);

    // 1️⃣2️⃣ Deploy RewardDistributorV2
    console.log("\n1️⃣2️⃣ Deploying RewardDistributorV2...");
    const RewardDistributorV2 = await ethers.getContractFactory("RewardDistributorV2");
    const rewardDistributorV2 = await upgrades.deployProxy(
      RewardDistributorV2,
      [
        deployer.address,
        deployedContracts.vestingManager,
        deployedContracts.rewardPoolManager
      ],
      { initializer: "initialize", kind: "uups" }
    );
    await rewardDistributorV2.waitForDeployment();
    deployedContracts.rewardDistributorV2 = await rewardDistributorV2.getAddress();
    console.log("   ✅ RewardDistributorV2 deployed:", deployedContracts.rewardDistributorV2);

    // ============================================
    // PHASE 3: SETUP & CONFIGURATION
    // ============================================
    console.log("\n" + "=".repeat(70));
    console.log("⚙️  PHASE 3: SETUP & CONFIGURATION\n");

    // Setup DAOCore Registry
    console.log("🔗 Setting up DAOCore contract registry...");
    await (await daoCore.updateContract("stakeManager", deployedContracts.stakeManager)).wait();
    console.log("   ✅ StakeManager registered");

    await (await daoCore.updateContract("experienceSystem", deployedContracts.experienceSystem)).wait();
    console.log("   ✅ ExperienceSystem registered");

    await (await daoCore.updateContract("passportNFT", deployedContracts.passportNFT)).wait();
    console.log("   ✅ PassportNFT registered");

    await (await daoCore.updateContract("proposalManager", deployedContracts.proposalManager)).wait();
    console.log("   ✅ ProposalManager registered");

    await (await daoCore.updateContract("votingSystem", deployedContracts.votingSystem)).wait();
    console.log("   ✅ VotingSystem registered");

    console.log("   ⚠️  Note: GovernanceRewards not supported in updateContract()");

    // Grant DAO_ROLE to DAOCore
    console.log("\n🔐 Granting DAO_ROLE to DAOCore...");
    const DAO_ROLE = await passportNFT.DAO_ROLE();

    await (await passportNFT.grantRole(DAO_ROLE, deployedContracts.daoCore)).wait();
    console.log("   ✅ PassportNFT");

    await (await stakeManager.grantRole(DAO_ROLE, deployedContracts.daoCore)).wait();
    console.log("   ✅ StakeManager");

    await (await experienceSystem.grantRole(DAO_ROLE, deployedContracts.daoCore)).wait();
    console.log("   ✅ ExperienceSystem");

    await (await proposalManager.grantRole(DAO_ROLE, deployedContracts.daoCore)).wait();
    console.log("   ✅ ProposalManager");

    await (await votingSystem.grantRole(DAO_ROLE, deployedContracts.daoCore)).wait();
    console.log("   ✅ VotingSystem");

    await (await governanceRewards.grantRole(DAO_ROLE, deployedContracts.daoCore)).wait();
    console.log("   ✅ GovernanceRewards");

    // Grant MINTER_ROLE to DAOCore
    console.log("\n🔐 Granting MINTER_ROLE to DAOCore...");
    const MINTER_ROLE = await passportNFT.MINTER_ROLE();
    await (await passportNFT.grantRole(MINTER_ROLE, deployedContracts.daoCore)).wait();
    console.log("   ✅ PassportNFT MINTER_ROLE granted");

    // Setup Rewards System Roles
    console.log("\n🔐 Setting up Rewards System roles...");
    const DISTRIBUTOR_ROLE = await vestingManager.DISTRIBUTOR_ROLE();
    await (await vestingManager.grantRole(DISTRIBUTOR_ROLE, deployedContracts.rewardDistributorV2)).wait();
    console.log("   ✅ VestingManager DISTRIBUTOR_ROLE");

    const POOL_MANAGER_ROLE = await rewardPoolManager.POOL_MANAGER_ROLE();
    await (await rewardPoolManager.grantRole(POOL_MANAGER_ROLE, deployedContracts.rewardDistributorV2)).wait();
    console.log("   ✅ RewardPoolManager POOL_MANAGER_ROLE");

    const DISTRIBUTOR_ROLE_V2 = await rewardDistributorV2.DISTRIBUTOR_ROLE();
    await (await rewardDistributorV2.grantRole(DISTRIBUTOR_ROLE_V2, deployer.address)).wait();
    console.log("   ✅ RewardDistributorV2 DISTRIBUTOR_ROLE (deployer)");

    // ============================================
    // DEPLOYMENT SUMMARY
    // ============================================
    console.log("\n" + "=".repeat(70));
    console.log("🎉 DEPLOYMENT SUCCESSFUL!");
    console.log("=".repeat(70));

    console.log("\n📦 DEPLOYED CONTRACTS (12 Total)\n");
    console.log("🏛️  Core DAO Contracts (9):");
    console.log("─".repeat(70));
    console.log(`   ${"1. DAOCore".padEnd(30)} : ${deployedContracts.daoCore}`);
    console.log(`   ${"2. PassportNFT".padEnd(30)} : ${deployedContracts.passportNFT}`);
    console.log(`   ${"3. SubgraphConnector".padEnd(30)} : ${deployedContracts.subgraphConnector}`);
    console.log(`   ${"4. StakeManager".padEnd(30)} : ${deployedContracts.stakeManager}`);
    console.log(`   ${"5. ExperienceSystem".padEnd(30)} : ${deployedContracts.experienceSystem}`);
    console.log(`   ${"6. ProposalManager".padEnd(30)} : ${deployedContracts.proposalManager}`);
    console.log(`   ${"7. VotingSystem".padEnd(30)} : ${deployedContracts.votingSystem}`);
    console.log(`   ${"8. TreasuryManager".padEnd(30)} : ${deployedContracts.treasuryManager}`);
    console.log(`   ${"9. GovernanceRewards".padEnd(30)} : ${deployedContracts.governanceRewards}`);

    console.log("\n💰 Rewards System Contracts (3):");
    console.log("─".repeat(70));
    console.log(`   ${"10. VestingManager".padEnd(30)} : ${deployedContracts.vestingManager}`);
    console.log(`   ${"11. RewardPoolManager".padEnd(30)} : ${deployedContracts.rewardPoolManager}`);
    console.log(`   ${"12. RewardDistributorV2".padEnd(30)} : ${deployedContracts.rewardDistributorV2}`);

    console.log("\n⚙️  CONFIGURATION:");
    console.log("─".repeat(70));
    console.log("   IPFS Base URI         :", CONFIG.IPFS_BASE_URI);
    console.log("   Passport NFT Name     :", CONFIG.PASSPORT_NFT.name);
    console.log("   Passport NFT Symbol   :", CONFIG.PASSPORT_NFT.symbol);
    console.log("   Update Interval       :", CONFIG.DATA_UPDATE_INTERVAL, "seconds");
    console.log("   Max Data Age          :", CONFIG.MAX_DATA_AGE, "seconds");

    console.log("\n⚠️  PLACEHOLDER TOKENS:");
    console.log("─".repeat(70));
    console.log("   The following contracts use DAOCore as placeholder token:");
    console.log("   • StakeManager.stakingToken");
    console.log("   • TreasuryManager.primaryToken");
    console.log("   • GovernanceRewards.rewardToken");
    console.log("   ⚠️  Deploy proper ERC20 tokens and update these addresses!");

    console.log("\n📝 NEXT STEPS:");
    console.log("─".repeat(70));
    console.log("   1. Verify contracts on Etherscan:");
    console.log("      npx hardhat run scripts/verify.cjs --network sepolia");
    console.log("\n   2. Deploy ERC20 tokens for:");
    console.log("      • Staking token");
    console.log("      • Governance/Reward token");
    console.log("\n   3. Update contract references with real tokens");
    console.log("\n   4. Configure SubgraphConnector endpoint");
    console.log("\n   5. Create reward pools and fund them");
    console.log("\n   6. Test complete DAO workflow");

    // Save deployment info
    const deploymentInfo = {
      network: (await ethers.provider.getNetwork()).name,
      chainId: (await ethers.provider.getNetwork()).chainId.toString(),
      deployer: deployer.address,
      timestamp: new Date().toISOString(),
      deploymentDate: new Date().toISOString().split('T')[0],
      contracts: {
        core: {
          daoCore: deployedContracts.daoCore,
          passportNFT: deployedContracts.passportNFT,
          subgraphConnector: deployedContracts.subgraphConnector,
          stakeManager: deployedContracts.stakeManager,
          experienceSystem: deployedContracts.experienceSystem,
          proposalManager: deployedContracts.proposalManager,
          votingSystem: deployedContracts.votingSystem,
          treasuryManager: deployedContracts.treasuryManager,
          governanceRewards: deployedContracts.governanceRewards
        },
        rewards: {
          vestingManager: deployedContracts.vestingManager,
          rewardPoolManager: deployedContracts.rewardPoolManager,
          rewardDistributorV2: deployedContracts.rewardDistributorV2
        }
      },
      config: CONFIG,
      totalContracts: 12,
      placeholderTokens: {
        note: "Using DAOCore as placeholder - deploy proper tokens!",
        stakingToken: deployedContracts.daoCore,
        primaryToken: deployedContracts.daoCore,
        rewardToken: deployedContracts.daoCore
      }
    };

    const filename = `deployment-${(await ethers.provider.getNetwork()).name}-${Date.now()}.json`;
    fs.writeFileSync(
      `./scripts/${filename}`,
      JSON.stringify(deploymentInfo, null, 2)
    );

    // Also save as latest
    fs.writeFileSync(
      `./scripts/deployment-latest.json`,
      JSON.stringify(deploymentInfo, null, 2)
    );

    console.log(`\n💾 Deployment info saved to:`);
    console.log(`   • scripts/${filename}`);
    console.log(`   • scripts/deployment-latest.json`);
    console.log("\n" + "=".repeat(70) + "\n");

  } catch (error) {
    console.error("\n" + "=".repeat(70));
    console.error("❌ DEPLOYMENT FAILED");
    console.error("=".repeat(70));
    console.error("\nError:", error.message);
    console.error("\n" + "=".repeat(70) + "\n");
    throw error;
  }
}

main()
  .then(() => process.exit(0))
  .catch((error) => {
    console.error(error);
    process.exit(1);
  });
