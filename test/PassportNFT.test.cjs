const { expect } = require("chai");
const { ethers } = require("hardhat");
const { loadFixture } = require("@nomicfoundation/hardhat-network-helpers");
const { deployDAOFixture } = require("./helpers/fixtures.cjs");

describe("PassportNFT", function () {
  describe("Deployment", function () {
    it("Should deploy with correct name and symbol", async function () {
      const { passportNFT } = await loadFixture(deployDAOFixture);

      expect(await passportNFT.name()).to.equal("OnchainID Passport");
      expect(await passportNFT.symbol()).to.equal("NID");
    });

    it("Should set correct base URI", async function () {
      const { passportNFT } = await loadFixture(deployDAOFixture);

      expect(await passportNFT.baseTokenURI()).to.equal("ipfs://base/");
    });

    it("Should start with zero total supply", async function () {
      const { passportNFT } = await loadFixture(deployDAOFixture);

      expect(await passportNFT.totalSupply()).to.equal(0);
    });

    it("Should grant correct roles to admin", async function () {
      const { passportNFT, owner } = await loadFixture(deployDAOFixture);

      const ADMIN_ROLE = await passportNFT.ADMIN_ROLE();
      expect(await passportNFT.hasRole(ADMIN_ROLE, owner.address)).to.be.true;
    });
  });

  describe("Minting", function () {
    it("Should allow minter to mint NFT", async function () {
      const { passportNFT, daoCore, user1 } = await loadFixture(deployDAOFixture);

      const MINTER_ROLE = await passportNFT.MINTER_ROLE();

      await expect(passportNFT.connect(daoCore).safeMint(user1.address))
        .to.emit(passportNFT, "PassportMinted")
        .withArgs(user1.address, 1);

      expect(await passportNFT.balanceOf(user1.address)).to.equal(1);
      expect(await passportNFT.ownerOf(1)).to.equal(user1.address);
    });

    it("Should increment total supply on mint", async function () {
      const { passportNFT, user1, owner } = await loadFixture(deployDAOFixture);

      const MINTER_ROLE = await passportNFT.MINTER_ROLE();
      await passportNFT.grantRole(MINTER_ROLE, owner.address);

      await passportNFT.safeMint(user1.address);
      expect(await passportNFT.totalSupply()).to.equal(1);

      await passportNFT.safeMint(user1.address);
      expect(await passportNFT.totalSupply()).to.equal(2);
    });

    it("Should revert when non-minter tries to mint", async function () {
      const { passportNFT, user1 } = await loadFixture(deployDAOFixture);

      await expect(
        passportNFT.connect(user1).safeMint(user1.address)
      ).to.be.reverted;
    });

    it("Should mint with correct token URI", async function () {
      const { passportNFT, user1, owner } = await loadFixture(deployDAOFixture);

      const MINTER_ROLE = await passportNFT.MINTER_ROLE();
      await passportNFT.grantRole(MINTER_ROLE, owner.address);

      await passportNFT.safeMint(user1.address);

      expect(await passportNFT.tokenURI(1)).to.equal("ipfs://base/1");
    });

    it("Should allow minting multiple NFTs to same user", async function () {
      const { passportNFT, user1, owner } = await loadFixture(deployDAOFixture);

      const MINTER_ROLE = await passportNFT.MINTER_ROLE();
      await passportNFT.grantRole(MINTER_ROLE, owner.address);

      await passportNFT.safeMint(user1.address);
      await passportNFT.safeMint(user1.address);
      await passportNFT.safeMint(user1.address);

      expect(await passportNFT.balanceOf(user1.address)).to.equal(3);
    });
  });

  describe("Burning", function () {
    it("Should allow owner to burn their NFT", async function () {
      const { passportNFT, user1, owner } = await loadFixture(deployDAOFixture);

      const MINTER_ROLE = await passportNFT.MINTER_ROLE();
      await passportNFT.grantRole(MINTER_ROLE, owner.address);

      await passportNFT.safeMint(user1.address);
      const tokenId = 1;

      await expect(passportNFT.connect(user1).burn(tokenId))
        .to.emit(passportNFT, "PassportBurned")
        .withArgs(user1.address, tokenId);

      expect(await passportNFT.balanceOf(user1.address)).to.equal(0);
    });

    it("Should decrement total supply on burn", async function () {
      const { passportNFT, user1, owner } = await loadFixture(deployDAOFixture);

      const MINTER_ROLE = await passportNFT.MINTER_ROLE();
      await passportNFT.grantRole(MINTER_ROLE, owner.address);

      await passportNFT.safeMint(user1.address);
      await passportNFT.safeMint(user1.address);

      expect(await passportNFT.totalSupply()).to.equal(2);

      await passportNFT.connect(user1).burn(1);
      expect(await passportNFT.totalSupply()).to.equal(1);
    });

    it("Should revert when non-owner tries to burn", async function () {
      const { passportNFT, user1, user2, owner } = await loadFixture(deployDAOFixture);

      const MINTER_ROLE = await passportNFT.MINTER_ROLE();
      await passportNFT.grantRole(MINTER_ROLE, owner.address);

      await passportNFT.safeMint(user1.address);

      await expect(
        passportNFT.connect(user2).burn(1)
      ).to.be.reverted;
    });

    it("Should revert when burning non-existent token", async function () {
      const { passportNFT, user1 } = await loadFixture(deployDAOFixture);

      await expect(
        passportNFT.connect(user1).burn(999)
      ).to.be.reverted;
    });
  });

  describe("Metadata Management", function () {
    it("Should allow admin to update base URI", async function () {
      const { passportNFT } = await loadFixture(deployDAOFixture);

      const newURI = "https://new-uri.com/";

      await expect(passportNFT.setBaseURI(newURI))
        .to.emit(passportNFT, "BaseURIUpdated")
        .withArgs(newURI);

      expect(await passportNFT.baseTokenURI()).to.equal(newURI);
    });

    it("Should revert when non-admin tries to update base URI", async function () {
      const { passportNFT, user1 } = await loadFixture(deployDAOFixture);

      await expect(
        passportNFT.connect(user1).setBaseURI("https://new-uri.com/")
      ).to.be.reverted;
    });

    it("Should update token URIs after base URI change", async function () {
      const { passportNFT, user1, owner } = await loadFixture(deployDAOFixture);

      const MINTER_ROLE = await passportNFT.MINTER_ROLE();
      await passportNFT.grantRole(MINTER_ROLE, owner.address);

      await passportNFT.safeMint(user1.address);

      expect(await passportNFT.tokenURI(1)).to.equal("ipfs://base/1");

      await passportNFT.setBaseURI("https://new-uri.com/");
      expect(await passportNFT.tokenURI(1)).to.equal("https://new-uri.com/1");
    });
  });

  describe("Transfer Restrictions", function () {
    it("Should allow transfers by default", async function () {
      const { passportNFT, user1, user2, owner } = await loadFixture(deployDAOFixture);

      const MINTER_ROLE = await passportNFT.MINTER_ROLE();
      await passportNFT.grantRole(MINTER_ROLE, owner.address);

      await passportNFT.safeMint(user1.address);

      await passportNFT.connect(user1).transferFrom(user1.address, user2.address, 1);

      expect(await passportNFT.ownerOf(1)).to.equal(user2.address);
    });

    it("Should block transfers when paused", async function () {
      const { passportNFT, user1, user2, owner } = await loadFixture(deployDAOFixture);

      const MINTER_ROLE = await passportNFT.MINTER_ROLE();
      await passportNFT.grantRole(MINTER_ROLE, owner.address);

      await passportNFT.safeMint(user1.address);
      await passportNFT.emergencyPause();

      await expect(
        passportNFT.connect(user1).transferFrom(user1.address, user2.address, 1)
      ).to.be.revertedWithCustomError(passportNFT, "EnforcedPause");
    });
  });

  describe("Role Management", function () {
    it("Should grant and revoke MINTER_ROLE", async function () {
      const { passportNFT, user1 } = await loadFixture(deployDAOFixture);

      const MINTER_ROLE = await passportNFT.MINTER_ROLE();

      await passportNFT.grantRole(MINTER_ROLE, user1.address);
      expect(await passportNFT.hasRole(MINTER_ROLE, user1.address)).to.be.true;

      await passportNFT.safeMint(user1.address);
      expect(await passportNFT.balanceOf(user1.address)).to.equal(1);

      await passportNFT.revokeRole(MINTER_ROLE, user1.address);
      expect(await passportNFT.hasRole(MINTER_ROLE, user1.address)).to.be.false;
    });

    it("Should grant and revoke DAO_ROLE", async function () {
      const { passportNFT, user1 } = await loadFixture(deployDAOFixture);

      const DAO_ROLE = await passportNFT.DAO_ROLE();

      await passportNFT.grantRole(DAO_ROLE, user1.address);
      expect(await passportNFT.hasRole(DAO_ROLE, user1.address)).to.be.true;

      await passportNFT.revokeRole(DAO_ROLE, user1.address);
      expect(await passportNFT.hasRole(DAO_ROLE, user1.address)).to.be.false;
    });
  });

  describe("Pause Functionality", function () {
    it("Should allow admin to pause and unpause", async function () {
      const { passportNFT } = await loadFixture(deployDAOFixture);

      await passportNFT.emergencyPause();
      expect(await passportNFT.paused()).to.be.true;

      await passportNFT.emergencyUnpause();
      expect(await passportNFT.paused()).to.be.false;
    });

    it("Should prevent minting when paused", async function () {
      const { passportNFT, user1, owner } = await loadFixture(deployDAOFixture);

      const MINTER_ROLE = await passportNFT.MINTER_ROLE();
      await passportNFT.grantRole(MINTER_ROLE, owner.address);

      await passportNFT.emergencyPause();

      await expect(
        passportNFT.safeMint(user1.address)
      ).to.be.revertedWithCustomError(passportNFT, "EnforcedPause");
    });
  });

  describe("View Functions", function () {
    it("Should return correct token URI for minted tokens", async function () {
      const { passportNFT, user1, owner } = await loadFixture(deployDAOFixture);

      const MINTER_ROLE = await passportNFT.MINTER_ROLE();
      await passportNFT.grantRole(MINTER_ROLE, owner.address);

      await passportNFT.safeMint(user1.address);
      await passportNFT.safeMint(user1.address);

      expect(await passportNFT.tokenURI(1)).to.equal("ipfs://base/1");
      expect(await passportNFT.tokenURI(2)).to.equal("ipfs://base/2");
    });

    it("Should return correct total supply", async function () {
      const { passportNFT, user1, user2, owner } = await loadFixture(deployDAOFixture);

      const MINTER_ROLE = await passportNFT.MINTER_ROLE();
      await passportNFT.grantRole(MINTER_ROLE, owner.address);

      expect(await passportNFT.totalSupply()).to.equal(0);

      await passportNFT.safeMint(user1.address);
      await passportNFT.safeMint(user2.address);

      expect(await passportNFT.totalSupply()).to.equal(2);
    });

    it("Should support ERC721 interface", async function () {
      const { passportNFT } = await loadFixture(deployDAOFixture);

      // ERC721 interface ID: 0x80ac58cd
      expect(await passportNFT.supportsInterface("0x80ac58cd")).to.be.true;
    });
  });

  describe("Edge Cases", function () {
    it("Should handle minting to zero address gracefully", async function () {
      const { passportNFT, owner } = await loadFixture(deployDAOFixture);

      const MINTER_ROLE = await passportNFT.MINTER_ROLE();
      await passportNFT.grantRole(MINTER_ROLE, owner.address);

      await expect(
        passportNFT.safeMint(ethers.ZeroAddress)
      ).to.be.reverted;
    });

    it("Should handle sequential minting correctly", async function () {
      const { passportNFT, user1, owner } = await loadFixture(deployDAOFixture);

      const MINTER_ROLE = await passportNFT.MINTER_ROLE();
      await passportNFT.grantRole(MINTER_ROLE, owner.address);

      for (let i = 0; i < 10; i++) {
        await passportNFT.safeMint(user1.address);
      }

      expect(await passportNFT.balanceOf(user1.address)).to.equal(10);
      expect(await passportNFT.totalSupply()).to.equal(10);
    });
  });
});
