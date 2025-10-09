const { ethers, upgrades } = require("hardhat");

/**
 * Deploy all DAO contracts for testing
 * Returns deployed contract instances and signers
 */
async function deployDAOFixture() {
  const [owner, user1, user2, user3, treasurer, operator] = await ethers.getSigners();

  // Deploy Mock ERC20 Token for testing
  const MockERC20 = await ethers.getContractFactory("MockERC20");
  const stakingToken = await MockERC20.deploy("Staking Token", "STK", ethers.parseEther("10000000"));
  await stakingToken.waitForDeployment();

  const rewardToken = await MockERC20.deploy("Reward Token", "RWD", ethers.parseEther("10000000"));
  await rewardToken.waitForDeployment();

  // Deploy DAOCore
  const DAOCore = await ethers.getContractFactory("DAOCore");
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

  const daoCore = await upgrades.deployProxy(
    DAOCore,
    [owner.address, emptyRegistry],
    { initializer: "initialize", kind: "uups" }
  );
  await daoCore.waitForDeployment();

  // Deploy PassportNFT
  const PassportNFT = await ethers.getContractFactory("PassportNFT");
  const passportNFT = await upgrades.deployProxy(
    PassportNFT,
    [owner.address, "OnchainID Passport", "NID", "ipfs://base/"],
    { initializer: "initialize", kind: "uups" }
  );
  await passportNFT.waitForDeployment();

  // Deploy SubgraphConnector
  const SubgraphConnector = await ethers.getContractFactory("SubgraphConnector");
  const subgraphConnector = await upgrades.deployProxy(
    SubgraphConnector,
    [owner.address, 3600, 86400],
    { initializer: "initialize", kind: "uups" }
  );
  await subgraphConnector.waitForDeployment();

  // Deploy StakeManager
  const StakeManager = await ethers.getContractFactory("StakeManager");
  const stakeManager = await upgrades.deployProxy(
    StakeManager,
    [owner.address, await daoCore.getAddress(), await subgraphConnector.getAddress()],
    { initializer: "initialize", kind: "uups" }
  );
  await stakeManager.waitForDeployment();

  // Deploy ExperienceSystem
  const ExperienceSystem = await ethers.getContractFactory("ExperienceSystem");
  const experienceSystem = await upgrades.deployProxy(
    ExperienceSystem,
    [owner.address, await stakeManager.getAddress()],
    { initializer: "initialize", kind: "uups" }
  );
  await experienceSystem.waitForDeployment();

  // Deploy ProposalManager
  const ProposalManager = await ethers.getContractFactory("ProposalManager");
  const proposalManager = await upgrades.deployProxy(
    ProposalManager,
    [owner.address, await stakeManager.getAddress(), await passportNFT.getAddress()],
    { initializer: "initialize", kind: "uups" }
  );
  await proposalManager.waitForDeployment();

  // Deploy VotingSystem
  const VotingSystem = await ethers.getContractFactory("VotingSystem");
  const votingSystem = await upgrades.deployProxy(
    VotingSystem,
    [owner.address, await stakeManager.getAddress(), await passportNFT.getAddress(), await proposalManager.getAddress()],
    { initializer: "initialize", kind: "uups" }
  );
  await votingSystem.waitForDeployment();

  // Deploy TreasuryManager
  const TreasuryManager = await ethers.getContractFactory("TreasuryManager");
  const treasuryManager = await upgrades.deployProxy(
    TreasuryManager,
    [
      owner.address,
      await stakingToken.getAddress(),
      await proposalManager.getAddress(),
      [owner.address, treasurer.address],
      1
    ],
    { initializer: "initialize", kind: "uups" }
  );
  await treasuryManager.waitForDeployment();

  // Deploy GovernanceRewards
  const GovernanceRewards = await ethers.getContractFactory("GovernanceRewards");
  const governanceRewards = await upgrades.deployProxy(
    GovernanceRewards,
    [
      owner.address,
      await daoCore.getAddress(),
      await treasuryManager.getAddress(),
      await stakeManager.getAddress(),
      await passportNFT.getAddress()
    ],
    { initializer: "initialize", kind: "uups" }
  );
  await governanceRewards.waitForDeployment();

  // Deploy VestingManager
  const VestingManager = await ethers.getContractFactory("VestingManager");
  const vestingManager = await upgrades.deployProxy(
    VestingManager,
    [owner.address],
    { initializer: "initialize", kind: "uups" }
  );
  await vestingManager.waitForDeployment();

  // Deploy RewardPoolManager
  const RewardPoolManager = await ethers.getContractFactory("RewardPoolManager");
  const rewardPoolManager = await upgrades.deployProxy(
    RewardPoolManager,
    [owner.address],
    { initializer: "initialize", kind: "uups" }
  );
  await rewardPoolManager.waitForDeployment();

  // Deploy RewardDistributorV2
  const RewardDistributorV2 = await ethers.getContractFactory("RewardDistributorV2");
  const rewardDistributorV2 = await upgrades.deployProxy(
    RewardDistributorV2,
    [
      owner.address,
      await vestingManager.getAddress(),
      await rewardPoolManager.getAddress()
    ],
    { initializer: "initialize", kind: "uups" }
  );
  await rewardDistributorV2.waitForDeployment();

  // Setup roles and permissions
  const DAO_ROLE = await passportNFT.DAO_ROLE();
  const MINTER_ROLE = await passportNFT.MINTER_ROLE();
  const DISTRIBUTOR_ROLE = await vestingManager.DISTRIBUTOR_ROLE();
  const POOL_MANAGER_ROLE = await rewardPoolManager.POOL_MANAGER_ROLE();

  // Grant roles
  await daoCore.updateContract("stakeManager", await stakeManager.getAddress());
  await daoCore.updateContract("experienceSystem", await experienceSystem.getAddress());
  await daoCore.updateContract("passportNFT", await passportNFT.getAddress());
  await daoCore.updateContract("proposalManager", await proposalManager.getAddress());
  await daoCore.updateContract("votingSystem", await votingSystem.getAddress());

  await passportNFT.grantRole(DAO_ROLE, await daoCore.getAddress());
  await passportNFT.grantRole(MINTER_ROLE, await daoCore.getAddress());
  await stakeManager.grantRole(DAO_ROLE, await daoCore.getAddress());
  await experienceSystem.grantRole(DAO_ROLE, await daoCore.getAddress());
  await proposalManager.grantRole(DAO_ROLE, await daoCore.getAddress());
  await votingSystem.grantRole(DAO_ROLE, await daoCore.getAddress());
  await governanceRewards.grantRole(DAO_ROLE, await daoCore.getAddress());

  await vestingManager.grantRole(DISTRIBUTOR_ROLE, await rewardDistributorV2.getAddress());
  await rewardPoolManager.grantRole(POOL_MANAGER_ROLE, await rewardDistributorV2.getAddress());

  return {
    daoCore,
    passportNFT,
    subgraphConnector,
    stakeManager,
    experienceSystem,
    proposalManager,
    votingSystem,
    treasuryManager,
    governanceRewards,
    vestingManager,
    rewardPoolManager,
    rewardDistributorV2,
    stakingToken,
    rewardToken,
    owner,
    user1,
    user2,
    user3,
    treasurer,
    operator
  };
}

/**
 * Deploy minimal fixture (core contracts only)
 */
async function deployCoreFixture() {
  const [owner, user1, user2] = await ethers.getSigners();

  const DAOCore = await ethers.getContractFactory("DAOCore");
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

  const daoCore = await upgrades.deployProxy(
    DAOCore,
    [owner.address, emptyRegistry],
    { initializer: "initialize", kind: "uups" }
  );
  await daoCore.waitForDeployment();

  return { daoCore, owner, user1, user2 };
}

/**
 * Deploy mock ERC20 token
 */
async function deployMockToken(name, symbol, totalSupply) {
  const MockERC20 = await ethers.getContractFactory("MockERC20");
  const token = await MockERC20.deploy(name, symbol, totalSupply);
  await token.waitForDeployment();
  return token;
}

module.exports = {
  deployDAOFixture,
  deployCoreFixture,
  deployMockToken
};
