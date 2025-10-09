1. Core Contracts Architecture
A. DAOCore.sol (Main Controller)

Function: Central hub yang mengkoordinasi semua kontrak
Storage: Registry alamat kontrak lain, access control
Key Features: Upgradeable proxy pattern, emergency pause
Security: Multi-sig ownership, role-based access

B. StakeManager.sol

Function: Mengelola stake validator & delegator
Storage: Mapping stake amounts, validator status, delegator data
Key Features: Minimum stake validation (10k validator, 1k delegator)
Integration: Connect ke subgraph untuk data validation

C. ExperienceSystem.sol

Function: Kalkulasi EXP berdasarkan stake amount
Storage: User levels, EXP points, tier mappings
Formula: EXP = f(stake_amount, time_staked, governance_participation)
Auto-calculation: Trigger saat stake berubah

2. NFT & Identity System
D. PassportNFT.sol (Non-transferable)

Function: Issue passport berdasarkan level
Tiers:

Level 1-5: Citizen (1K-10K stake)
Level 5-10: Sentinel (10K-100K stake)
Level 10-15: Celestial Founder (100K-10M stake)

Security: Soul-bound token (non-transferable)
Auto-mint: Ketika user reach level tertentu

E. SeasonNFT.sol

Function: Limited edition medals & badges
Types: Polaris Medal (Top 100), Validator Badge (Top 10)
Reset: Every 3 months automatic
Rarity: Limited supply dengan metadata unik

3. Governance & Voting System
F. ProposalManager.sol

Function: Create, manage, execute proposals
Types: Treasury allocation, grant distribution, ecosystem programs
Validation: Minimum stake requirement untuk propose
Execution: Time-locked execution dengan multi-sig approval

G. VotingSystem.sol

Function: Handle voting mechanism
Weight: Proportional ke stake amount + passport tier
Lock Period: Stake lock selama voting period
Reward: Vote mining rewards untuk active voters

H. GovernanceRewards.sol

Function: Distribute rewards dari vote mining
Formula: Reward = stake_amount × lock_duration × voting_participation
Claim: Direct claim via UI button
Treasury: Auto-deduct dari DAO treasury

4. Season & Reputation System
I. SeasonManager.sol

Function: Handle 3-month seasons
Leaderboard: Track voting activity, validator performance
Reset: Automatic season reset dengan snapshot
Rewards: Season-end rewards untuk top performers

J. ReputationSystem.sol

Function: Track governance XP
Sources: Voting activity, proposal quality, validation performance
Tier Upgrade: Auto-upgrade passport tier berdasarkan reputation
Decay: Reputation decay untuk inactive users

5. Treasury & Economics
K. TreasuryManager.sol

Function: Manage DAO funds
Allocation: Grant distribution, reward pools, operational funds
Multi-sig: Require multiple approvals untuk large transactions
Transparency: Full on-chain transaction history

L. RewardDistributor.sol

Function: Distribute berbagai jenis rewards
Types: Vote mining, season rewards, airdrop
Vesting: Vesting schedule untuk large rewards
Claim: Batch claim untuk gas efficiency

6. Security & Upgrade Framework
M. AccessControl.sol

Roles: Admin, Operator, Validator, Proposer
Permissions: Granular permission system
Multi-sig: Critical functions require multi-signature

N. UpgradeProxy.sol

Pattern: OpenZeppelin's upgradeable proxy
Governance: Upgrade decisions melalui DAO voting
Time-lock: Delay implementation untuk security

7. Integration Contracts
O. SubgraphConnector.sol

Function: Interface ke subgraph data
Validation: Cross-reference on-chain vs subgraph data
Oracle: Fallback oracle untuk data consistency

P. EventLogger.sol

Function: Comprehensive event logging
Analytics: Track semua aktivitas untuk analytics
Transparency: Full audit trail

Key Security Considerations:

Reentrancy Protection: All state-changing functions
Integer Overflow: SafeMath atau Solidity 0.8+
Access Control: Role-based permissions
Upgrade Safety: Time-locked upgrades dengan community approval
Emergency Pause: Circuit breaker untuk emergency situations
Multi-signature: Critical operations require multiple approvals
Gas Optimization: Batch operations untuk efficiency
Front-running Protection: Commit-reveal scheme untuk sensitive operations

🔄 How It Works:

  User/Admin
      │
      ▼
  RewardDistributorV2 (Main)
      │
      ├──> VestingManager (Calculate vesting)
      │
      └──> RewardPoolManager (Check budgets)

  Flow:
  1. Admin creates distribution → checks pool
  2. Sets vesting schedule → VestingManager
  3. User claims → calculates vested amount
  4. Transfer tokens → updates pool

  ---
  📝 Files Created:

  1. contracts/rewards/RewardTypes.sol ✅
  2. contracts/rewards/VestingManager.sol ✅
  3. contracts/rewards/RewardPoolManager.sol ✅
  4. contracts/rewards/RewardDistributorV2.sol ✅
  5. REWARD_SYSTEM_REFACTORING.md ✅ (Complete docs)
  6. contracts/RewardDistributor.sol.old (Backup)