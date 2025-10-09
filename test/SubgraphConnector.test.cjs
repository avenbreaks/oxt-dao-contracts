const { expect } = require("chai");
const { ethers } = require("hardhat");
const { loadFixture, time } = require("@nomicfoundation/hardhat-network-helpers");
const { deployDAOFixture } = require("./helpers/fixtures.cjs");

describe("SubgraphConnector", function () {
  describe("Deployment", function () {
    it("Should deploy with correct initial configuration", async function () {
      const { subgraphConnector } = await loadFixture(deployDAOFixture);

      expect(await subgraphConnector.dataUpdateInterval()).to.equal(3600);
      expect(await subgraphConnector.maxDataAge()).to.equal(86400);
    });

    it("Should grant admin role to deployer", async function () {
      const { subgraphConnector, owner } = await loadFixture(deployDAOFixture);

      const ADMIN_ROLE = await subgraphConnector.ADMIN_ROLE();
      expect(await subgraphConnector.hasRole(ADMIN_ROLE, owner.address)).to.be.true;
    });
  });

  describe("Data Update Operations", function () {
    it("Should allow oracle to update user data", async function () {
      const { subgraphConnector, user1, owner } = await loadFixture(deployDAOFixture);

      const ORACLE_ROLE = await subgraphConnector.ORACLE_ROLE();
      await subgraphConnector.grantRole(ORACLE_ROLE, owner.address);

      const userData = {
        reputation: 100,
        totalContributions: 50,
        activeDays: 30,
        lastActivityTimestamp: await time.latest(),
        governanceParticipation: 20,
        proposalsCreated: 5,
        votesParticipated: 15
      };

      await expect(subgraphConnector.updateUserData(user1.address, userData))
        .to.emit(subgraphConnector, "UserDataUpdated")
        .withArgs(user1.address, userData.reputation);

      const storedData = await subgraphConnector.getUserData(user1.address);
      expect(storedData.reputation).to.equal(userData.reputation);
      expect(storedData.totalContributions).to.equal(userData.totalContributions);
    });

    it("Should revert when non-oracle tries to update data", async function () {
      const { subgraphConnector, user1, user2 } = await loadFixture(deployDAOFixture);

      const userData = {
        reputation: 100,
        totalContributions: 50,
        activeDays: 30,
        lastActivityTimestamp: await time.latest(),
        governanceParticipation: 20,
        proposalsCreated: 5,
        votesParticipated: 15
      };

      await expect(
        subgraphConnector.connect(user1).updateUserData(user2.address, userData)
      ).to.be.reverted;
    });

    it("Should allow batch updates", async function () {
      const { subgraphConnector, user1, user2, user3, owner } = await loadFixture(deployDAOFixture);

      const ORACLE_ROLE = await subgraphConnector.ORACLE_ROLE();
      await subgraphConnector.grantRole(ORACLE_ROLE, owner.address);

      const users = [user1.address, user2.address, user3.address];
      const userData = Array(3).fill({
        reputation: 100,
        totalContributions: 50,
        activeDays: 30,
        lastActivityTimestamp: await time.latest(),
        governanceParticipation: 20,
        proposalsCreated: 5,
        votesParticipated: 15
      });

      await expect(subgraphConnector.batchUpdateUserData(users, userData))
        .to.emit(subgraphConnector, "BatchDataUpdated")
        .withArgs(users.length);

      const user1Data = await subgraphConnector.getUserData(user1.address);
      expect(user1Data.reputation).to.equal(100);
    });
  });

  describe("Data Freshness", function () {
    it("Should mark data as stale after maxDataAge", async function () {
      const { subgraphConnector, user1, owner } = await loadFixture(deployDAOFixture);

      const ORACLE_ROLE = await subgraphConnector.ORACLE_ROLE();
      await subgraphConnector.grantRole(ORACLE_ROLE, owner.address);

      const userData = {
        reputation: 100,
        totalContributions: 50,
        activeDays: 30,
        lastActivityTimestamp: await time.latest(),
        governanceParticipation: 20,
        proposalsCreated: 5,
        votesParticipated: 15
      };

      await subgraphConnector.updateUserData(user1.address, userData);

      expect(await subgraphConnector.isDataFresh(user1.address)).to.be.true;

      // Fast forward past maxDataAge
      await time.increase(86400 + 1);

      expect(await subgraphConnector.isDataFresh(user1.address)).to.be.false;
    });

    it("Should enforce update interval between updates", async function () {
      const { subgraphConnector, user1, owner } = await loadFixture(deployDAOFixture);

      const ORACLE_ROLE = await subgraphConnector.ORACLE_ROLE();
      await subgraphConnector.grantRole(ORACLE_ROLE, owner.address);

      const userData = {
        reputation: 100,
        totalContributions: 50,
        activeDays: 30,
        lastActivityTimestamp: await time.latest(),
        governanceParticipation: 20,
        proposalsCreated: 5,
        votesParticipated: 15
      };

      await subgraphConnector.updateUserData(user1.address, userData);

      // Try to update immediately - should revert
      await expect(
        subgraphConnector.updateUserData(user1.address, userData)
      ).to.be.revertedWithCustomError(subgraphConnector, "UpdateTooSoon");

      // Wait for update interval
      await time.increase(3600 + 1);

      // Should succeed now
      await expect(subgraphConnector.updateUserData(user1.address, userData)).to.not.be.reverted;
    });
  });

  describe("Configuration Management", function () {
    it("Should allow admin to update data update interval", async function () {
      const { subgraphConnector } = await loadFixture(deployDAOFixture);

      const newInterval = 7200; // 2 hours

      await expect(subgraphConnector.setDataUpdateInterval(newInterval))
        .to.emit(subgraphConnector, "ConfigUpdated")
        .withArgs("dataUpdateInterval", newInterval);

      expect(await subgraphConnector.dataUpdateInterval()).to.equal(newInterval);
    });

    it("Should allow admin to update max data age", async function () {
      const { subgraphConnector } = await loadFixture(deployDAOFixture);

      const newMaxAge = 172800; // 2 days

      await expect(subgraphConnector.setMaxDataAge(newMaxAge))
        .to.emit(subgraphConnector, "ConfigUpdated")
        .withArgs("maxDataAge", newMaxAge);

      expect(await subgraphConnector.maxDataAge()).to.equal(newMaxAge);
    });

    it("Should revert when non-admin tries to update config", async function () {
      const { subgraphConnector, user1 } = await loadFixture(deployDAOFixture);

      await expect(
        subgraphConnector.connect(user1).setDataUpdateInterval(7200)
      ).to.be.reverted;
    });
  });

  describe("View Functions", function () {
    it("Should return correct user data", async function () {
      const { subgraphConnector, user1, owner } = await loadFixture(deployDAOFixture);

      const ORACLE_ROLE = await subgraphConnector.ORACLE_ROLE();
      await subgraphConnector.grantRole(ORACLE_ROLE, owner.address);

      const userData = {
        reputation: 150,
        totalContributions: 75,
        activeDays: 45,
        lastActivityTimestamp: await time.latest(),
        governanceParticipation: 30,
        proposalsCreated: 8,
        votesParticipated: 22
      };

      await subgraphConnector.updateUserData(user1.address, userData);

      const retrieved = await subgraphConnector.getUserData(user1.address);
      expect(retrieved.reputation).to.equal(userData.reputation);
      expect(retrieved.totalContributions).to.equal(userData.totalContributions);
      expect(retrieved.activeDays).to.equal(userData.activeDays);
    });

    it("Should return zero data for uninitialized users", async function () {
      const { subgraphConnector, user1 } = await loadFixture(deployDAOFixture);

      const data = await subgraphConnector.getUserData(user1.address);
      expect(data.reputation).to.equal(0);
      expect(data.totalContributions).to.equal(0);
    });

    it("Should correctly report data freshness", async function () {
      const { subgraphConnector, user1, owner } = await loadFixture(deployDAOFixture);

      const ORACLE_ROLE = await subgraphConnector.ORACLE_ROLE();
      await subgraphConnector.grantRole(ORACLE_ROLE, owner.address);

      expect(await subgraphConnector.isDataFresh(user1.address)).to.be.false;

      const userData = {
        reputation: 100,
        totalContributions: 50,
        activeDays: 30,
        lastActivityTimestamp: await time.latest(),
        governanceParticipation: 20,
        proposalsCreated: 5,
        votesParticipated: 15
      };

      await subgraphConnector.updateUserData(user1.address, userData);

      expect(await subgraphConnector.isDataFresh(user1.address)).to.be.true;
    });
  });

  describe("Oracle Role Management", function () {
    it("Should allow admin to grant oracle role", async function () {
      const { subgraphConnector, user1 } = await loadFixture(deployDAOFixture);

      const ORACLE_ROLE = await subgraphConnector.ORACLE_ROLE();

      await subgraphConnector.grantRole(ORACLE_ROLE, user1.address);
      expect(await subgraphConnector.hasRole(ORACLE_ROLE, user1.address)).to.be.true;
    });

    it("Should allow oracle to update data after role granted", async function () {
      const { subgraphConnector, user1, user2 } = await loadFixture(deployDAOFixture);

      const ORACLE_ROLE = await subgraphConnector.ORACLE_ROLE();
      await subgraphConnector.grantRole(ORACLE_ROLE, user1.address);

      const userData = {
        reputation: 100,
        totalContributions: 50,
        activeDays: 30,
        lastActivityTimestamp: await time.latest(),
        governanceParticipation: 20,
        proposalsCreated: 5,
        votesParticipated: 15
      };

      await expect(subgraphConnector.connect(user1).updateUserData(user2.address, userData))
        .to.not.be.reverted;
    });
  });

  describe("Pause Functionality", function () {
    it("Should prevent data updates when paused", async function () {
      const { subgraphConnector, user1, owner } = await loadFixture(deployDAOFixture);

      const ORACLE_ROLE = await subgraphConnector.ORACLE_ROLE();
      await subgraphConnector.grantRole(ORACLE_ROLE, owner.address);

      await subgraphConnector.emergencyPause();

      const userData = {
        reputation: 100,
        totalContributions: 50,
        activeDays: 30,
        lastActivityTimestamp: await time.latest(),
        governanceParticipation: 20,
        proposalsCreated: 5,
        votesParticipated: 15
      };

      await expect(
        subgraphConnector.updateUserData(user1.address, userData)
      ).to.be.revertedWithCustomError(subgraphConnector, "EnforcedPause");
    });

    it("Should allow data reading when paused", async function () {
      const { subgraphConnector, user1, owner } = await loadFixture(deployDAOFixture);

      const ORACLE_ROLE = await subgraphConnector.ORACLE_ROLE();
      await subgraphConnector.grantRole(ORACLE_ROLE, owner.address);

      const userData = {
        reputation: 100,
        totalContributions: 50,
        activeDays: 30,
        lastActivityTimestamp: await time.latest(),
        governanceParticipation: 20,
        proposalsCreated: 5,
        votesParticipated: 15
      };

      await subgraphConnector.updateUserData(user1.address, userData);

      await subgraphConnector.emergencyPause();

      // Reading should still work
      await expect(subgraphConnector.getUserData(user1.address)).to.not.be.reverted;
    });
  });
});
