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
  process.exit(1);
}

/**
 * Get implementation address from proxy
 */
async function getImplementationAddress(proxyAddress) {
  // EIP-1967 implementation slot
  const IMPLEMENTATION_SLOT = "0x360894a13ba1a3210667c828492db98dca3e2076cc3735a920a3ca505d382bbc";

  const implHex = await hre.ethers.provider.getStorage(proxyAddress, IMPLEMENTATION_SLOT);
  const implAddress = hre.ethers.getAddress("0x" + implHex.slice(-40));

  return implAddress;
}

/**
 * Verify implementation contract
 */
async function verifyImplementation(name, proxyAddress, contractPath) {
  console.log(`\n🔍 Verifying ${name} Implementation...`);
  console.log(`   Proxy Address: ${proxyAddress}`);

  try {
    const implAddress = await getImplementationAddress(proxyAddress);
    console.log(`   Implementation Address: ${implAddress}`);

    await hre.run("verify:verify", {
      address: implAddress,
      constructorArguments: [],
      contract: contractPath
    });

    console.log(`   ✅ ${name} implementation verified`);
    return { success: true, implAddress };
  } catch (error) {
    if (error.message.includes("Already Verified")) {
      console.log(`   ℹ️  ${name} implementation already verified`);
      const implAddress = await getImplementationAddress(proxyAddress);
      return { success: true, implAddress, alreadyVerified: true };
    } else {
      console.log(`   ❌ ${name} implementation verification failed`);
      console.log(`   Error: ${error.message.split('\n')[0].substring(0, 100)}...`);
      return { success: false, error: error.message };
    }
  }
}

/**
 * Link proxy to implementation on Etherscan
 */
async function linkProxyToImplementation(proxyAddress, implAddress) {
  console.log(`\n🔗 Linking proxy to implementation...`);
  console.log(`   This needs to be done manually on Etherscan`);
  console.log(`   1. Go to: https://sepolia.etherscan.io/proxyContractChecker?a=${proxyAddress}`);
  console.log(`   2. Verify it's a proxy contract`);
  console.log(`   3. Implementation will be auto-detected: ${implAddress}`);
}

async function main() {
  console.log("\n" + "=".repeat(70));
  console.log("🔍 PROXY CONTRACT VERIFICATION (Implementation + Proxy)");
  console.log("=".repeat(70) + "\n");

  console.log("📍 Network:", hre.network.name);
  console.log("⛓️  Chain ID:", deploymentInfo.chainId);
  console.log("\n" + "=".repeat(70) + "\n");

  const results = {
    verified: [],
    alreadyVerified: [],
    failed: []
  };

  const contractsToVerify = [
    {
      name: "DAOCore",
      address: deploymentInfo.contracts.core.daoCore,
      path: "contracts/DAOCore.sol:DAOCore"
    },
    {
      name: "PassportNFT",
      address: deploymentInfo.contracts.core.passportNFT,
      path: "contracts/PassportNFT.sol:PassportNFT"
    },
    {
      name: "SubgraphConnector",
      address: deploymentInfo.contracts.core.subgraphConnector,
      path: "contracts/SubgraphConnector.sol:SubgraphConnector"
    },
    {
      name: "StakeManager",
      address: deploymentInfo.contracts.core.stakeManager,
      path: "contracts/StakeManager.sol:StakeManager"
    },
    {
      name: "ExperienceSystem",
      address: deploymentInfo.contracts.core.experienceSystem,
      path: "contracts/ExperienceSystem.sol:ExperienceSystem"
    },
    {
      name: "ProposalManager",
      address: deploymentInfo.contracts.core.proposalManager,
      path: "contracts/ProposalManager.sol:ProposalManager"
    },
    {
      name: "VotingSystem",
      address: deploymentInfo.contracts.core.votingSystem,
      path: "contracts/VotingSystem.sol:VotingSystem"
    },
    {
      name: "TreasuryManager",
      address: deploymentInfo.contracts.core.treasuryManager,
      path: "contracts/TreasuryManager.sol:TreasuryManager"
    },
    {
      name: "GovernanceRewards",
      address: deploymentInfo.contracts.core.governanceRewards,
      path: "contracts/GovernanceRewards.sol:GovernanceRewards"
    },
    {
      name: "VestingManager",
      address: deploymentInfo.contracts.rewards.vestingManager,
      path: "contracts/rewards/VestingManager.sol:VestingManager"
    },
    {
      name: "RewardPoolManager",
      address: deploymentInfo.contracts.rewards.rewardPoolManager,
      path: "contracts/rewards/RewardPoolManager.sol:RewardPoolManager"
    },
    {
      name: "RewardDistributorV2",
      address: deploymentInfo.contracts.rewards.rewardDistributorV2,
      path: "contracts/rewards/RewardDistributorV2.sol:RewardDistributorV2"
    }
  ];

  console.log("🏛️  VERIFYING ALL IMPLEMENTATION CONTRACTS\n");

  const implementations = {};

  for (const contract of contractsToVerify) {
    const result = await verifyImplementation(
      contract.name,
      contract.address,
      contract.path
    );

    if (result.success) {
      implementations[contract.name] = {
        proxy: contract.address,
        implementation: result.implAddress
      };

      if (result.alreadyVerified) {
        results.alreadyVerified.push(contract.name);
      } else {
        results.verified.push(contract.name);
      }
    } else {
      results.failed.push({
        name: contract.name,
        error: result.error
      });
    }

    // Wait 2 seconds between verifications to avoid rate limiting
    await new Promise(resolve => setTimeout(resolve, 2000));
  }

  // ============================================
  // SUMMARY
  // ============================================
  console.log("\n" + "=".repeat(70));
  console.log("📊 VERIFICATION SUMMARY");
  console.log("=".repeat(70));

  const total = results.verified.length + results.alreadyVerified.length + results.failed.length;

  console.log(`\n📦 Total Contracts: ${total}`);
  console.log(`   ✅ Newly Verified:     ${results.verified.length}`);
  console.log(`   ℹ️  Already Verified:  ${results.alreadyVerified.length}`);
  console.log(`   ❌ Failed:             ${results.failed.length}`);

  if (results.failed.length > 0) {
    console.log("\n❌ Failed Verifications:");
    console.log("─".repeat(70));
    results.failed.forEach(({ name, error }) => {
      console.log(`   ${name}: ${error?.substring(0, 80)}...`);
    });
  }

  // ============================================
  // PROXY LINKING INSTRUCTIONS
  // ============================================
  console.log("\n" + "=".repeat(70));
  console.log("🔗 PROXY CONTRACT LINKING");
  console.log("=".repeat(70));
  console.log("\n⚠️  IMPORTANT: To enable 'Read as Proxy' & 'Write as Proxy' tabs:");
  console.log("   You need to verify the proxy on Etherscan manually.\n");

  console.log("📝 Steps for each contract:\n");

  Object.entries(implementations).forEach(([name, addresses], index) => {
    console.log(`${index + 1}. ${name}:`);
    console.log(`   Proxy: ${addresses.proxy}`);
    console.log(`   Implementation: ${addresses.implementation}`);
    console.log(`   Link: https://sepolia.etherscan.io/proxyContractChecker?a=${addresses.proxy}`);
    console.log();
  });

  console.log("📋 Or use Hardhat verify plugin with proxy flag:");
  console.log("   npx hardhat verify --network sepolia <PROXY_ADDRESS>\n");

  // ============================================
  // ETHERSCAN LINKS
  // ============================================
  console.log("=".repeat(70));
  console.log("🔗 ETHERSCAN LINKS");
  console.log("=".repeat(70));

  const explorerBase = "https://sepolia.etherscan.io/address";

  console.log("\n🏛️  Core DAO Contracts:");
  console.log("─".repeat(70));
  Object.entries(deploymentInfo.contracts.core).forEach(([name, address]) => {
    const displayName = name.charAt(0).toUpperCase() + name.slice(1);
    console.log(`   ${displayName.padEnd(20)} : ${explorerBase}/${address}#code`);
  });

  console.log("\n💰 Rewards System:");
  console.log("─".repeat(70));
  Object.entries(deploymentInfo.contracts.rewards).forEach(([name, address]) => {
    const displayName = name.charAt(0).toUpperCase() + name.slice(1);
    console.log(`   ${displayName.padEnd(20)} : ${explorerBase}/${address}#code`);
  });

  // Save results
  const verificationResults = {
    network: deploymentInfo.network,
    chainId: deploymentInfo.chainId,
    timestamp: new Date().toISOString(),
    implementations: implementations,
    summary: {
      total,
      verified: results.verified.length,
      alreadyVerified: results.alreadyVerified.length,
      failed: results.failed.length
    },
    results: results
  };

  fs.writeFileSync(
    "./scripts/verification-latest.json",
    JSON.stringify(verificationResults, null, 2)
  );

  console.log("\n💾 Verification results saved to: scripts/verification-latest.json");
  console.log("\n" + "=".repeat(70) + "\n");
}

main()
  .then(() => process.exit(0))
  .catch((error) => {
    console.error(error);
    process.exit(1);
  });
