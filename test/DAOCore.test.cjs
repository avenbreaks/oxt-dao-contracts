const { expect } = require("chai");
const { ethers, upgrades } = require("hardhat");
const { loadFixture } = require("@nomicfoundation/hardhat-network-helpers");
const { deployCoreFixture } = require("./helpers/fixtures.cjs");

describe("DAOCore", function () {
  describe("Deployment", function () {
    it("Should deploy successfully with correct initial state", async function () {
      const { daoCore, owner } = await loadFixture(deployCoreFixture);

      expect(await daoCore.getAddress()).to.be.properAddress;
      expect(await daoCore.hasRole(await daoCore.DEFAULT_ADMIN_ROLE(), owner.address)).to.be.true;
    });

    it("Should initialize with empty registry", async function () {
      const { daoCore } = await loadFixture(deployCoreFixture);

      const registry = await daoCore.getContractRegistry();
      expect(registry.stakeManager).to.equal(ethers.ZeroAddress);
      expect(registry.experienceSystem).to.equal(ethers.ZeroAddress);
      expect(registry.passportNFT).to.equal(ethers.ZeroAddress);
    });

    it("Should set correct version", async function () {
      const { daoCore } = await loadFixture(deployCoreFixture);
      expect(await daoCore.version()).to.equal("1.0.0");
    });

    it("Should not allow re-initialization", async function () {
      const { daoCore, owner } = await loadFixture(deployCoreFixture);

      const emptyRegistry = {
        stakeManager: ethers.ZeroAddress,
        experienceSystem: ethers.ZeroAddress,
        passportNFT: ethers.ZeroAddress,
        proposalManager: ethers.ZeroAddress,
        votingSystem: ethers.ZeroAddress,
        governanceRewards: ethers.ZeroAddress,
        seasonManager: ethers.ZeroAddress,
        reputationSystem: ethers.ZeroAddress,
        treasuryManager: ethers.ZeroAddress,
        rewardDistributor: ethers.ZeroAddress
      };

      await expect(
        daoCore.initialize(owner.address, emptyRegistry)
      ).to.be.revertedWithCustomError(daoCore, "InvalidInitialization");
    });
  });

  describe("Contract Registry Management", function () {
    it("Should allow admin to update contract addresses", async function () {
      const { daoCore, user1 } = await loadFixture(deployCoreFixture);

      await expect(daoCore.updateContract("stakeManager", user1.address))
        .to.emit(daoCore, "ContractUpdated")
        .withArgs("stakeManager", ethers.ZeroAddress, user1.address);

      const registry = await daoCore.getContractRegistry();
      expect(registry.stakeManager).to.equal(user1.address);
    });

    it("Should revert when non-admin tries to update contract", async function () {
      const { daoCore, user1, user2 } = await loadFixture(deployCoreFixture);

      await expect(
        daoCore.connect(user1).updateContract("stakeManager", user2.address)
      ).to.be.reverted;
    });

    it("Should update multiple contracts correctly", async function () {
      const { daoCore, user1, user2 } = await loadFixture(deployCoreFixture);

      await daoCore.updateContract("stakeManager", user1.address);
      await daoCore.updateContract("passportNFT", user2.address);

      const registry = await daoCore.getContractRegistry();
      expect(registry.stakeManager).to.equal(user1.address);
      expect(registry.passportNFT).to.equal(user2.address);
    });

    it("Should revert when updating with zero address", async function () {
      const { daoCore } = await loadFixture(deployCoreFixture);

      await expect(
        daoCore.updateContract("stakeManager", ethers.ZeroAddress)
      ).to.be.revertedWithCustomError(daoCore, "InvalidAddress");
    });

    it("Should revert when updating with invalid contract name", async function () {
      const { daoCore, user1 } = await loadFixture(deployCoreFixture);

      await expect(
        daoCore.updateContract("invalidContract", user1.address)
      ).to.be.revertedWithCustomError(daoCore, "InvalidContractName");
    });
  });

  describe("Access Control", function () {
    it("Should grant and revoke admin role", async function () {
      const { daoCore, owner, user1 } = await loadFixture(deployCoreFixture);

      const ADMIN_ROLE = await daoCore.ADMIN_ROLE();

      await daoCore.grantRole(ADMIN_ROLE, user1.address);
      expect(await daoCore.hasRole(ADMIN_ROLE, user1.address)).to.be.true;

      await daoCore.revokeRole(ADMIN_ROLE, user1.address);
      expect(await daoCore.hasRole(ADMIN_ROLE, user1.address)).to.be.false;
    });

    it("Should grant and revoke DAO role", async function () {
      const { daoCore, user1 } = await loadFixture(deployCoreFixture);

      const DAO_ROLE = await daoCore.DAO_ROLE();

      await daoCore.grantRole(DAO_ROLE, user1.address);
      expect(await daoCore.hasRole(DAO_ROLE, user1.address)).to.be.true;

      await daoCore.revokeRole(DAO_ROLE, user1.address);
      expect(await daoCore.hasRole(DAO_ROLE, user1.address)).to.be.false;
    });

    it("Should allow only admin to grant roles", async function () {
      const { daoCore, user1, user2 } = await loadFixture(deployCoreFixture);

      const DAO_ROLE = await daoCore.DAO_ROLE();

      await expect(
        daoCore.connect(user1).grantRole(DAO_ROLE, user2.address)
      ).to.be.reverted;
    });
  });

  describe("Pause Functionality", function () {
    it("Should allow admin to pause and unpause", async function () {
      const { daoCore } = await loadFixture(deployCoreFixture);

      await daoCore.emergencyPause();
      expect(await daoCore.paused()).to.be.true;

      await daoCore.emergencyUnpause();
      expect(await daoCore.paused()).to.be.false;
    });

    it("Should revert when non-admin tries to pause", async function () {
      const { daoCore, user1 } = await loadFixture(deployCoreFixture);

      await expect(
        daoCore.connect(user1).emergencyPause()
      ).to.be.reverted;
    });

    it("Should prevent contract updates when paused", async function () {
      const { daoCore, user1 } = await loadFixture(deployCoreFixture);

      await daoCore.emergencyPause();

      await expect(
        daoCore.updateContract("stakeManager", user1.address)
      ).to.be.revertedWithCustomError(daoCore, "EnforcedPause");
    });
  });

  describe("UUPS Upgradeability", function () {
    it("Should allow admin to upgrade contract", async function () {
      const { daoCore, owner } = await loadFixture(deployCoreFixture);

      const DAOCoreV2 = await ethers.getContractFactory("DAOCore");
      const upgraded = await upgrades.upgradeProxy(await daoCore.getAddress(), DAOCoreV2);

      expect(await upgraded.getAddress()).to.equal(await daoCore.getAddress());
    });

    it("Should revert when non-upgrader tries to upgrade", async function () {
      const { daoCore, user1 } = await loadFixture(deployCoreFixture);

      const DAOCoreV2 = await ethers.getContractFactory("DAOCore", user1);

      await expect(
        upgrades.upgradeProxy(await daoCore.getAddress(), DAOCoreV2)
      ).to.be.reverted;
    });

    it("Should preserve state after upgrade", async function () {
      const { daoCore, user1 } = await loadFixture(deployCoreFixture);

      await daoCore.updateContract("stakeManager", user1.address);

      const DAOCoreV2 = await ethers.getContractFactory("DAOCore");
      const upgraded = await upgrades.upgradeProxy(await daoCore.getAddress(), DAOCoreV2);

      const registry = await upgraded.getContractRegistry();
      expect(registry.stakeManager).to.equal(user1.address);
    });
  });

  describe("View Functions", function () {
    it("Should return correct contract registry", async function () {
      const { daoCore, user1, user2 } = await loadFixture(deployCoreFixture);

      await daoCore.updateContract("stakeManager", user1.address);
      await daoCore.updateContract("passportNFT", user2.address);

      const registry = await daoCore.getContractRegistry();

      expect(registry.stakeManager).to.equal(user1.address);
      expect(registry.passportNFT).to.equal(user2.address);
      expect(registry.experienceSystem).to.equal(ethers.ZeroAddress);
    });

    it("Should return individual contract addresses", async function () {
      const { daoCore, user1 } = await loadFixture(deployCoreFixture);

      await daoCore.updateContract("stakeManager", user1.address);

      expect(await daoCore.getContract("stakeManager")).to.equal(user1.address);
    });

    it("Should check if contract is registered", async function () {
      const { daoCore, user1 } = await loadFixture(deployCoreFixture);

      expect(await daoCore.isContractRegistered("stakeManager")).to.be.false;

      await daoCore.updateContract("stakeManager", user1.address);

      expect(await daoCore.isContractRegistered("stakeManager")).to.be.true;
    });
  });

  describe("Edge Cases", function () {
    it("Should handle updating same contract multiple times", async function () {
      const { daoCore, user1, user2 } = await loadFixture(deployCoreFixture);

      await daoCore.updateContract("stakeManager", user1.address);
      await daoCore.updateContract("stakeManager", user2.address);

      const registry = await daoCore.getContractRegistry();
      expect(registry.stakeManager).to.equal(user2.address);
    });

    it("Should emit correct events on updates", async function () {
      const { daoCore, user1, user2 } = await loadFixture(deployCoreFixture);

      await expect(daoCore.updateContract("stakeManager", user1.address))
        .to.emit(daoCore, "ContractUpdated")
        .withArgs("stakeManager", ethers.ZeroAddress, user1.address);

      await expect(daoCore.updateContract("stakeManager", user2.address))
        .to.emit(daoCore, "ContractUpdated")
        .withArgs("stakeManager", user1.address, user2.address);
    });
  });
});
