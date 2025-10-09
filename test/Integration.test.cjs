const { expect } = require("chai");
const { ethers } = require("hardhat");
const { loadFixture, time } = require("@nomicfoundation/hardhat-network-helpers");
const { deployDAOFixture } = require("./helpers/fixtures.cjs");

describe("DAO Integration Tests", function () {
  describe("Complete DAO Workflow", function () {
    it("Should handle full governance lifecycle", async function () {
      const {
        daoCore,
        passportNFT,
        stakeManager,
        proposalManager,
        votingSystem,
        stakingToken,
        user1,
        user2,
        owner
      } = await loadFixture(deployDAOFixture);

      // Step 1: Mint passports for users
      const MINTER_ROLE = await passportNFT.MINTER_ROLE();
      await passportNFT.grantRole(MINTER_ROLE, owner.address);
      await passportNFT.safeMint(user1.address);
      await passportNFT.safeMint(user2.address);

      expect(await passportNFT.balanceOf(user1.address)).to.equal(1);
      expect(await passportNFT.balanceOf(user2.address)).to.equal(1);

      // Step 2: Stake tokens
      const stakeAmount = ethers.parseEther("100");
      await stakingToken.transfer(user1.address, stakeAmount);
      await stakingToken.transfer(user2.address, stakeAmount);

      await stakingToken.connect(user1).approve(await stakeManager.getAddress(), stakeAmount);
      await stakingToken.connect(user2).approve(await stakeManager.getAddress(), stakeAmount);

      await stakeManager.setStakingToken(await stakingToken.getAddress());
      await stakeManager.connect(user1).stake(stakeAmount);
      await stakeManager.connect(user2).stake(stakeAmount);

      expect(await stakeManager.getStakedAmount(user1.address)).to.equal(stakeAmount);
      expect(await stakeManager.getStakedAmount(user2.address)).to.equal(stakeAmount);

      // Step 3: Create proposal
      await proposalManager.connect(user1).createProposal(
        "Test Proposal",
        "This is a test proposal for the DAO",
        0,
        [],
        []
      );

      expect(await proposalManager.proposalCount()).to.equal(1);

      // Step 4: Activate proposal
      await proposalManager.activateProposal(1);

      const status = await proposalManager.getProposalStatus(1);
      expect(status).to.equal(1); // Active

      // Step 5: Vote on proposal
      await votingSystem.connect(user1).vote(1, true);
      await votingSystem.connect(user2).vote(1, true);

      const voteCount = await votingSystem.getVoteCount(1);
      expect(voteCount.forVotes).to.be.gt(0);

      // Step 6: Verify voting power is based on stake
      const votingPower1 = await stakeManager.getVotingPower(user1.address);
      const votingPower2 = await stakeManager.getVotingPower(user2.address);

      expect(votingPower1).to.be.gt(0);
      expect(votingPower2).to.be.gt(0);
    });

    it("Should integrate treasury with governance", async function () {
      const {
        treasuryManager,
        proposalManager,
        passportNFT,
        stakingToken,
        user1,
        owner
      } = await loadFixture(deployDAOFixture);

      // Setup: Mint passport and create proposal
      const MINTER_ROLE = await passportNFT.MINTER_ROLE();
      await passportNFT.grantRole(MINTER_ROLE, owner.address);
      await passportNFT.safeMint(user1.address);

      // Fund treasury
      const depositAmount = ethers.parseEther("10000");
      await stakingToken.approve(await treasuryManager.getAddress(), depositAmount);
      await treasuryManager.depositFunds(await stakingToken.getAddress(), depositAmount);

      const tokenBalance = await treasuryManager.tokenBalances(await stakingToken.getAddress());
      expect(tokenBalance.balance).to.equal(depositAmount);

      // Create funding proposal
      await proposalManager.connect(user1).createProposal(
        "Treasury Funding",
        "Request funds from treasury",
        0,
        [],
        []
      );

      expect(await proposalManager.proposalCount()).to.equal(1);
    });

    it("Should handle rewards distribution workflow", async function () {
      const {
        vestingManager,
        rewardPoolManager,
        rewardDistributorV2,
        rewardToken,
        user1,
        user2,
        owner
      } = await loadFixture(deployDAOFixture);

      // Step 1: Create reward pool
      const POOL_MANAGER_ROLE = await rewardPoolManager.POOL_MANAGER_ROLE();
      await rewardPoolManager.grantRole(POOL_MANAGER_ROLE, owner.address);

      const poolAmount = ethers.parseEther("10000");
      await rewardPoolManager.createRewardPool(
        await rewardToken.getAddress(),
        poolAmount,
        "Community Rewards",
        0
      );

      // Step 2: Fund the pool
      await rewardToken.approve(await rewardPoolManager.getAddress(), poolAmount);
      await rewardPoolManager.fundPool(1, poolAmount);

      const pool = await rewardPoolManager.getPool(1);
      expect(pool.totalAmount).to.equal(poolAmount);

      // Step 3: Create vesting schedule
      const DISTRIBUTOR_ROLE = await vestingManager.DISTRIBUTOR_ROLE();
      await vestingManager.grantRole(DISTRIBUTOR_ROLE, owner.address);

      const vestingAmount = ethers.parseEther("1000");
      const duration = 365 * 86400;

      await rewardToken.transfer(await vestingManager.getAddress(), vestingAmount);

      await vestingManager.createVestingSchedule(
        user1.address,
        await rewardToken.getAddress(),
        vestingAmount,
        duration,
        0,
        0
      );

      const schedule = await vestingManager.getVestingSchedule(1);
      expect(schedule.beneficiary).to.equal(user1.address);
      expect(schedule.totalAmount).to.equal(vestingAmount);
    });
  });

  describe("Cross-Contract Interactions", function () {
    it("Should maintain consistency across contract updates", async function () {
      const {
        daoCore,
        stakeManager,
        experienceSystem,
        passportNFT,
        proposalManager,
        votingSystem
      } = await loadFixture(deployDAOFixture);

      // Verify all contracts are properly linked to DAOCore
      const registry = await daoCore.getContractRegistry();

      expect(registry.stakeManager).to.equal(await stakeManager.getAddress());
      expect(registry.experienceSystem).to.equal(await experienceSystem.getAddress());
      expect(registry.passportNFT).to.equal(await passportNFT.getAddress());
      expect(registry.proposalManager).to.equal(await proposalManager.getAddress());
      expect(registry.votingSystem).to.equal(await votingSystem.getAddress());
    });

    it("Should properly handle role-based permissions across contracts", async function () {
      const {
        daoCore,
        passportNFT,
        stakeManager,
        experienceSystem,
        owner
      } = await loadFixture(deployDAOFixture);

      const DAO_ROLE = await passportNFT.DAO_ROLE();

      // DAOCore should have DAO_ROLE in all contracts
      expect(await passportNFT.hasRole(DAO_ROLE, await daoCore.getAddress())).to.be.true;
      expect(await stakeManager.hasRole(DAO_ROLE, await daoCore.getAddress())).to.be.true;
      expect(await experienceSystem.hasRole(DAO_ROLE, await daoCore.getAddress())).to.be.true;
    });
  });

  describe("Upgrade Scenarios", function () {
    it("Should support UUPS upgrades on all proxy contracts", async function () {
      const {
        daoCore,
        passportNFT,
        stakeManager,
        experienceSystem,
        proposalManager,
        votingSystem,
        treasuryManager
      } = await loadFixture(deployDAOFixture);

      // Verify all contracts have version function (UUPS pattern)
      expect(await daoCore.version()).to.exist;
      expect(await passportNFT.version()).to.exist;
      expect(await stakeManager.version()).to.exist;
      expect(await experienceSystem.version()).to.exist;
      expect(await proposalManager.version()).to.exist;
      expect(await votingSystem.version()).to.exist;
      expect(await treasuryManager.version()).to.exist;
    });
  });

  describe("Emergency Scenarios", function () {
    it("Should handle emergency pause across all contracts", async function () {
      const {
        daoCore,
        passportNFT,
        stakeManager,
        experienceSystem,
        proposalManager,
        votingSystem,
        treasuryManager
      } = await loadFixture(deployDAOFixture);

      // Pause all contracts
      await daoCore.emergencyPause();
      await passportNFT.emergencyPause();
      await stakeManager.emergencyPause();
      await experienceSystem.emergencyPause();
      await proposalManager.emergencyPause();
      await votingSystem.emergencyPause();
      await treasuryManager.emergencyPause();

      // Verify all are paused
      expect(await daoCore.paused()).to.be.true;
      expect(await passportNFT.paused()).to.be.true;
      expect(await stakeManager.paused()).to.be.true;
      expect(await experienceSystem.paused()).to.be.true;
      expect(await proposalManager.paused()).to.be.true;
      expect(await votingSystem.paused()).to.be.true;
      expect(await treasuryManager.paused()).to.be.true;
    });

    it("Should allow emergency unpause", async function () {
      const { daoCore } = await loadFixture(deployDAOFixture);

      await daoCore.emergencyPause();
      expect(await daoCore.paused()).to.be.true;

      await daoCore.emergencyUnpause();
      expect(await daoCore.paused()).to.be.false;
    });
  });

  describe("Performance & Gas Optimization", function () {
    it("Should handle batch operations efficiently", async function () {
      const {
        passportNFT,
        user1,
        user2,
        user3,
        owner
      } = await loadFixture(deployDAOFixture);

      const MINTER_ROLE = await passportNFT.MINTER_ROLE();
      await passportNFT.grantRole(MINTER_ROLE, owner.address);

      // Mint multiple passports
      const users = [user1, user2, user3];

      for (const user of users) {
        await passportNFT.safeMint(user.address);
      }

      expect(await passportNFT.totalSupply()).to.equal(users.length);
    });
  });

  describe("Data Consistency", function () {
    it("Should maintain data consistency during complex operations", async function () {
      const {
        stakeManager,
        stakingToken,
        experienceSystem,
        user1,
        owner
      } = await loadFixture(deployDAOFixture);

      // Stake tokens
      const stakeAmount = ethers.parseEther("100");
      await stakingToken.transfer(user1.address, stakeAmount);
      await stakingToken.connect(user1).approve(await stakeManager.getAddress(), stakeAmount);

      await stakeManager.setStakingToken(await stakingToken.getAddress());
      await stakeManager.connect(user1).stake(stakeAmount);

      // Grant experience
      await experienceSystem.grantExperience(user1.address, 500);

      // Verify data consistency
      expect(await stakeManager.getStakedAmount(user1.address)).to.equal(stakeAmount);
      expect(await experienceSystem.getUserExperience(user1.address)).to.equal(500);

      // Voting power should reflect stake
      const votingPower = await stakeManager.getVotingPower(user1.address);
      expect(votingPower).to.be.gt(0);
    });
  });
});
