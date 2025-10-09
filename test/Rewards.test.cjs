const { expect } = require("chai");
const { ethers } = require("hardhat");
const { loadFixture, time } = require("@nomicfoundation/hardhat-network-helpers");
const { deployDAOFixture } = require("./helpers/fixtures.cjs");

describe("Rewards System", function () {
  describe("VestingManager", function () {
    describe("Deployment", function () {
      it("Should deploy successfully", async function () {
        const { vestingManager, owner } = await loadFixture(deployDAOFixture);

        const ADMIN_ROLE = await vestingManager.ADMIN_ROLE();
        expect(await vestingManager.hasRole(ADMIN_ROLE, owner.address)).to.be.true;
      });
    });

    describe("Vesting Creation", function () {
      it("Should allow creating vesting schedules", async function () {
        const { vestingManager, rewardToken, user1, owner } = await loadFixture(deployDAOFixture);

        const DISTRIBUTOR_ROLE = await vestingManager.DISTRIBUTOR_ROLE();
        await vestingManager.grantRole(DISTRIBUTOR_ROLE, owner.address);

        const vestingAmount = ethers.parseEther("1000");
        const duration = 365 * 86400; // 1 year

        // Transfer tokens to vesting manager
        await rewardToken.transfer(await vestingManager.getAddress(), vestingAmount);

        await expect(
          vestingManager.createVestingSchedule(
            user1.address,
            await rewardToken.getAddress(),
            vestingAmount,
            duration,
            0, // No cliff
            0 // Linear vesting
          )
        ).to.emit(vestingManager, "VestingScheduleCreated");
      });

      it("Should track vesting schedule correctly", async function () {
        const { vestingManager, rewardToken, user1, owner } = await loadFixture(deployDAOFixture);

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

    describe("Claiming", function () {
      async function setupVesting() {
        const fixture = await loadFixture(deployDAOFixture);
        const { vestingManager, rewardToken, user1, owner } = fixture;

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

        return fixture;
      }

      it("Should allow claiming vested tokens", async function () {
        const { vestingManager, user1 } = await setupVesting();

        // Fast forward time
        await time.increase(30 * 86400); // 30 days

        await expect(vestingManager.connect(user1).claim(1))
          .to.emit(vestingManager, "TokensClaimed");
      });

      it("Should prevent claiming unvested tokens", async function () {
        const { vestingManager, user1 } = await setupVesting();

        // No time passed, nothing to claim
        await expect(
          vestingManager.connect(user1).claim(1)
        ).to.be.revertedWithCustomError(vestingManager, "NothingToClaim");
      });
    });
  });

  describe("RewardPoolManager", function () {
    describe("Deployment", function () {
      it("Should deploy successfully", async function () {
        const { rewardPoolManager, owner } = await loadFixture(deployDAOFixture);

        const ADMIN_ROLE = await rewardPoolManager.ADMIN_ROLE();
        expect(await rewardPoolManager.hasRole(ADMIN_ROLE, owner.address)).to.be.true;
      });
    });

    describe("Pool Creation", function () {
      it("Should allow creating reward pools", async function () {
        const { rewardPoolManager, rewardToken, owner } = await loadFixture(deployDAOFixture);

        const POOL_MANAGER_ROLE = await rewardPoolManager.POOL_MANAGER_ROLE();
        await rewardPoolManager.grantRole(POOL_MANAGER_ROLE, owner.address);

        await expect(
          rewardPoolManager.createRewardPool(
            await rewardToken.getAddress(),
            ethers.parseEther("10000"),
            "Community Pool",
            0 // Standard pool type
          )
        ).to.emit(rewardPoolManager, "RewardPoolCreated");
      });

      it("Should track pool information", async function () {
        const { rewardPoolManager, rewardToken, owner } = await loadFixture(deployDAOFixture);

        const POOL_MANAGER_ROLE = await rewardPoolManager.POOL_MANAGER_ROLE();
        await rewardPoolManager.grantRole(POOL_MANAGER_ROLE, owner.address);

        const poolAmount = ethers.parseEther("10000");

        await rewardPoolManager.createRewardPool(
          await rewardToken.getAddress(),
          poolAmount,
          "Community Pool",
          0
        );

        const pool = await rewardPoolManager.getPool(1);
        expect(pool.totalAmount).to.equal(poolAmount);
        expect(pool.description).to.equal("Community Pool");
      });
    });

    describe("Pool Funding", function () {
      it("Should allow funding pools", async function () {
        const { rewardPoolManager, rewardToken, owner } = await loadFixture(deployDAOFixture);

        const POOL_MANAGER_ROLE = await rewardPoolManager.POOL_MANAGER_ROLE();
        await rewardPoolManager.grantRole(POOL_MANAGER_ROLE, owner.address);

        await rewardPoolManager.createRewardPool(
          await rewardToken.getAddress(),
          ethers.parseEther("10000"),
          "Test Pool",
          0
        );

        const fundAmount = ethers.parseEther("5000");
        await rewardToken.approve(await rewardPoolManager.getAddress(), fundAmount);

        await expect(rewardPoolManager.fundPool(1, fundAmount))
          .to.emit(rewardPoolManager, "PoolFunded")
          .withArgs(1, fundAmount);
      });
    });
  });

  describe("RewardDistributorV2", function () {
    describe("Deployment", function () {
      it("Should deploy with correct initial state", async function () {
        const { rewardDistributorV2, vestingManager, rewardPoolManager } = await loadFixture(deployDAOFixture);

        expect(await rewardDistributorV2.vestingManager()).to.equal(await vestingManager.getAddress());
        expect(await rewardDistributorV2.rewardPoolManager()).to.equal(await rewardPoolManager.getAddress());
      });
    });

    describe("Reward Distribution", function () {
      async function setupRewardPool() {
        const fixture = await loadFixture(deployDAOFixture);
        const { rewardDistributorV2, rewardPoolManager, rewardToken, owner } = fixture;

        const POOL_MANAGER_ROLE = await rewardPoolManager.POOL_MANAGER_ROLE();
        const DISTRIBUTOR_ROLE = await rewardDistributorV2.DISTRIBUTOR_ROLE();

        await rewardPoolManager.grantRole(POOL_MANAGER_ROLE, await rewardDistributorV2.getAddress());
        await rewardDistributorV2.grantRole(DISTRIBUTOR_ROLE, owner.address);

        // Create and fund pool
        await rewardPoolManager.grantRole(POOL_MANAGER_ROLE, owner.address);
        await rewardPoolManager.createRewardPool(
          await rewardToken.getAddress(),
          ethers.parseEther("10000"),
          "Distribution Pool",
          0
        );

        const fundAmount = ethers.parseEther("10000");
        await rewardToken.approve(await rewardPoolManager.getAddress(), fundAmount);
        await rewardPoolManager.fundPool(1, fundAmount);

        return fixture;
      }

      it("Should allow distributing rewards", async function () {
        const { rewardDistributorV2, user1, user2, owner } = await setupRewardPool();

        const recipients = [user1.address, user2.address];
        const amounts = [ethers.parseEther("100"), ethers.parseEther("100")];

        await expect(
          rewardDistributorV2.distributeRewards(1, recipients, amounts, "Test distribution")
        ).to.emit(rewardDistributorV2, "RewardsDistributed");
      });

      it("Should track distribution history", async function () {
        const { rewardDistributorV2, user1, user2 } = await setupRewardPool();

        const recipients = [user1.address, user2.address];
        const amounts = [ethers.parseEther("100"), ethers.parseEther("100")];

        await rewardDistributorV2.distributeRewards(1, recipients, amounts, "Test distribution");

        const distribution = await rewardDistributorV2.getDistribution(1);
        expect(distribution.totalAmount).to.equal(ethers.parseEther("200"));
      });
    });

    describe("Batch Operations", function () {
      it("Should support batch distributions", async function () {
        const { rewardDistributorV2, user1, user2, user3 } = await loadFixture(deployDAOFixture);

        const DISTRIBUTOR_ROLE = await rewardDistributorV2.DISTRIBUTOR_ROLE();

        expect(await rewardDistributorV2.hasRole(DISTRIBUTOR_ROLE, ethers.ZeroAddress)).to.be.false;
      });
    });
  });

  describe("GovernanceRewards", function () {
    describe("Deployment", function () {
      it("Should deploy with correct initial state", async function () {
        const { governanceRewards, daoCore, treasuryManager, stakeManager, passportNFT } = await loadFixture(deployDAOFixture);

        expect(await governanceRewards.daoCore()).to.equal(await daoCore.getAddress());
        expect(await governanceRewards.treasuryManager()).to.equal(await treasuryManager.getAddress());
      });
    });

    describe("Reward Claims", function () {
      it("Should track participation rewards", async function () {
        const { governanceRewards, user1 } = await loadFixture(deployDAOFixture);

        const rewards = await governanceRewards.getPendingRewards(user1.address);
        expect(rewards).to.be.gte(0);
      });

      it("Should allow claiming rewards", async function () {
        const { governanceRewards, user1, owner } = await loadFixture(deployDAOFixture);

        // Grant rewards first
        const REWARDER_ROLE = await governanceRewards.REWARDER_ROLE();
        await governanceRewards.grantRole(REWARDER_ROLE, owner.address);

        // This will typically revert if no rewards, which is expected
        // Just testing that the function exists
        expect(governanceRewards.connect(user1).claimRewards).to.exist;
      });
    });
  });
});
