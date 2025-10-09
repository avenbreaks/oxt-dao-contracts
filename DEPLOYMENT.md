# DAO Contracts Deployment Guide

## 📋 Deployment Overview

Complete deployment of DAO governance system on Sepolia testnet.

**Network:** Sepolia Testnet
**Chain ID:** 11155111
**Deployer:** `0x00000023DfCdE07675ac95bd09f5DBC2814fEb90`
**Deployment Date:** October 8, 2025

---

## 🏗️ Deployed Contracts (12 Total)

### Core DAO Contracts (9)

| Contract | Address | Description |
|----------|---------|-------------|
| **DAOCore** | `0xb8a6D673d16bd2514e0d3aD4F956cDFB92856F7c` | Central DAO coordination contract |
| **PassportNFT** | `0x479512A30Ddec0ab25E4bc8e4cB32eF7e09893C1` | Identity NFT for DAO members |
| **SubgraphConnector** | `0x2063600f3B3c7E2BfbE705eA6F607Bad76428Cc2` | Off-chain data integration |
| **StakeManager** | `0x6F3725a87984DA5021B9De844398bFCD90FC66b2` | Staking and delegation management |
| **ExperienceSystem** | `0x65BB7a4B12e089E0942b34908552243eCa2e0eDB` | Member experience tracking |
| **ProposalManager** | `0x1ca0109AE1Dec9e67525D28E0F209F7906b1D799` | Proposal creation and lifecycle |
| **VotingSystem** | `0x1745aDAF5c52BDBD59a5131c2a6f0A571Ebc5475` | Voting mechanism |
| **TreasuryManager** | `0xc28ADCf0c8FB6B5b1d8B7D34eaEcE756E2175Dc3` | Treasury and fund management |
| **GovernanceRewards** | `0x5853bF0F5624Ab51B19E9Cf6cC352CDB077036E3` | Governance participation rewards |

### Rewards System Contracts (3)

| Contract | Address | Description |
|----------|---------|-------------|
| **VestingManager** | `0x943CbB4Fb04A841eE5a9Ab8E164bC5e7FfE6fA0e` | Vesting schedule management |
| **RewardPoolManager** | `0x9aC46cc6DF808fe6bcCC606CCc881E7E025D9F3b` | Reward pool management |
| **RewardDistributorV2** | `0x069CE0f2A73c22dF2BCf97351F7027C79549CD35` | Advanced reward distribution |

---

## 🔐 Roles & Permissions

### DAOCore Roles

| Role | Granted To |
|------|-----------|
| `DAO_ROLE` | PassportNFT, StakeManager, ExperienceSystem, ProposalManager, VotingSystem, GovernanceRewards |
| `MINTER_ROLE` (PassportNFT) | DAOCore |

### Rewards System Roles

| Contract | Role | Granted To |
|----------|------|-----------|
| VestingManager | `DISTRIBUTOR_ROLE` | RewardDistributorV2 |
| RewardPoolManager | `POOL_MANAGER_ROLE` | RewardDistributorV2 |
| RewardDistributorV2 | `DISTRIBUTOR_ROLE` | Deployer (for testing) |

---

## 📦 Configuration

### PassportNFT
- **Name:** OnchainID Passport
- **Symbol:** NID
- **Base URI:** `https://violet-random-thrush-499.mypinata.cloud/ipfs/bafybeiazre55pueut3u7hugyrapeaqe6ys5kwtjlbou46fuxik7yownsbu/`

### SubgraphConnector
- **Data Update Interval:** 3600 seconds (1 hour)
- **Max Data Age:** 86400 seconds (24 hours)

---

## ⚠️ Placeholder Tokens

The following contracts are using **DAOCore address as placeholder** and should be replaced with proper ERC20 tokens:

| Contract | Purpose | Current Address (Placeholder) |
|----------|---------|-------------------------------|
| StakeManager | Staking Token | `0xb8a6D673d16bd2514e0d3aD4F956cDFB92856F7c` |
| TreasuryManager | Primary Token | `0xb8a6D673d16bd2514e0d3aD4F956cDFB92856F7c` |
| GovernanceRewards | Reward Token | `0xb8a6D673d16bd2514e0d3aD4F956cDFB92856F7c` |

---

## 🚀 Deployment Scripts

### Available Scripts

```bash
# Deploy main DAO contracts
npx hardhat run scripts/deploy.cjs --network sepolia

# Setup contract registry and roles
npx hardhat run scripts/setup-latest.cjs --network sepolia

# Deploy rewards system
npx hardhat run scripts/deploy-rewards.cjs --network sepolia

# Verify all contracts on Etherscan
npx hardhat run scripts/verify-all-contracts.cjs --network sepolia
```

### Deployment Files

- `deployment-sepolia-latest.json` - Main DAO contracts
- `deployment-rewards-sepolia.json` - Rewards system contracts
- `deployment-complete.json` - Complete deployment info

---

## 🔍 Contract Verification

To verify all contracts on Etherscan:

```bash
npx hardhat run scripts/verify-all-contracts.cjs --network sepolia
```

**Prerequisites:**
- Add `ETHERSCAN_API_KEY` to your `.env` file
- Get free API key from: https://etherscan.io/myapikey

---

## 📝 Next Steps

### 1. Deploy ERC20 Tokens

Deploy proper tokens for:
- Staking token (for StakeManager)
- Governance/Reward token (for GovernanceRewards)
- Treasury token (for TreasuryManager)

### 2. Update Contract References

```solidity
// Update StakeManager
await stakeManager.updateStakingToken(newTokenAddress);

// Update GovernanceRewards
await governanceRewards.updateRewardToken(newTokenAddress);

// Update TreasuryManager
await treasuryManager.updatePrimaryToken(newTokenAddress);
```

### 3. Configure SubgraphConnector

Set up your subgraph endpoint:

```solidity
await subgraphConnector.updateSubgraphEndpoint(yourSubgraphUrl);
```

### 4. Create Reward Pools

```solidity
// Create pool for vote mining rewards
await rewardPoolManager.createPool(
  RewardType.VoteMining,
  rewardToken,
  totalPoolAmount,
  dailyLimit
);
```

### 5. Test DAO Workflow

1. Register as DAO member
2. Mint Passport NFT
3. Stake tokens
4. Create proposal
5. Vote on proposal
6. Claim rewards

---

## 🔗 Etherscan Links

### Core Contracts

- [DAOCore](https://sepolia.etherscan.io/address/0xb8a6D673d16bd2514e0d3aD4F956cDFB92856F7c)
- [PassportNFT](https://sepolia.etherscan.io/address/0x479512A30Ddec0ab25E4bc8e4cB32eF7e09893C1)
- [SubgraphConnector](https://sepolia.etherscan.io/address/0x2063600f3B3c7E2BfbE705eA6F607Bad76428Cc2)
- [StakeManager](https://sepolia.etherscan.io/address/0x6F3725a87984DA5021B9De844398bFCD90FC66b2)
- [ExperienceSystem](https://sepolia.etherscan.io/address/0x65BB7a4B12e089E0942b34908552243eCa2e0eDB)
- [ProposalManager](https://sepolia.etherscan.io/address/0x1ca0109AE1Dec9e67525D28E0F209F7906b1D799)
- [VotingSystem](https://sepolia.etherscan.io/address/0x1745aDAF5c52BDBD59a5131c2a6f0A571Ebc5475)
- [TreasuryManager](https://sepolia.etherscan.io/address/0xc28ADCf0c8FB6B5b1d8B7D34eaEcE756E2175Dc3)
- [GovernanceRewards](https://sepolia.etherscan.io/address/0x5853bF0F5624Ab51B19E9Cf6cC352CDB077036E3)

### Rewards Contracts

- [VestingManager](https://sepolia.etherscan.io/address/0x943CbB4Fb04A841eE5a9Ab8E164bC5e7FfE6fA0e)
- [RewardPoolManager](https://sepolia.etherscan.io/address/0x9aC46cc6DF808fe6bcCC606CCc881E7E025D9F3b)
- [RewardDistributorV2](https://sepolia.etherscan.io/address/0x069CE0f2A73c22dF2BCf97351F7027C79549CD35)

---

## 🛠️ Architecture

```
DAOCore (Central Hub)
├── PassportNFT (Identity)
├── StakeManager (Staking)
│   └── SubgraphConnector (Off-chain data)
├── ExperienceSystem (XP Tracking)
├── ProposalManager (Proposals)
├── VotingSystem (Voting)
├── TreasuryManager (Treasury)
└── GovernanceRewards (Rewards)

Rewards System (Modular)
├── VestingManager (Vesting)
├── RewardPoolManager (Pools)
└── RewardDistributorV2 (Distribution)
    ├── Uses VestingManager
    └── Uses RewardPoolManager
```

---

## 📄 License

MIT License - See LICENSE file for details

---

## 🤝 Support

For issues or questions:
1. Check the documentation
2. Review contract code
3. Open an issue on GitHub
4. Contact the development team
