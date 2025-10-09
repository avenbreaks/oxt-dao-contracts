const hre = require("hardhat");
const fs = require("fs");

// Load latest deployment info
let deploymentInfo;
try {
  deploymentInfo = JSON.parse(
    fs.readFileSync("./scripts/deployment-latest.json", "utf8")
  );
} catch (error) {
  console.error("❌ Error: deployment-latest.json not found!");
  console.error("   Please run deployment first: npx hardhat run scripts/deploy.cjs --network sepolia");
  process.exit(1);
}

async function main() {
  console.log("\n" + "=".repeat(70));
  console.log("🔍 CONTRACT VERIFICATION ON ETHERSCAN");
  console.log("=".repeat(70) + "\n");

  console.log("📍 Network:", hre.network.name);
  console.log("⛓️  Chain ID:", deploymentInfo.chainId);
  console.log("📅 Deployment:", deploymentInfo.deploymentDate);
  console.log("\n" + "=".repeat(70) + "\n");

  const results = {
    verified: [],
    alreadyVerified: [],
    failed: []
  };

  /**
   * Verify a single contract
   */
  const verifyContract = async (name, address, contractPath) => {
    console.log(`🔍 Verifying ${name}...`);
    console.log(`   Address: ${address}`);

    try {
      await hre.run("verify:verify", {
        address: address,
        constructorArguments: [],
        contract: contractPath
      });
      console.log(`   ✅ ${name} verified successfully\n`);
      results.verified.push({ name, address });
    } catch (error) {
      if (error.message.includes("Already Verified")) {
        console.log(`   ℹ️  ${name} already verified\n`);
        results.alreadyVerified.push({ name, address });
      } else {
        const errorMsg = error.message.split('\n')[0].substring(0, 100);
        console.log(`   ❌ ${name} verification failed`);
        console.log(`   Error: ${errorMsg}...\n`);
        results.failed.push({ name, address, error: errorMsg });
      }
    }
  };

  try {
    // ============================================
    // PHASE 1: CORE DAO CONTRACTS
    // ============================================
    console.log("🏛️  PHASE 1: VERIFYING CORE DAO CONTRACTS\n");

    await verifyContract(
      "DAOCore",
      deploymentInfo.contracts.core.daoCore,
      "contracts/DAOCore.sol:DAOCore"
    );

    await verifyContract(
      "PassportNFT",
      deploymentInfo.contracts.core.passportNFT,
      "contracts/PassportNFT.sol:PassportNFT"
    );

    await verifyContract(
      "SubgraphConnector",
      deploymentInfo.contracts.core.subgraphConnector,
      "contracts/SubgraphConnector.sol:SubgraphConnector"
    );

    await verifyContract(
      "StakeManager",
      deploymentInfo.contracts.core.stakeManager,
      "contracts/StakeManager.sol:StakeManager"
    );

    await verifyContract(
      "ExperienceSystem",
      deploymentInfo.contracts.core.experienceSystem,
      "contracts/ExperienceSystem.sol:ExperienceSystem"
    );

    await verifyContract(
      "ProposalManager",
      deploymentInfo.contracts.core.proposalManager,
      "contracts/ProposalManager.sol:ProposalManager"
    );

    await verifyContract(
      "VotingSystem",
      deploymentInfo.contracts.core.votingSystem,
      "contracts/VotingSystem.sol:VotingSystem"
    );

    await verifyContract(
      "TreasuryManager",
      deploymentInfo.contracts.core.treasuryManager,
      "contracts/TreasuryManager.sol:TreasuryManager"
    );

    await verifyContract(
      "GovernanceRewards",
      deploymentInfo.contracts.core.governanceRewards,
      "contracts/GovernanceRewards.sol:GovernanceRewards"
    );

    // ============================================
    // PHASE 2: REWARDS SYSTEM CONTRACTS
    // ============================================
    console.log("=".repeat(70));
    console.log("💰 PHASE 2: VERIFYING REWARDS SYSTEM CONTRACTS\n");

    await verifyContract(
      "VestingManager",
      deploymentInfo.contracts.rewards.vestingManager,
      "contracts/rewards/VestingManager.sol:VestingManager"
    );

    await verifyContract(
      "RewardPoolManager",
      deploymentInfo.contracts.rewards.rewardPoolManager,
      "contracts/rewards/RewardPoolManager.sol:RewardPoolManager"
    );

    await verifyContract(
      "RewardDistributorV2",
      deploymentInfo.contracts.rewards.rewardDistributorV2,
      "contracts/rewards/RewardDistributorV2.sol:RewardDistributorV2"
    );

    // ============================================
    // VERIFICATION SUMMARY
    // ============================================
    console.log("=".repeat(70));
    console.log("📊 VERIFICATION SUMMARY");
    console.log("=".repeat(70));

    const totalContracts = results.verified.length + results.alreadyVerified.length + results.failed.length;

    console.log(`\n📦 Total Contracts: ${totalContracts}`);
    console.log(`   ✅ Newly Verified:     ${results.verified.length}`);
    console.log(`   ℹ️  Already Verified:  ${results.alreadyVerified.length}`);
    console.log(`   ❌ Failed:             ${results.failed.length}`);

    if (results.verified.length > 0) {
      console.log("\n✅ Newly Verified Contracts:");
      console.log("─".repeat(70));
      results.verified.forEach(({ name, address }) => {
        console.log(`   ${name.padEnd(25)} : ${address}`);
      });
    }

    if (results.alreadyVerified.length > 0) {
      console.log("\nℹ️  Already Verified Contracts:");
      console.log("─".repeat(70));
      results.alreadyVerified.forEach(({ name, address }) => {
        console.log(`   ${name.padEnd(25)} : ${address}`);
      });
    }

    if (results.failed.length > 0) {
      console.log("\n❌ Failed Verifications:");
      console.log("─".repeat(70));
      results.failed.forEach(({ name, error }) => {
        console.log(`   ${name.padEnd(25)} : ${error}...`);
      });
      console.log("\n⚠️  Note: Failed verifications may be due to:");
      console.log("   • Contract not yet indexed by Etherscan (wait a few minutes)");
      console.log("   • Network issues");
      console.log("   • Invalid ETHERSCAN_API_KEY in .env");
    }

    // ============================================
    // ETHERSCAN LINKS
    // ============================================
    console.log("\n" + "=".repeat(70));
    console.log("🔗 ETHERSCAN LINKS");
    console.log("=".repeat(70));

    const explorerBase = hre.network.name === "sepolia"
      ? "https://sepolia.etherscan.io/address"
      : "https://etherscan.io/address";

    console.log("\n🏛️  Core DAO Contracts:");
    console.log("─".repeat(70));
    Object.entries(deploymentInfo.contracts.core).forEach(([name, address]) => {
      const displayName = name.charAt(0).toUpperCase() + name.slice(1);
      console.log(`   ${displayName.padEnd(20)} : ${explorerBase}/${address}#code`);
    });

    console.log("\n💰 Rewards System Contracts:");
    console.log("─".repeat(70));
    Object.entries(deploymentInfo.contracts.rewards).forEach(([name, address]) => {
      const displayName = name.charAt(0).toUpperCase() + name.slice(1);
      console.log(`   ${displayName.padEnd(20)} : ${explorerBase}/${address}#code`);
    });

    // ============================================
    // SAVE VERIFICATION RESULTS
    // ============================================
    const verificationResults = {
      network: deploymentInfo.network,
      chainId: deploymentInfo.chainId,
      timestamp: new Date().toISOString(),
      verificationDate: new Date().toISOString().split('T')[0],
      summary: {
        total: totalContracts,
        verified: results.verified.length,
        alreadyVerified: results.alreadyVerified.length,
        failed: results.failed.length
      },
      results: results,
      contracts: deploymentInfo.contracts
    };

    const filename = `verification-${deploymentInfo.network}-${Date.now()}.json`;
    fs.writeFileSync(
      `./scripts/${filename}`,
      JSON.stringify(verificationResults, null, 2)
    );

    fs.writeFileSync(
      `./scripts/verification-latest.json`,
      JSON.stringify(verificationResults, null, 2)
    );

    console.log("\n💾 Verification results saved to:");
    console.log(`   • scripts/${filename}`);
    console.log(`   • scripts/verification-latest.json`);

    // Final message
    console.log("\n" + "=".repeat(70));
    if (results.failed.length === 0) {
      console.log("✅ ALL CONTRACTS VERIFIED SUCCESSFULLY!");
    } else {
      console.log("⚠️  VERIFICATION COMPLETED WITH SOME FAILURES");
      console.log(`   Please review the ${results.failed.length} failed contract(s) above.`);
    }
    console.log("=".repeat(70) + "\n");

  } catch (error) {
    console.error("\n" + "=".repeat(70));
    console.error("❌ VERIFICATION PROCESS FAILED");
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
