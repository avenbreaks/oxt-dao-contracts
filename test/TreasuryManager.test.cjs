const { expect } = require("chai");
const { ethers } = require("hardhat");
const { loadFixture } = require("@nomicfoundation/hardhat-network-helpers");
const { deployDAOFixture } = require("./helpers/fixtures.cjs");

describe("TreasuryManager", function () {
  describe("Deployment", function () {
    it("Should deploy with correct initial state", async function () {
      const { treasuryManager, stakingToken, proposalManager } = await loadFixture(deployDAOFixture);

      expect(await treasuryManager.primaryToken()).to.equal(await stakingToken.getAddress());
      expect(await treasuryManager.proposalManager()).to.equal(await proposalManager.getAddress());
    });

    it("Should initialize multisig configuration", async function () {
      const { treasuryManager } = await loadFixture(deployDAOFixture);

      const multisigConfig = await treasuryManager.multisigConfig();
      expect(multisigConfig.requiredSignatures).to.be.gte(1);
      expect(multisigConfig.totalSigners).to.be.gte(1);
    });
  });

  describe("Fund Management", function () {
    it("Should allow depositing funds", async function () {
      const { treasuryManager, stakingToken, owner } = await loadFixture(deployDAOFixture);

      const depositAmount = ethers.parseEther("1000");

      await stakingToken.approve(await treasuryManager.getAddress(), depositAmount);

      await expect(treasuryManager.depositFunds(await stakingToken.getAddress(), depositAmount))
        .to.not.be.reverted;
    });

    it("Should track token balances correctly", async function () {
      const { treasuryManager, stakingToken, owner } = await loadFixture(deployDAOFixture);

      const depositAmount = ethers.parseEther("1000");

      await stakingToken.approve(await treasuryManager.getAddress(), depositAmount);
      await treasuryManager.depositFunds(await stakingToken.getAddress(), depositAmount);

      const tokenBalance = await treasuryManager.tokenBalances(await stakingToken.getAddress());
      expect(tokenBalance.balance).to.equal(depositAmount);
    });
  });

  describe("Payment Requests", function () {
    it("Should allow creating payment requests", async function () {
      const { treasuryManager, stakingToken, user1, owner } = await loadFixture(deployDAOFixture);

      // Setup: deposit funds first
      const depositAmount = ethers.parseEther("1000");
      await stakingToken.approve(await treasuryManager.getAddress(), depositAmount);
      await treasuryManager.depositFunds(await stakingToken.getAddress(), depositAmount);

      // Grant PROPOSAL_EXECUTOR_ROLE
      const EXECUTOR_ROLE = await treasuryManager.PROPOSAL_EXECUTOR_ROLE();
      await treasuryManager.grantRole(EXECUTOR_ROLE, owner.address);

      const paymentAmount = ethers.parseEther("100");

      await expect(
        treasuryManager.requestPayment(
          user1.address,
          await stakingToken.getAddress(),
          paymentAmount,
          0, // Grants category
          0, // No proposal
          "Test payment",
          "Testing"
        )
      ).to.emit(treasuryManager, "PaymentRequested");
    });

    it("Should track payment request state", async function () {
      const { treasuryManager, stakingToken, user1, owner } = await loadFixture(deployDAOFixture);

      const depositAmount = ethers.parseEther("1000");
      await stakingToken.approve(await treasuryManager.getAddress(), depositAmount);
      await treasuryManager.depositFunds(await stakingToken.getAddress(), depositAmount);

      const EXECUTOR_ROLE = await treasuryManager.PROPOSAL_EXECUTOR_ROLE();
      await treasuryManager.grantRole(EXECUTOR_ROLE, owner.address);

      const paymentAmount = ethers.parseEther("100");

      await treasuryManager.requestPayment(
        user1.address,
        await stakingToken.getAddress(),
        paymentAmount,
        0,
        0,
        "Test",
        "Testing"
      );

      const request = await treasuryManager.getPaymentRequest(1);
      expect(request.recipient).to.equal(user1.address);
      expect(request.amount).to.equal(paymentAmount);
    });
  });

  describe("Streaming Payments", function () {
    it("Should allow creating payment streams", async function () {
      const { treasuryManager, stakingToken, user1, owner } = await loadFixture(deployDAOFixture);

      const depositAmount = ethers.parseEther("1000");
      await stakingToken.approve(await treasuryManager.getAddress(), depositAmount);
      await treasuryManager.depositFunds(await stakingToken.getAddress(), depositAmount);

      const STREAM_MANAGER_ROLE = await treasuryManager.STREAM_MANAGER_ROLE();
      await treasuryManager.grantRole(STREAM_MANAGER_ROLE, owner.address);

      const streamAmount = ethers.parseEther("500");
      const duration = 30 * 86400; // 30 days

      await expect(
        treasuryManager.createPaymentStream(
          user1.address,
          await stakingToken.getAddress(),
          streamAmount,
          duration,
          0, // Grants category
          "Monthly salary",
          0 // No cliff
        )
      ).to.emit(treasuryManager, "StreamCreated");
    });
  });

  describe("View Functions", function () {
    it("Should return treasury health metrics", async function () {
      const { treasuryManager } = await loadFixture(deployDAOFixture);

      const health = await treasuryManager.getTreasuryHealth();
      expect(health.totalAssets).to.be.gte(0);
    });

    it("Should return payment request details", async function () {
      const { treasuryManager, user1 } = await loadFixture(deployDAOFixture);

      // Non-existent request should have zero address recipient
      const request = await treasuryManager.getPaymentRequest(999);
      expect(request.recipient).to.equal(ethers.ZeroAddress);
    });
  });

  describe("Emergency Functions", function () {
    it("Should allow admin to activate emergency mode", async function () {
      const { treasuryManager } = await loadFixture(deployDAOFixture);

      await expect(treasuryManager.activateEmergencyMode("Testing emergency"))
        .to.emit(treasuryManager, "EmergencyModeActivated");

      expect(await treasuryManager.emergencyMode()).to.be.true;
    });

    it("Should allow admin to pause contract", async function () {
      const { treasuryManager } = await loadFixture(deployDAOFixture);

      await treasuryManager.emergencyPause();
      expect(await treasuryManager.paused()).to.be.true;
    });
  });
});
