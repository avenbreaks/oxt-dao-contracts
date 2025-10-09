const { expect } = require("chai");
const { ethers } = require("hardhat");
const { loadFixture, time } = require("@nomicfoundation/hardhat-network-helpers");
const { deployDAOFixture } = require("./helpers/fixtures.cjs");

describe("StakeManager", function () {
  describe("Deployment", function () {
    it("Should deploy with correct initial state", async function () {
      const { stakeManager, daoCore } = await loadFixture(deployDAOFixture);

      expect(await stakeManager.daoCore()).to.equal(await daoCore.getAddress());
      expect(await stakeManager.totalStaked()).to.equal(0);
    });

    it("Should have correct minimum stake amount", async function () {
      const { stakeManager } = await loadFixture(deployDAOFixture);

      expect(await stakeManager.minimumStake()).to.be.gt(0);
    });
  });

  describe("Staking Operations", function () {
    it("Should allow users to stake tokens", async function () {
      const { stakeManager, stakingToken, user1, owner } = await loadFixture(deployDAOFixture);

      const stakeAmount = ethers.parseEther("100");

      // Transfer tokens to user1
      await stakingToken.transfer(user1.address, stakeAmount);
      await stakingToken.connect(user1).approve(await stakeManager.getAddress(), stakeAmount);

      // Set staking token
      await stakeManager.setStakingToken(await stakingToken.getAddress());

      await expect(stakeManager.connect(user1).stake(stakeAmount))
        .to.emit(stakeManager, "Staked")
        .withArgs(user1.address, stakeAmount);

      expect(await stakeManager.getStakedAmount(user1.address)).to.equal(stakeAmount);
    });

    it("Should revert when staking below minimum", async function () {
      const { stakeManager, stakingToken, user1 } = await loadFixture(deployDAOFixture);

      const minStake = await stakeManager.minimumStake();
      const lowAmount = minStake - 1n;

      await stakingToken.transfer(user1.address, lowAmount);
      await stakingToken.connect(user1).approve(await stakeManager.getAddress(), lowAmount);

      await stakeManager.setStakingToken(await stakingToken.getAddress());

      await expect(
        stakeManager.connect(user1).stake(lowAmount)
      ).to.be.revertedWithCustomError(stakeManager, "InsufficientStake");
    });

    it("Should accumulate stakes from multiple deposits", async function () {
      const { stakeManager, stakingToken, user1 } = await loadFixture(deployDAOFixture);

      const stakeAmount = ethers.parseEther("100");

      await stakingToken.transfer(user1.address, stakeAmount * 3n);
      await stakingToken.connect(user1).approve(await stakeManager.getAddress(), stakeAmount * 3n);

      await stakeManager.setStakingToken(await stakingToken.getAddress());

      await stakeManager.connect(user1).stake(stakeAmount);
      await stakeManager.connect(user1).stake(stakeAmount);
      await stakeManager.connect(user1).stake(stakeAmount);

      expect(await stakeManager.getStakedAmount(user1.address)).to.equal(stakeAmount * 3n);
    });
  });

  describe("Unstaking Operations", function () {
    it("Should allow users to unstake tokens", async function () {
      const { stakeManager, stakingToken, user1 } = await loadFixture(deployDAOFixture);

      const stakeAmount = ethers.parseEther("100");

      await stakingToken.transfer(user1.address, stakeAmount);
      await stakingToken.connect(user1).approve(await stakeManager.getAddress(), stakeAmount);

      await stakeManager.setStakingToken(await stakingToken.getAddress());
      await stakeManager.connect(user1).stake(stakeAmount);

      // Wait for unstaking period if needed
      await time.increase(86400); // 1 day

      await expect(stakeManager.connect(user1).unstake(stakeAmount))
        .to.emit(stakeManager, "Unstaked")
        .withArgs(user1.address, stakeAmount);

      expect(await stakeManager.getStakedAmount(user1.address)).to.equal(0);
    });

    it("Should revert when unstaking more than staked", async function () {
      const { stakeManager, stakingToken, user1 } = await loadFixture(deployDAOFixture);

      const stakeAmount = ethers.parseEther("100");

      await stakingToken.transfer(user1.address, stakeAmount);
      await stakingToken.connect(user1).approve(await stakeManager.getAddress(), stakeAmount);

      await stakeManager.setStakingToken(await stakingToken.getAddress());
      await stakeManager.connect(user1).stake(stakeAmount);

      await expect(
        stakeManager.connect(user1).unstake(stakeAmount * 2n)
      ).to.be.revertedWithCustomError(stakeManager, "InsufficientStake");
    });

    it("Should allow partial unstaking", async function () {
      const { stakeManager, stakingToken, user1 } = await loadFixture(deployDAOFixture);

      const stakeAmount = ethers.parseEther("100");
      const unstakeAmount = ethers.parseEther("30");

      await stakingToken.transfer(user1.address, stakeAmount);
      await stakingToken.connect(user1).approve(await stakeManager.getAddress(), stakeAmount);

      await stakeManager.setStakingToken(await stakingToken.getAddress());
      await stakeManager.connect(user1).stake(stakeAmount);

      await time.increase(86400);

      await stakeManager.connect(user1).unstake(unstakeAmount);

      expect(await stakeManager.getStakedAmount(user1.address)).to.equal(stakeAmount - unstakeAmount);
    });
  });

  describe("Voting Power Calculation", function () {
    it("Should calculate correct voting power", async function () {
      const { stakeManager, stakingToken, user1 } = await loadFixture(deployDAOFixture);

      const stakeAmount = ethers.parseEther("100");

      await stakingToken.transfer(user1.address, stakeAmount);
      await stakingToken.connect(user1).approve(await stakeManager.getAddress(), stakeAmount);

      await stakeManager.setStakingToken(await stakingToken.getAddress());
      await stakeManager.connect(user1).stake(stakeAmount);

      const votingPower = await stakeManager.getVotingPower(user1.address);
      expect(votingPower).to.be.gt(0);
    });

    it("Should increase voting power with stake duration", async function () {
      const { stakeManager, stakingToken, user1 } = await loadFixture(deployDAOFixture);

      const stakeAmount = ethers.parseEther("100");

      await stakingToken.transfer(user1.address, stakeAmount);
      await stakingToken.connect(user1).approve(await stakeManager.getAddress(), stakeAmount);

      await stakeManager.setStakingToken(await stakingToken.getAddress());
      await stakeManager.connect(user1).stake(stakeAmount);

      const initialVotingPower = await stakeManager.getVotingPower(user1.address);

      await time.increase(30 * 86400); // 30 days

      const increasedVotingPower = await stakeManager.getVotingPower(user1.address);
      expect(increasedVotingPower).to.be.gte(initialVotingPower);
    });
  });

  describe("Admin Functions", function () {
    it("Should allow admin to set minimum stake", async function () {
      const { stakeManager, owner } = await loadFixture(deployDAOFixture);

      const newMinStake = ethers.parseEther("50");

      await expect(stakeManager.setMinimumStake(newMinStake))
        .to.emit(stakeManager, "MinimumStakeUpdated")
        .withArgs(newMinStake);

      expect(await stakeManager.minimumStake()).to.equal(newMinStake);
    });

    it("Should allow admin to set staking token", async function () {
      const { stakeManager, stakingToken } = await loadFixture(deployDAOFixture);

      await expect(stakeManager.setStakingToken(await stakingToken.getAddress()))
        .to.emit(stakeManager, "StakingTokenUpdated");

      expect(await stakeManager.stakingToken()).to.equal(await stakingToken.getAddress());
    });

    it("Should revert when non-admin tries to set minimum stake", async function () {
      const { stakeManager, user1 } = await loadFixture(deployDAOFixture);

      await expect(
        stakeManager.connect(user1).setMinimumStake(ethers.parseEther("50"))
      ).to.be.reverted;
    });
  });

  describe("View Functions", function () {
    it("Should return correct total staked", async function () {
      const { stakeManager, stakingToken, user1, user2 } = await loadFixture(deployDAOFixture);

      const stakeAmount = ethers.parseEther("100");

      await stakingToken.transfer(user1.address, stakeAmount);
      await stakingToken.transfer(user2.address, stakeAmount);

      await stakingToken.connect(user1).approve(await stakeManager.getAddress(), stakeAmount);
      await stakingToken.connect(user2).approve(await stakeManager.getAddress(), stakeAmount);

      await stakeManager.setStakingToken(await stakingToken.getAddress());

      await stakeManager.connect(user1).stake(stakeAmount);
      await stakeManager.connect(user2).stake(stakeAmount);

      expect(await stakeManager.totalStaked()).to.equal(stakeAmount * 2n);
    });

    it("Should return correct stake info for user", async function () {
      const { stakeManager, stakingToken, user1 } = await loadFixture(deployDAOFixture);

      const stakeAmount = ethers.parseEther("100");

      await stakingToken.transfer(user1.address, stakeAmount);
      await stakingToken.connect(user1).approve(await stakeManager.getAddress(), stakeAmount);

      await stakeManager.setStakingToken(await stakingToken.getAddress());
      await stakeManager.connect(user1).stake(stakeAmount);

      const stakeInfo = await stakeManager.getStakeInfo(user1.address);
      expect(stakeInfo.amount).to.equal(stakeAmount);
      expect(stakeInfo.timestamp).to.be.gt(0);
    });
  });

  describe("Pause Functionality", function () {
    it("Should prevent staking when paused", async function () {
      const { stakeManager, stakingToken, user1, owner } = await loadFixture(deployDAOFixture);

      const stakeAmount = ethers.parseEther("100");

      await stakingToken.transfer(user1.address, stakeAmount);
      await stakingToken.connect(user1).approve(await stakeManager.getAddress(), stakeAmount);

      await stakeManager.setStakingToken(await stakingToken.getAddress());
      await stakeManager.emergencyPause();

      await expect(
        stakeManager.connect(user1).stake(stakeAmount)
      ).to.be.revertedWithCustomError(stakeManager, "EnforcedPause");
    });

    it("Should allow unstaking when paused", async function () {
      const { stakeManager, stakingToken, user1 } = await loadFixture(deployDAOFixture);

      const stakeAmount = ethers.parseEther("100");

      await stakingToken.transfer(user1.address, stakeAmount);
      await stakingToken.connect(user1).approve(await stakeManager.getAddress(), stakeAmount);

      await stakeManager.setStakingToken(await stakingToken.getAddress());
      await stakeManager.connect(user1).stake(stakeAmount);

      await stakeManager.emergencyPause();

      // Should still allow emergency unstaking
      await time.increase(86400);
      await expect(stakeManager.connect(user1).unstake(stakeAmount)).to.not.be.reverted;
    });
  });
});
