const { ethers, upgrades } = require("hardhat");

// ============================================
// 🎨 CONFIGURATION - EDIT THIS SECTION
// ============================================
const CONFIG = {
  // IPFS Base URI untuk NFT Passport images
  // Format: "ipfs://YOUR_CID/" (jangan lupa slash di akhir!)
  // Contoh: "ipfs://QmYourCIDHere/"
  IPFS_BASE_URI: "ipfs://REPLACE_WITH_YOUR_CID/",

  // DAO Token Configuration
  DAO_TOKEN: {
    name: "DAO Governance",
    symbol: "v1DAO",
    initialSupply: ethers.parseEther("1000000") // 1 million tokens
  },

  // Passport NFT Configuration
  PASSPORT_NFT: {
    name: "OnchainID Passport",
    symbol: "NID"
  },

  // Initial roles (akan di-grant ke deployer)
  DEPLOYER_AS_ADMIN: true
};

// ============================================
// 🚀 DEPLOYMENT SCRIPT
// ============================================

async function main() {
  console.log("\n🚀 Starting DAO Contracts Deployment...\n");

  const [deployer] = await ethers.getSigners();
  console.log("📍 Deploying with account:", deployer.address);
  console.log("💰 Account balance:", ethers.formatEther(await ethers.provider.getBalance(deployer.address)), "ETH\n");

  // Validasi konfigurasi
  if (CONFIG.IPFS_BASE_URI.includes("REPLACE_WITH_YOUR_CID")) {
    console.log("⚠️  WARNING: IPFS_BASE_URI belum diganti!");
    console.log("   Edit file scripts/deploy.js dan ganti IPFS_BASE_URI\n");
  }

  const deployedContracts = {};

  try {
    // ============================================
    // 1️⃣ Deploy DAOCore (UUPS Upgradeable)
    // ============================================
    console.log("1️⃣  Deploying DAOCore...");
    const DAOCore = await ethers.getContractFactory("DAOCore");
    const daoCore = await upgrades.deployProxy(
      DAOCore,
      [deployer.address], // admin
      {
        initializer: "initialize",
        kind: "uups"
      }
    );
    await daoCore.waitForDeployment();
    deployedContracts.daoCore = await daoCore.getAddress();
    console.log("   ✅ DAOCore deployed:", deployedContracts.daoCore);

    // ============================================
    // 2️⃣ Deploy PassportNFT (UUPS Upgradeable)
    // ============================================
    console.log("\n2️⃣  Deploying PassportNFT...");
    const PassportNFT = await ethers.getContractFactory("PassportNFT");
    const passportNFT = await upgrades.deployProxy(
      PassportNFT,
      [
        deployer.address,
        CONFIG.PASSPORT_NFT.name,
        CONFIG.PASSPORT_NFT.symbol,
        CONFIG.IPFS_BASE_URI
      ],
      {
        initializer: "initialize",
        kind: "uups"
      }
    );
    await passportNFT.waitForDeployment();
    deployedContracts.passportNFT = await passportNFT.getAddress();
    console.log("   ✅ PassportNFT deployed:", deployedContracts.passportNFT);
    console.log("   📦 Base URI set to:", CONFIG.IPFS_BASE_URI);

    // ============================================
    // 3️⃣ Deploy StakeManager (UUPS Upgradeable)
    // ============================================
    console.log("\n3️⃣  Deploying StakeManager...");
    const StakeManager = await ethers.getContractFactory("StakeManager");
    const stakeManager = await upgrades.deployProxy(
      StakeManager,
      [
        deployer.address,
        deployedContracts.daoCore
      ],
      {
        initializer: "initialize",
        kind: "uups"
      }
    );
    await stakeManager.waitForDeployment();
    deployedContracts.stakeManager = await stakeManager.getAddress();
    console.log("   ✅ StakeManager deployed:", deployedContracts.stakeManager);

    // ============================================
    // 4️⃣ Deploy ExperienceSystem (UUPS Upgradeable)
    // ============================================
    console.log("\n4️⃣  Deploying ExperienceSystem...");
    const ExperienceSystem = await ethers.getContractFactory("ExperienceSystem");
    const experienceSystem = await upgrades.deployProxy(
      ExperienceSystem,
      [
        deployer.address,
        deployedContracts.daoCore
      ],
      {
        initializer: "initialize",
        kind: "uups"
      }
    );
    await experienceSystem.waitForDeployment();
    deployedContracts.experienceSystem = await experienceSystem.getAddress();
    console.log("   ✅ ExperienceSystem deployed:", deployedContracts.experienceSystem);

    // ============================================
    // 5️⃣ Deploy ProposalManager (UUPS Upgradeable)
    // ============================================
    console.log("\n5️⃣  Deploying ProposalManager...");
    const ProposalManager = await ethers.getContractFactory("ProposalManager");
    const proposalManager = await upgrades.deployProxy(
      ProposalManager,
      [
        deployer.address,
        deployedContracts.daoCore
      ],
      {
        initializer: "initialize",
        kind: "uups"
      }
    );
    await proposalManager.waitForDeployment();
    deployedContracts.proposalManager = await proposalManager.getAddress();
    console.log("   ✅ ProposalManager deployed:", deployedContracts.proposalManager);

    // ============================================
    // 6️⃣ Deploy VotingSystem (UUPS Upgradeable)
    // ============================================
    console.log("\n6️⃣  Deploying VotingSystem...");
    const VotingSystem = await ethers.getContractFactory("VotingSystem");
    const votingSystem = await upgrades.deployProxy(
      VotingSystem,
      [
        deployer.address,
        deployedContracts.daoCore
      ],
      {
        initializer: "initialize",
        kind: "uups"
      }
    );
    await votingSystem.waitForDeployment();
    deployedContracts.votingSystem = await votingSystem.getAddress();
    console.log("   ✅ VotingSystem deployed:", deployedContracts.votingSystem);

    // ============================================
    // 7️⃣ Deploy GovernanceRewards (UUPS Upgradeable)
    // ============================================
    console.log("\n7️⃣  Deploying GovernanceRewards...");
    const GovernanceRewards = await ethers.getContractFactory("GovernanceRewards");
    const governanceRewards = await upgrades.deployProxy(
      GovernanceRewards,
      [
        deployer.address,
        deployedContracts.daoCore
      ],
      {
        initializer: "initialize",
        kind: "uups"
      }
    );
    await governanceRewards.waitForDeployment();
    deployedContracts.governanceRewards = await governanceRewards.getAddress();
    console.log("   ✅ GovernanceRewards deployed:", deployedContracts.governanceRewards);

    // ============================================
    // 8️⃣ Setup Contract Registry di DAOCore
    // ============================================
    console.log("\n8️⃣  Setting up contract registry...");

    // Grant DAO_ROLE ke DAOCore di semua contract
    console.log("   🔐 Granting DAO_ROLE to contracts...");
    await passportNFT.grantRole(await passportNFT.DAO_ROLE(), deployedContracts.daoCore);
    await stakeManager.grantRole(await stakeManager.DAO_ROLE(), deployedContracts.daoCore);
    await experienceSystem.grantRole(await experienceSystem.DAO_ROLE(), deployedContracts.daoCore);
    await proposalManager.grantRole(await proposalManager.DAO_ROLE(), deployedContracts.daoCore);
    await votingSystem.grantRole(await votingSystem.DAO_ROLE(), deployedContracts.daoCore);
    await governanceRewards.grantRole(await governanceRewards.DAO_ROLE(), deployedContracts.daoCore);

    // Set contract addresses di DAOCore
    console.log("   🔗 Registering contracts in DAOCore...");
    await daoCore.setStakeManager(deployedContracts.stakeManager);
    await daoCore.setExperienceSystem(deployedContracts.experienceSystem);
    await daoCore.setPassportNFT(deployedContracts.passportNFT);
    await daoCore.setProposalManager(deployedContracts.proposalManager);
    await daoCore.setVotingSystem(deployedContracts.votingSystem);
    await daoCore.setGovernanceRewards(deployedContracts.governanceRewards);

    console.log("   ✅ Contract registry setup complete!");

    // ============================================
    // 9️⃣ Grant MINTER_ROLE ke DAOCore untuk PassportNFT
    // ============================================
    console.log("\n9️⃣  Granting MINTER_ROLE to DAOCore...");
    await passportNFT.grantRole(await passportNFT.MINTER_ROLE(), deployedContracts.daoCore);
    console.log("   ✅ MINTER_ROLE granted!");

    // ============================================
    // 📋 Deployment Summary
    // ============================================
    console.log("\n" + "=".repeat(60));
    console.log("🎉 DEPLOYMENT SUCCESSFUL!");
    console.log("=".repeat(60));
    console.log("\n📦 Deployed Contracts:");
    console.log("─".repeat(60));
    Object.entries(deployedContracts).forEach(([name, address]) => {
      console.log(`   ${name.padEnd(20)} : ${address}`);
    });
    console.log("─".repeat(60));

    console.log("\n⚙️  Configuration:");
    console.log("   IPFS Base URI        :", CONFIG.IPFS_BASE_URI);
    console.log("   Passport NFT Name    :", CONFIG.PASSPORT_NFT.name);
    console.log("   Passport NFT Symbol  :", CONFIG.PASSPORT_NFT.symbol);

    console.log("\n🔐 Admin/Deployer     :", deployer.address);

    console.log("\n📝 Next Steps:");
    console.log("   1. Upload images ke IPFS dengan nama:");
    console.log("      - citizen.png");
    console.log("      - sentinel.png");
    console.log("      - celestialfounder.png");
    console.log("   2. Update IPFS_BASE_URI di script jika belum");
    console.log("   3. Verify contracts on block explorer");
    console.log("   4. Test minting passport NFT");

    // Save deployment info ke file
    const fs = require('fs');
    const deploymentInfo = {
      network: (await ethers.provider.getNetwork()).name,
      chainId: (await ethers.provider.getNetwork()).chainId.toString(),
      deployer: deployer.address,
      timestamp: new Date().toISOString(),
      contracts: deployedContracts,
      config: CONFIG
    };

    const filename = `deployment-${Date.now()}.json`;
    fs.writeFileSync(
      `./scripts/${filename}`,
      JSON.stringify(deploymentInfo, null, 2)
    );
    console.log(`\n💾 Deployment info saved to: scripts/${filename}`);
    console.log("\n" + "=".repeat(60) + "\n");

  } catch (error) {
    console.error("\n❌ Deployment failed:", error);
    throw error;
  }
}

// Execute deployment
main()
  .then(() => process.exit(0))
  .catch((error) => {
    console.error(error);
    process.exit(1);
  });
