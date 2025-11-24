# OrdinalSwap

A cross-chain AMM pool for bridging and swapping tokenized Bitcoin Ordinals against Stacks NFT derivatives.

## Overview

OrdinalSwap is a decentralized exchange protocol built on the Stacks blockchain that enables liquidity provision and atomic swaps between bridged Ordinals tokens (SIP-010) and Stacks-native NFT derivatives (SIP-009) using an automated market maker (AMM) mechanism.

## Features

- **Cross-Chain AMM**: Constant product market maker (x * y = k) for Ordinal-NFT trading pairs
- **Bridge Integration**: Request and complete bridge transfers for Bitcoin Ordinals to Stacks
- **Liquidity Pools**: Create and manage pools with customizable swap fees
- **LP Token System**: Proportional LP token minting for liquidity providers
- **Oracle Price Feeds**: USD price tracking for Ordinal tokens
- **Slippage Protection**: Minimum output guarantees and deadline enforcement
- **Fee Structure**: Configurable swap fees (default 0.3%) with protocol fee sharing
- **Emergency Controls**: Contract-wide pause functionality and pool-specific status controls

## Technical Specifications

| Specification | Details |
|---------------|---------|
| Blockchain | Stacks |
| Language | Clarity |
| Version | 1.0.0 |
| NFT Standard | SIP-009 |
| Token Standard | SIP-010 |
| Default Swap Fee | 0.3% (30 basis points) |
| Protocol Fee Share | 16.67% of swap fees |
| Maximum Swap Fee | 10% (1000 basis points) |

### Error Codes

| Code | Constant | Description |
|------|----------|-------------|
| u1001 | ERR-NOT-AUTHORIZED | Caller not authorized for operation |
| u1002 | ERR-POOL-NOT-FOUND | Pool does not exist |
| u1003 | ERR-POOL-ALREADY-EXISTS | Pool already exists |
| u1004 | ERR-INSUFFICIENT-LIQUIDITY | Not enough liquidity in pool |
| u1005 | ERR-INVALID-AMOUNT | Invalid amount provided |
| u1006 | ERR-SLIPPAGE-TOO-HIGH | Output below minimum specified |
| u1007 | ERR-NFT-NOT-OWNED | Caller does not own the NFT |
| u1008 | ERR-POOL-PAUSED | Pool or contract is paused |
| u1009 | ERR-INVALID-FEE | Fee exceeds maximum allowed |
| u1010 | ERR-ZERO-LIQUIDITY | Zero liquidity in position |
| u1011 | ERR-BRIDGE-PENDING | Bridge request already pending |
| u1012 | ERR-INVALID-ORACLE | Invalid oracle configuration |
| u1013 | ERR-DEADLINE-PASSED | Transaction deadline exceeded |

## Installation

### Prerequisites

- [Clarinet](https://github.com/hirosystems/clarinet) - Clarity development environment
- [Stacks CLI](https://github.com/stacks-network/stacks.js) - For deployment

### Setup

1. Clone the repository:
```bash
git clone https://github.com/yourusername/OrdinalSwap.git
cd OrdinalSwap
```

2. Install dependencies:
```bash
clarinet integrate
```

3. Run tests:
```bash
clarinet test
```

4. Start local development environment:
```bash
clarinet console
```

## Usage Examples

### Creating a Pool

Create a new AMM pool with initial liquidity:

```clarity
(contract-call? .OrdinalSwap create-pool
  'SP...ORDINAL-TOKEN     ;; Bridged ordinal token principal
  'SP...NFT-DERIVATIVE    ;; NFT derivative principal
  'SP...LP-TOKEN          ;; LP token principal
  u1000000                ;; Initial ordinal amount
  u100                    ;; Initial NFT count
  u30                     ;; Swap fee (0.3%)
)
```

### Adding Liquidity

Add liquidity to an existing pool:

```clarity
(contract-call? .OrdinalSwap add-liquidity
  u0                      ;; Pool ID
  u500000                 ;; Ordinal amount to add
  (list u1 u2 u3)         ;; NFT IDs to deposit
  u400000                 ;; Minimum LP tokens expected
)
```

### Removing Liquidity

Remove liquidity and receive proportional share:

```clarity
(contract-call? .OrdinalSwap remove-liquidity
  u0                      ;; Pool ID
  u100000                 ;; LP tokens to burn
  u80000                  ;; Minimum ordinal tokens out
  u8                      ;; Minimum NFTs out
)
```

### Swapping Ordinals for NFTs

Execute a swap from Ordinal tokens to NFT derivatives:

```clarity
(contract-call? .OrdinalSwap swap-ordinal-for-nft
  u0                      ;; Pool ID
  u10000                  ;; Ordinal amount to swap
  u1                      ;; Minimum NFTs expected
  u150000                 ;; Deadline (block height)
)
```

### Swapping NFTs for Ordinals

Execute a swap from NFT derivatives to Ordinal tokens:

```clarity
(contract-call? .OrdinalSwap swap-nft-for-ordinal
  u0                      ;; Pool ID
  (list u5 u6 u7)         ;; NFT IDs to swap
  u25000                  ;; Minimum ordinals expected
  u150000                 ;; Deadline (block height)
)
```

### Getting Swap Quotes

Query expected output before executing:

```clarity
;; Get quote for ordinal to NFT swap
(contract-call? .OrdinalSwap get-ordinal-to-nft-quote u0 u10000)
;; Returns: { nft-out: uint, fee: uint }

;; Get quote for NFT to ordinal swap
(contract-call? .OrdinalSwap get-nft-to-ordinal-quote u0 u3)
;; Returns: { ordinal-out: uint, fee: uint }
```

### Bridge Requests

Initiate a bridge request for Bitcoin Ordinals:

```clarity
(contract-call? .OrdinalSwap initiate-bridge-request
  0x1234...               ;; Ordinal inscription ID (buff 64)
  u1000000                ;; Expected amount
)
```

## Contract Functions

### Public Functions

#### Pool Management

| Function | Description | Access |
|----------|-------------|--------|
| `create-pool` | Create new AMM pool with initial liquidity | Anyone |
| `add-liquidity` | Add liquidity to existing pool | Anyone |
| `remove-liquidity` | Remove liquidity from pool | LP holders |
| `set-pool-status` | Pause/unpause a pool | Owner/Creator |
| `update-swap-fee` | Update pool swap fee | Pool Creator |

#### Trading

| Function | Description | Access |
|----------|-------------|--------|
| `swap-ordinal-for-nft` | Swap Ordinal tokens for NFTs | Anyone |
| `swap-nft-for-ordinal` | Swap NFTs for Ordinal tokens | Anyone |

#### Bridge Operations

| Function | Description | Access |
|----------|-------------|--------|
| `initiate-bridge-request` | Request bridge transfer from Bitcoin | Anyone |
| `complete-bridge-request` | Complete pending bridge request | Owner |

#### Administration

| Function | Description | Access |
|----------|-------------|--------|
| `update-oracle-price` | Update USD price for Ordinal token | Owner |
| `withdraw-protocol-fees` | Withdraw accumulated protocol fees | Owner |
| `emergency-pause` | Pause/unpause entire contract | Owner |

### Read-Only Functions

| Function | Description |
|----------|-------------|
| `get-pool` | Get pool configuration and state |
| `get-lp-position` | Get user's LP position in a pool |
| `get-bridge-request` | Get bridge request details |
| `get-oracle-price` | Get current oracle price for token |
| `get-ordinal-to-nft-quote` | Calculate swap output (ordinal to NFT) |
| `get-nft-to-ordinal-quote` | Calculate swap output (NFT to ordinal) |
| `get-reserves` | Get current pool reserves |
| `get-pool-count` | Get total number of pools |
| `get-protocol-fee-recipient` | Get protocol fee recipient address |
| `get-total-protocol-fees` | Get accumulated protocol fees |
| `is-contract-paused` | Check if contract is paused |
| `get-price-impact` | Calculate price impact for swap |

## Deployment Guide

### Testnet Deployment

1. Configure your Clarinet.toml with testnet settings:
```toml
[project]
name = "OrdinalSwap"

[[project.contracts]]
path = "contracts/OrdinalSwap.clar"
```

2. Deploy to testnet:
```bash
clarinet deploy --testnet
```

### Mainnet Deployment

1. Ensure thorough testing on testnet
2. Complete security audit
3. Update deployment settings for mainnet:
```bash
clarinet deploy --mainnet
```

### Post-Deployment Setup

1. **Initialize Oracle**: Set up oracle price feeds for supported Ordinal tokens
2. **Create Initial Pools**: Deploy initial liquidity pools
3. **Transfer Ownership**: If applicable, transfer contract ownership to multisig

## Security Notes

### Access Control

- **Contract Owner**: Has administrative privileges including emergency pause, oracle updates, bridge completion, and protocol fee withdrawal
- **Pool Creators**: Can update swap fees and pool status for their pools
- **LP Holders**: Can only remove liquidity proportional to their LP balance

### Risk Considerations

1. **Smart Contract Risk**: This contract has not been audited. Use at your own risk.
2. **Impermanent Loss**: Liquidity providers are exposed to impermanent loss when asset prices diverge.
3. **Bridge Risk**: Cross-chain bridge operations depend on trusted relayers.
4. **Oracle Risk**: Price feeds depend on oracle updates and may be subject to manipulation.
5. **Slippage**: Large swaps may experience significant slippage due to AMM mechanics.

### Best Practices

- Always use deadline parameters to protect against stale transactions
- Set appropriate minimum output amounts to protect against slippage
- Monitor pool reserves and k-value for unexpected changes
- Verify pool parameters before providing liquidity

### Emergency Procedures

The contract owner can:
- Pause the entire contract using `emergency-pause`
- Pause individual pools using `set-pool-status`

### Known Limitations

- Maximum of 20 NFTs can be deposited/swapped in a single transaction
- Swap fees capped at 10% (1000 basis points)
- Bridge requests require trusted relayer for completion

## Architecture

```
OrdinalSwap
|-- Traits
|   |-- sip009-nft-trait (NFT standard)
|   |-- sip010-ft-trait (Token standard)
|
|-- Data Structures
|   |-- pools (Pool configuration)
|   |-- pool-nfts (NFT tracking)
|   |-- lp-positions (LP balances)
|   |-- bridge-requests (Bridge state)
|   |-- pending-swaps (Swap orders)
|   |-- oracle-prices (Price feeds)
|
|-- Core Functions
|   |-- Pool Management
|   |-- Swap Execution
|   |-- Bridge Operations
|   |-- Administration
```

## License

This project is licensed under the MIT License - see the LICENSE file for details.

## Contributing

1. Fork the repository
2. Create your feature branch (`git checkout -b feature/amazing-feature`)
3. Commit your changes (`git commit -m 'Add amazing feature'`)
4. Push to the branch (`git push origin feature/amazing-feature`)
5. Open a Pull Request

## Support

For questions and support, please open an issue in the GitHub repository.

---

**Disclaimer**: This software is provided "as is" without warranty of any kind. Users should perform their own due diligence before interacting with the contract.
