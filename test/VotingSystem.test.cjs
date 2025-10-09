const { expect } = require("chai");
const { ethers } = require("hardhat");
const { loadFixture } = require("@nomicfoundation/hardhat-network-helpers");
const { deployDAOFixture } = require("./helpers/fixtures.cjs");

describe("VotingSystem", function () {
  describe("Deployment", function () {
    it("Should deploy with correct initial state", async function () {
      const { votingSystem, stakeManager, passportNFT, proposalManager } = await loadFixture(deployDAOFixture);

      expect(await votingSystem.stakeManager()).to.equal(await stakeManager.getAddress());
      expect(await votingSystem.passportNFT()).to.equal(await passportNFT.getAddress());
      expect(await votingSystem.proposalManager()).to.equal(await proposalManager.getAddress());
    });
  });

  describe("Voting Mechanism", function () {
    async function setupVotingScenario() {
      const fixture = await loadFixture(deployDAOFixture);
      const { votingSystem, proposalManager, passportNFT, stakingToken, stakeManager, user1, user2, owner } = fixture;

      // Setup passports
      const MINTER_ROLE = await passportNFT.MINTER_ROLE();
      await passportNFT.grantRole(MINTER_ROLE, owner.address);
      await passportNFT.safeMint(user1.address);
      await passportNFT.safeMint(user2.address);

      // Setup staking
      const stakeAmount = ethers.parseEther("100");
      await stakingToken.transfer(user1.address, stakeAmount);
      await stakingToken.connect(user1).approve(await stakeManager.getAddress(), stakeAmount);
      await stakeManager.setStakingToken(await stakingToken.getAddress());
      await stakeManager.connect(user1).stake(stakeAmount);

      // Create proposal
      await proposalManager.connect(user1).createProposal("Test", "Description", 0, [], []);
      await proposalManager.activateProposal(1);

      return fixture;
    }

    it("Should allow staked passport holders to vote", async function () {
      const { votingSystem, user1 } = await setupVotingScenario();

      await expect(votingSystem.connect(user1).vote(1, true))
        .to.emit(votingSystem, "VoteCast")
        .withArgs(1, user1.address, true);
    });

    it("Should prevent double voting", async function () {
      const { votingSystem, user1 } = await setupVotingScenario();

      await votingSystem.connect(user1).vote(1, true);

      await expect(
        votingSystem.connect(user1).vote(1, true)
      ).to.be.revertedWithCustomError(votingSystem, "AlreadyVoted");
    });

    it("Should count votes correctly", async function () {
      const { votingSystem, user1 } = await setupVotingScenario();

      await votingSystem.connect(user1).vote(1, true);

      const voteCount = await votingSystem.getVoteCount(1);
      expect(voteCount.forVotes).to.be.gt(0);
    });
  });

  describe("View Functions", function () {
    it("Should return vote counts for proposal", async function () {
      const { votingSystem } = await loadFixture(deployDAOFixture);

      const voteCount = await votingSystem.getVoteCount(999);
      expect(voteCount.forVotes).to.equal(0);
      expect(voteCount.againstVotes).to.equal(0);
    });

    it("Should check if user has voted", async function () {
      const { votingSystem, user1 } = await loadFixture(deployDAOFixture);

      const hasVoted = await votingSystem.hasVoted(999, user1.address);
      expect(hasVoted).to.be.false;
    });
  });
});
