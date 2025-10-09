# DAO Contracts Test Suite

Comprehensive test suite for all DAO smart contracts deployed on Sepolia testnet.

## 📋 Test Coverage

### Core Contracts

- ✅ **DAOCore.test.cjs** - Central registry and contract management
- ✅ **PassportNFT.test.cjs** - NFT-based identity system
- ✅ **SubgraphConnector.test.cjs** - Off-chain data integration
- ✅ **StakeManager.test.cjs** - Token staking and voting power
- ✅ **ExperienceSystem.test.cjs** - User experience and tier system

### Governance Contracts

- ✅ **ProposalManager.test.cjs** - Proposal creation and lifecycle
- ✅ **VotingSystem.test.cjs** - Voting mechanism and tallying
- ✅ **TreasuryManager.test.cjs** - Treasury and payment management
- ✅ **GovernanceRewards.test.cjs** - Governance participation rewards

### Rewards System

- ✅ **Rewards.test.cjs** - Complete rewards system testing including:
  - VestingManager - Token vesting schedules
  - RewardPoolManager - Reward pool creation and management
  - RewardDistributorV2 - Reward distribution logic

### Integration Tests

- ✅ **Integration.test.cjs** - End-to-end workflow testing
  - Complete governance lifecycle
  - Cross-contract interactions
  - Emergency scenarios
  - UUPS upgrade scenarios

## 🚀 Running Tests

### Run All Tests

```bash
npx hardhat test
```

### Run Specific Test File

```bash
npx hardhat test test/DAOCore.test.cjs
npx hardhat test test/Integration.test.cjs
```

### Run Tests with Gas Reporting

```bash
REPORT_GAS=true npx hardhat test
```

### Run Tests with Coverage

```bash
npx hardhat coverage
```

## 📊 Current Test Status

```
✅ 36+ Tests Passing
⚠️  Some tests failing due to interface mismatches (need adjustment to match actual contract interfaces)
```

## 🏗️ Test Structure

### Fixtures (`test/helpers/fixtures.cjs`)

Reusable deployment fixtures for consistent test setup:

- `deployDAOFixture()` - Deploys all DAO contracts with proper configuration
- `deployCoreFixture()` - Deploys only core contracts for faster tests
- `deployMockToken()` - Utility for deploying test tokens

### Mock Contracts

- **MockERC20** (`contracts/mocks/MockERC20.sol`) - ERC20 token for testing

## 🔍 Test Categories

### Deployment Tests

Verify correct initial state and configuration of all contracts.

### Functionality Tests

Test core features:
- Access control and role management
- State transitions
- Business logic
- Event emissions

### Integration Tests

End-to-end workflows:
- Mint Passport → Stake → Create Proposal → Vote → Execute
- Treasury funding and payment workflows
- Rewards distribution workflows

### Security Tests

- Unauthorized access prevention
- Pausability
- Emergency scenarios
- Reentrancy protection (where applicable)

### Upgrade Tests

- UUPS upgradeability
- State preservation after upgrades
- Authorization checks

## 📝 Writing New Tests

Example test structure:

```javascript
const { expect } = require("chai");
const { ethers } = require("hardhat");
const { loadFixture } = require("@nomicfoundation/hardhat-network-helpers");
const { deployDAOFixture } = require("./helpers/fixtures.cjs");

describe("YourContract", function () {
  describe("Feature Name", function () {
    it("Should do something correctly", async function () {
      const { contract, user1, owner } = await loadFixture(deployDAOFixture);

      // Test logic here
      await expect(contract.someFunction())
        .to.emit(contract, "SomeEvent");

      expect(await contract.someState()).to.equal(expectedValue);
    });
  });
});
```

## 🎯 Next Steps

1. **Adjust Interface Mismatches**
   - Review actual contract interfaces
   - Update test assertions to match deployed contracts
   - Focus on core functionality first

2. **Increase Coverage**
   - Add edge case tests
   - Add failure scenario tests
   - Add gas optimization tests

3. **Add Advanced Tests**
   - Fuzzing tests
   - Invariant tests
   - Stress tests with large datasets

4. **CI/CD Integration**
   - Add GitHub Actions workflow
   - Automated testing on PRs
   - Coverage reporting

## 🔗 Related Documentation

- Deployed Contracts: `scripts/deployment-latest.json`
- Verification Results: `scripts/verification-latest.json`
- Contract Documentation: See individual contract files

## 📌 Notes

- All tests use CommonJS (`.cjs`) format due to project ES module configuration
- Tests use Hardhat Network for fast, deterministic execution
- LoadFixture pattern used for efficient test isolation
- Gas reporting available via `REPORT_GAS=true` environment variable
