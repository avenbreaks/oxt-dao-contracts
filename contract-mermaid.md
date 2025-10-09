```mermaid
sequenceDiagram
    participant U as 👤 User
    participant SC as 🔗 SubgraphConnector
    participant SM as ⚡ StakeManager
    participant DC as 🏛️ DAOCore
    participant ES as 📈 ExperienceSystem
    participant PN as 🎫 PassportNFT
    participant PM as 📋 ProposalManager
    participant VS as 🗳️ VotingSystem
    participant GR as 💰 GovernanceRewards
    participant TR as 💼 Treasury

    Note over U,TR: 🚀 PHASE 1: USER REGISTRATION & SETUP
    
    U->>SM: Stake tokens (10k validator / 1k delegator)
    SM->>SC: Verify stake data
    SC-->>SM: Validate with subgraph
    SM->>DC: Register user with stake amount
    
    DC->>ES: Initialize EXP (Base: 100)
    ES->>ES: Calculate EXP: Base + Stake + Time
    ES-->>DC: Return user level
    
    DC->>PN: Mint passport NFT based on level
    PN->>PN: Determine tier (Citizen/Sentinel/Celestial)
    PN-->>DC: Passport minted with tier
    
    DC-->>U: ✅ Registration complete with passport

    Note over U,TR: 🗳️ PHASE 2: PROPOSAL CREATION & VOTING
    
    U->>PM: Create proposal (with min stake check)
    PM->>PN: Verify passport tier
    PN-->>PM: Confirm governance rights
    PM->>PM: Set voting period & requirements
    PM-->>U: 📋 Proposal created

    U->>VS: Vote on proposal
    VS->>SM: Get user stake amount
    VS->>PN: Get passport tier
    VS->>VS: Calculate voting power: Base + Stake + Tier + Validator + Lock
    VS->>PM: Update proposal vote counts
    VS->>ES: Award governance XP (+10 per vote)
    VS-->>U: ✅ Vote recorded

    Note over U,TR: 💰 PHASE 3: REWARD CALCULATION & DISTRIBUTION
    
    PM->>VS: Voting period ended
    VS->>VS: Finalize voting results
    VS->>GR: Distribute vote mining rewards
    
    GR->>SM: Get voter stake amounts
    GR->>PN: Get voter passport tiers
    GR->>GR: Calculate rewards: Base × Stake × Tier × Lock × Activity
    GR->>GR: Create reward claims
    
    alt Small reward (≤100 tokens)
        GR->>TR: Auto-approve & transfer
        TR-->>U: 💵 Reward paid instantly
    else Large reward (>100 tokens)
        GR->>GR: Queue for manual approval
        Note over GR: Admin approval required
    end

    Note over U,TR: 📊 PHASE 4: EXPERIENCE & LEVEL PROGRESSION
    
    loop Every action
        ES->>SM: Get current stake
        ES->>SC: Get governance activity
        ES->>ES: Recalculate EXP: Base(100) + Stake/1000 + Gov×50 + Time×10
        
        alt Level increased
            ES->>PN: Trigger passport upgrade
            PN->>PN: Check new tier eligibility
            PN->>PN: Upgrade passport tier if qualified
            PN-->>U: 🏆 Passport upgraded!
        end
    end

    Note over U,TR: 📅 PHASE 5: SEASON SYSTEM (Every 3 Months)
    
    Note over VS,GR: Season Reset & Leaderboard
    VS->>VS: Calculate top 100 voters
    VS->>VS: Calculate top 10 validators
    
    GR->>GR: Distribute season rewards
    GR->>U: Award Polaris Medal NFT (Top 100)
    GR->>U: Award Validator Badge (Top 10)
    
    Note over U,TR: 🔄 PHASE 6: PROPOSAL EXECUTION
    
    PM->>PM: Check quorum & threshold met
    alt Proposal succeeded
        PM->>TR: Execute treasury allocation
        TR->>TR: Transfer funds to recipient
        PM->>GR: Award proposal success bonus
        GR-->>U: 🎁 Success bonus reward
    else Proposal failed
        PM->>PM: Mark as failed
        Note over PM: No execution
    end

    Note over U,TR: 🔧 ONGOING: DATA SYNCHRONIZATION
    
    loop Continuous
        SC->>SC: Monitor blockchain data
        SC->>SM: Update validator/delegator data
        SC->>ES: Sync network statistics
        SC->>DC: Validate data integrity
    end
```