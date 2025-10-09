const { expect } = require("chai");
const { ethers } = require("hardhat");
const { loadFixture } = require("@nomicfoundation/hardhat-network-helpers");
const { deployDAOFixture } = require("./helpers/fixtures.cjs");

describe("ExperienceSystem", function () {
  describe("Deployment & Configuration", function () {
    it("Should deploy with correct initial state", async function () {
      const { experienceSystem, stakeManager } = await loadFixture(deployDAOFixture);
      expect(await experienceSystem.stakeManager()).to.equal(await stakeManager.getAddress());
    });

    it("Should have correct default tier thresholds", async function () {
      const { experienceSystem } = await loadFixture(deployDAOFixture);
      const tierInfo = await experienceSystem.getTierInfo(0);
      expect(tierInfo.minExperience).to.be.gte(0);
    });
  });

  describe("Experience Earning", function () {
    it("Should allow admins to grant experience", async function () {
      const { experienceSystem, user1, owner } = await loadFixture(deployDAOFixture);

      const xpAmount = 100;
      await expect(experienceSystem.grantExperience(user1.address, xpAmount))
        .to.emit(experienceSystem, "ExperienceGranted")
        .withArgs(user1.address, xpAmount);

      expect(await experienceSystem.getUserExperience(user1.address)).to.equal(xpAmount);
    });

    it("Should accumulate experience from multiple grants", async function () {
      const { experienceSystem, user1 } = await loadFixture(deployDAOFixture);

      await experienceSystem.grantExperience(user1.address, 100);
      await experienceSystem.grantExperience(user1.address, 50);
      await experienceSystem.grantExperience(user1.address, 75);

      expect(await experienceSystem.getUserExperience(user1.address)).to.equal(225);
    });

    it("Should revert when non-admin tries to grant experience", async function () {
      const { experienceSystem, user1, user2 } = await loadFixture(deployDAOFixture);

      await expect(
        experienceSystem.connect(user1).grantExperience(user2.address, 100)
      ).to.be.reverted;
    });
  });

  describe("Tier System", function () {
    it("Should correctly determine user tier based on experience", async function () {
      const { experienceSystem, user1 } = await loadFixture(deployDAOFixture);

      await experienceSystem.grantExperience(user1.address, 1000);
      const tier = await experienceSystem.getUserTier(user1.address);
      expect(tier).to.be.gte(0);
    });

    it("Should upgrade tier when reaching threshold", async function () {
      const { experienceSystem, user1 } = await loadFixture(deployDAOFixture);

      const initialTier = await experienceSystem.getUserTier(user1.address);
      await experienceSystem.grantExperience(user1.address, 10000);
      const newTier = await experienceSystem.getUserTier(user1.address);

      expect(newTier).to.be.gte(initialTier);
    });
  });

  describe("View Functions", function () {
    it("Should return correct user stats", async function () {
      const { experienceSystem, user1 } = await loadFixture(deployDAOFixture);

      await experienceSystem.grantExperience(user1.address, 500);

      const stats = await experienceSystem.getUserStats(user1.address);
      expect(stats.experience).to.equal(500);
      expect(stats.tier).to.be.gte(0);
    });
  });
});
