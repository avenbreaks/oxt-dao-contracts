const { expect } = require("chai");
const { ethers } = require("hardhat");
const { loadFixture, time } = require("@nomicfoundation/hardhat-network-helpers");
const { deployDAOFixture } = require("./helpers/fixtures.cjs");

describe("ProposalManager", function () {
  describe("Deployment", function () {
    it("Should deploy with correct initial state", async function () {
      const { proposalManager, stakeManager, passportNFT } = await loadFixture(deployDAOFixture);

      expect(await proposalManager.stakeManager()).to.equal(await stakeManager.getAddress());
      expect(await proposalManager.passportNFT()).to.equal(await passportNFT.getAddress());
      expect(await proposalManager.proposalCount()).to.equal(0);
    });
  });

  describe("Proposal Creation", function () {
    async function setupUserWithPassport() {
      const fixture = await loadFixture(deployDAOFixture);
      const { passportNFT, user1, owner } = fixture;

      const MINTER_ROLE = await passportNFT.MINTER_ROLE();
      await passportNFT.grantRole(MINTER_ROLE, owner.address);
      await passportNFT.safeMint(user1.address);

      return fixture;
    }

    it("Should allow passport holders to create proposals", async function () {
      const { proposalManager, user1 } = await setupUserWithPassport();

      const title = "Test Proposal";
      const description = "This is a test proposal";
      const category = 0; // Standard category

      await expect(
        proposalManager.connect(user1).createProposal(title, description, category, [], [])
      ).to.emit(proposalManager, "ProposalCreated");

      expect(await proposalManager.proposalCount()).to.equal(1);
    });

    it("Should revert when non-passport holder tries to create proposal", async function () {
      const { proposalManager, user2 } = await setupUserWithPassport();

      await expect(
        proposalManager.connect(user2).createProposal("Title", "Desc", 0, [], [])
      ).to.be.revertedWithCustomError(proposalManager, "NoPassport");
    });

    it("Should store proposal data correctly", async function () {
      const { proposalManager, user1 } = await setupUserWithPassport();

      const title = "Test Proposal";
      const description = "This is a test proposal";

      await proposalManager.connect(user1).createProposal(title, description, 0, [], []);

      const proposal = await proposalManager.getProposal(1);
      expect(proposal.title).to.equal(title);
      expect(proposal.description).to.equal(description);
      expect(proposal.proposer).to.equal(user1.address);
    });
  });

  describe("Proposal Status", function () {
    async function createTestProposal() {
      const fixture = await setupUserWithPassport();
      const { proposalManager, user1 } = fixture;

      await proposalManager.connect(user1).createProposal("Title", "Description", 0, [], []);

      return fixture;
    }

    async function setupUserWithPassport() {
      const fixture = await loadFixture(deployDAOFixture);
      const { passportNFT, user1, owner } = fixture;

      const MINTER_ROLE = await passportNFT.MINTER_ROLE();
      await passportNFT.grantRole(MINTER_ROLE, owner.address);
      await passportNFT.safeMint(user1.address);

      return fixture;
    }

    it("Should start with Pending status", async function () {
      const { proposalManager } = await createTestProposal();

      const status = await proposalManager.getProposalStatus(1);
      expect(status).to.equal(0); // Pending
    });

    it("Should allow admin to activate proposal", async function () {
      const { proposalManager } = await createTestProposal();

      await proposalManager.activateProposal(1);

      const status = await proposalManager.getProposalStatus(1);
      expect(status).to.equal(1); // Active
    });

    it("Should allow cancellation by proposer", async function () {
      const { proposalManager, user1 } = await createTestProposal();

      await expect(proposalManager.connect(user1).cancelProposal(1))
        .to.emit(proposalManager, "ProposalCancelled")
        .withArgs(1);

      const status = await proposalManager.getProposalStatus(1);
      expect(status).to.equal(6); // Cancelled
    });
  });

  describe("View Functions", function () {
    it("Should return proposal count", async function () {
      const { proposalManager } = await loadFixture(deployDAOFixture);
      expect(await proposalManager.proposalCount()).to.equal(0);
    });

    it("Should return active proposals", async function () {
      const { proposalManager } = await loadFixture(deployDAOFixture);
      const activeProposals = await proposalManager.getActiveProposals();
      expect(activeProposals.length).to.equal(0);
    });
  });
});
