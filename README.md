# DAO Governance Contracts

Sistem governance DAO lengkap dengan mekanisme staking, voting, reputation, rewards, dan NFT passport untuk identitas on-chain.

## 📋 Overview

Sistem DAO ini menggabungkan mekanisme DeFi reward dengan game-like governance system yang membuat staking dan voting menjadi menarik dan kompetitif, bukan sekadar formalitas DAO.

### Fitur Utama

- ✅ **Staking & Delegation** - Stake token untuk mendapatkan voting power
- ✅ **NFT Passport System** - Identity NFT berdasarkan level dan experience
- ✅ **Experience & Reputation** - Sistem XP untuk track aktivitas governance
- ✅ **Proposal & Voting** - Membuat dan vote proposal on-chain
- ✅ **Vote Mining Rewards** - Dapatkan reward dari participation
- ✅ **Vesting System** - Advanced reward distribution dengan vesting
- ✅ **Season System** - 3-bulan cycle dengan leaderboard dan medals
- ✅ **Treasury Management** - Multi-sig treasury untuk DAO funds

---

## 🏗️ Architecture

### Deployed Contracts (12 Total)

#### Core DAO Contracts (9)
1. **DAOCore** - Central coordination contract
2. **PassportNFT** - Identity NFT untuk DAO members
3. **SubgraphConnector** - Off-chain data integration
4. **StakeManager** - Staking dan delegation management
5. **ExperienceSystem** - Member experience tracking (XP/Level)
6. **ProposalManager** - Proposal creation dan lifecycle
7. **VotingSystem** - Voting mechanism dengan vote mining
8. **TreasuryManager** - Multi-sig treasury management
9. **GovernanceRewards** - Governance participation rewards

#### Rewards System (3)
10. **VestingManager** - Vesting schedule management
11. **RewardPoolManager** - Reward pool management
12. **RewardDistributorV2** - Advanced reward distribution

---

## 🚀 Quick Start

### Prerequisites

```bash
npm install
```

### Environment Setup

Create `.env` file:

```env
SEPOLIA_RPC_URL=your_rpc_url
PRIVATE_KEY=your_private_key
ETHERSCAN_API_KEY=your_etherscan_api_key
```

### Deployment

Deploy all contracts (12 total):

```bash
npx hardhat run scripts/deploy.cjs --network sepolia
```

This will:
- Deploy all 12 contracts
- Setup contract registry
- Grant necessary roles
- Save deployment info to `scripts/deployment-latest.json`

### Verification

Verify all contracts on Etherscan:

```bash
npx hardhat run scripts/verify.cjs --network sepolia
```

---

## 💡 How It Works

### 1. Staking & NFT Passport

Setiap delegator & validator yang bergabung akan:
- **Stake Minimum:**
  - Delegator: 1,000 tokens
  - Validator: 10,000 tokens
- **Mendapat EXP** berdasarkan total stake
- **Claim Free Passport NFT** berdasarkan level:
  - **Level 1-5** → Citizen NFT (Stake 1K-10K)
  - **Level 5-10** → Sentinel NFT (Stake 10K-100K)
  - **Level 10-15** → Celestial Founder NFT (Stake 100K-10M)

**Note:** Passport NFT non-tradeable (soulbound) sebagai identitas governance.

### 2. Vote Mining Rewards

Setiap proposal selesai (approved/rejected):
- Semua voter aktif mendapat reward tokens
- Reward dibagi proporsional dengan:
  - Jumlah stake
  - Lama waktu lock voting
- Claim langsung via smart contract

### 3. Governance Reputation

- Setiap vote menambah **Governance XP**
- XP menentukan tier NFT Passport
- Bisa naik rank: Citizen → Sentinel → Celestial Founder
- Syarat untuk airdrop & season rewards

### 4. Season System (3 Bulan)

Setiap 3 bulan:
- **Top 100 Voters** → Polaris Medal NFT (limited edition)
- **Top 10 Validators** → Special badge
- Semua hasil voting transparent on-chain

### 5. Treasury Management

DAO mengatur:
- Treasury Reserve & Ecosystem Fund
- Distribusi ekonomi (rewards, grants, airdrops)
- Marketing & collaboration funds
- On-chain/off-chain events
- Presale & listing

**Tujuan:** Meningkatkan aktivitas & loyalitas user/validator melalui vote mining, season XP, dan NFT badges.

---

## 📝 Contract Interaction Examples

### Register as DAO Member

```solidity
// Register dan mint Passport NFT
await daoCore.registerUser();
```

### Stake Tokens

```solidity
// Approve tokens first
await stakingToken.approve(stakeManager.address, amount);

// Stake
await stakeManager.stake(amount);
```

### Create Proposal

```solidity
await proposalManager.createProposal(
  "Proposal Title",
  "Proposal Description",
  targets,  // contract addresses to call
  values,   // ETH values
  calldatas, // encoded function calls
  votingDuration
);
```

### Vote on Proposal

```solidity
// 0 = Against, 1 = For, 2 = Abstain
await votingSystem.vote(proposalId, 1, "Reason for voting");
```

### Claim Vote Mining Rewards

```solidity
await governanceRewards.claimReward(proposalId);
```

---

## 🔧 Development

### Compile Contracts

```bash
npx hardhat compile
```

### Run Tests

```bash
npx hardhat test
```

### Run Local Node

```bash
npx hardhat node
```

### Clean

```bash
npx hardhat clean
```

---

## 📁 Project Structure

```
dao-contracts/
├── contracts/
│   ├── DAOCore.sol
│   ├── PassportNFT.sol
│   ├── SubgraphConnector.sol
│   ├── StakeManager.sol
│   ├── ExperienceSystem.sol
│   ├── ProposalManager.sol
│   ├── VotingSystem.sol
│   ├── TreasuryManager.sol
│   ├── GovernanceRewards.sol
│   ├── interfaces/
│   └── rewards/
│       ├── VestingManager.sol
│       ├── RewardPoolManager.sol
│       ├── RewardDistributorV2.sol
│       └── RewardTypes.sol
├── scripts/
│   ├── deploy.cjs              # Complete deployment script
│   ├── verify.cjs              # Verification script
│   ├── deployment-latest.json  # Latest deployment info
│   └── verification-latest.json
├── test/
├── hardhat.config.cjs
├── package.json
├── README.md
└── DEPLOYMENT.md
```

---

## 🔐 Security Features

- ✅ **Upgradeable Contracts** (UUPS Pattern)
- ✅ **Role-Based Access Control**
- ✅ **Reentrancy Protection**
- ✅ **Pausable Contracts**
- ✅ **Multi-sig Treasury**
- ✅ **Time-locked Operations**

---

## 📊 Contract Roles

### DAOCore
- `DEFAULT_ADMIN_ROLE` - Full admin access
- `ADMIN_ROLE` - Admin operations
- `OPERATOR_ROLE` - Operational tasks
- `DAO_ROLE` - DAO contract access

### PassportNFT
- `MINTER_ROLE` - Can mint NFTs
- `DAO_ROLE` - DAO access

### VestingManager
- `DISTRIBUTOR_ROLE` - Can create vesting schedules

### RewardPoolManager
- `POOL_MANAGER_ROLE` - Can manage reward pools

---

## ⚠️ Important Notes

### Placeholder Tokens

Beberapa contracts menggunakan DAOCore address sebagai placeholder token:
- `StakeManager.stakingToken`
- `TreasuryManager.primaryToken`
- `GovernanceRewards.rewardToken`

**Action Required:** Deploy proper ERC20 tokens dan update addresses!

### Next Steps After Deployment

1. ✅ Verify contracts on Etherscan
2. 🔄 Deploy ERC20 staking token
3. 🔄 Deploy ERC20 governance/reward token
4. 🔄 Update contract references dengan token yang benar
5. 🔄 Configure SubgraphConnector endpoint
6. 🔄 Create reward pools
7. 🔄 Fund reward pools dari treasury
8. 🔄 Test complete workflow

---

## 📄 License

MIT License

---

## 🤝 Contributing

1. Fork the repository
2. Create your feature branch
3. Commit your changes
4. Push to the branch
5. Create a Pull Request

---

## 📞 Support

For issues or questions:
- Open an issue on GitHub
- Check DEPLOYMENT.md for detailed deployment guide
- Review contract documentation

---

## 🎯 Roadmap

- [x] Core DAO contracts
- [x] Rewards system
- [x] NFT Passport system
- [ ] Season NFT implementation
- [ ] Reputation System
- [ ] Frontend dApp
- [ ] Subgraph integration
- [ ] Mobile app
- [ ] Governance analytics dashboard

---

**Built with ❤️ for decentralized governance**
