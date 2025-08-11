# Trovyn: Bitcoin-Backed Precious Metal Synthetic Assets

## Overview

Trovyn is a decentralized protocol built on Stacks that enables users to create synthetic precious metal assets backed by Bitcoin (STX). Users can "forge" synthetic metal tokens by depositing STX as collateral, maintaining a minimum backing ratio of 175% to ensure system stability and security.

## Key Features

- **Bitcoin-Backed Synthetic Assets**: Create synthetic precious metal tokens backed by STX collateral
- **Over-Collateralization**: Minimum 175% backing ratio ensures protocol stability
- **Multiple Metal Support**: Support for various precious metals (gold, silver, platinum, etc.)
- **Decentralized Valuation**: Authorized appraisers provide price feeds for metals
- **Commission-Based Revenue**: Protocol earns fees from forging, melting, and liquidation operations
- **Governance Controls**: Council-based parameter management and emergency controls
- **Waiting Periods**: Security mechanisms to prevent rapid exploitation

## Core Concepts

### Vaults
Individual user positions that hold:
- **Reserve Amount**: STX collateral deposited
- **Metal Tokens**: Synthetic metal tokens minted
- **Backing Ratio**: Current collateralization level
- **Timestamps**: Creation and last modification times

### Supported Operations
1. **Forging**: Deposit STX to mint synthetic metal tokens
2. **Melting**: Burn tokens to reclaim STX reserves (with waiting period)
3. **Reinforcing**: Add additional STX collateral to improve backing ratio

## Protocol Parameters

### Financial Limits
- **Minimum Forge Amount**: 0.5 STX (50,000,000 microSTX)
- **Maximum Forge Amount**: 200,000 STX (20,000,000,000,000 microSTX)
- **Minimum Backing Ratio**: 175%

### Commission Structure (Default)
- **Forging Commission**: 0.75% (75 basis points)
- **Melting Commission**: 0.4% (40 basis points)
- **Liquidation Fee**: 6% (600 basis points)

### Security Settings
- **Melting Waiting Period**: 15 blocks (~150 minutes)
- **Valuation Expiration**: 120 blocks (~20 hours)

## Smart Contract Functions

### Core User Operations

#### `forge-metal-tokens`
```clarity
(forge-metal-tokens (metal-id (string-ascii 10)) (reserve-amount uint) (token-amount uint))
```
Creates new synthetic metal tokens by depositing STX collateral.

**Parameters:**
- `metal-id`: Identifier for the precious metal (e.g., "gold", "silver")
- `reserve-amount`: Amount of STX to deposit as collateral
- `token-amount`: Amount of synthetic tokens to mint

**Requirements:**
- Backing ratio must be ≥ 175%
- Token amount within min/max limits
- Valid metal ID
- Fresh valuation data

#### `melt-metal-tokens`
```clarity
(melt-metal-tokens (metal-id (string-ascii 10)) (token-amount uint))
```
Burns synthetic tokens to reclaim STX reserves.

**Parameters:**
- `metal-id`: Metal identifier
- `token-amount`: Amount of tokens to burn

**Requirements:**
- Waiting period must have elapsed since last vault modification
- User must own sufficient tokens
- Proportional reserve return based on tokens melted

#### `reinforce-vault`
```clarity
(reinforce-vault (metal-id (string-ascii 10)) (amount uint))
```
Adds additional STX collateral to improve backing ratio.

### Administrative Functions

#### Council Management
- `appoint-councilor`: Add authorized council member
- `dismiss-councilor`: Remove council member
- `set-vault-lock-state`: Emergency vault locking
- `update-vault-commissions`: Modify fee structure
- `adjust-waiting-period`: Change security timeouts

#### Appraiser Management
- `certify-appraiser`: Authorize price feed providers
- `revoke-appraiser`: Remove appraiser authorization
- `appraise-metal`: Update metal valuations

#### System Configuration
- `register-metal`: Add new supported precious metals
- `claim-vault-earnings`: Withdraw protocol fees (master only)

### Read-Only Functions

#### Vault Information
- `get-vault-info`: Retrieve user vault details
- `check-backing-ratio`: Calculate current collateralization
- `get-metal-valuation`: Get current metal prices

#### System Status
- `get-commission-rates`: Current fee structure
- `get-vault-settings`: Protocol parameters
- `get-vault-earnings`: Accumulated protocol fees

## Usage Examples

### Creating a Gold-Backed Position

```clarity
;; Forge 1000 synthetic gold tokens with 2000 STX collateral
(contract-call? .goldvault forge-metal-tokens "gold" u2000000000000 u1000000000000)
```

### Adding Collateral

```clarity
;; Add 500 STX to existing gold vault
(contract-call? .goldvault reinforce-vault "gold" u500000000000)
```

### Melting Tokens

```clarity
;; Burn 500 gold tokens to reclaim STX (after waiting period)
(contract-call? .goldvault melt-metal-tokens "gold" u500000000000)
```

## Security Mechanisms

### Over-Collateralization
All vaults must maintain a minimum 175% backing ratio, providing a safety buffer against price volatility.

### Waiting Periods
A 15-block waiting period prevents immediate melting after vault modifications, reducing flash loan attack vectors.

### Valuation Freshness
Price feeds expire after 120 blocks, ensuring operations use recent market data.

### Emergency Controls
Council members can lock the vault system in emergency situations to prevent further operations.

## Governance Structure

### Roles and Permissions

#### Vault Master
- Ultimate system administrator
- Can appoint/dismiss councilors and appraisers
- Exclusive access to protocol earnings

#### Council Members
- Manage protocol parameters
- Update commission rates
- Control emergency locks
- Adjust waiting periods

#### Authorized Appraisers
- Provide metal price valuations
- Update price feeds
- Maintain valuation freshness

## Risk Considerations

### For Users
- **Liquidation Risk**: Insufficient backing ratio may lead to liquidation
- **Price Volatility**: Both STX and metal prices affect position value
- **Waiting Periods**: Funds are locked during waiting periods
- **Commission Costs**: Fees apply to all operations

### For Protocol
- **Oracle Risk**: Dependency on appraiser price feeds
- **Collateral Risk**: STX price volatility affects system backing
- **Governance Risk**: Council decisions affect all users

## Integration Guide

### Prerequisites
- Stacks wallet with STX balance
- Understanding of over-collateralized lending
- Awareness of liquidation risks

### Basic Integration Flow
1. Check supported metals and current valuations
2. Calculate required collateral for desired token amount
3. Execute forge transaction with sufficient backing ratio
4. Monitor backing ratio and add collateral if needed
5. Use waiting period before melting tokens

### Error Handling
The contract returns specific error codes for different failure conditions:
- `err-insufficient-reserves` (u201): Not enough collateral
- `err-minimum-forge` (u202): Below minimum forge amount
- `err-stale-valuation` (u208): Price data too old
- `err-waiting-period` (u215): Melting attempted too early

## Development and Testing

### Local Development
1. Deploy contract to local Stacks node
2. Initialize supported metals using `register-metal`
3. Set up appraisers and provide initial valuations
4. Test forging, reinforcing, and melting operations

### Production Deployment
1. Deploy contract with proper vault master
2. Appoint trusted council members and appraisers
3. Configure appropriate commission rates
4. Establish monitoring for backing ratios and valuations

## Economic Model

### Revenue Streams
- Forging commissions on new positions
- Melting commissions on position closure
- Liquidation fees from under-collateralized positions

### Value Proposition
- **For Users**: Exposure to precious metals without physical custody
- **For Protocol**: Fee-based revenue from synthetic asset creation
- **For Ecosystem**: Bitcoin-native synthetic assets with transparent backing

## Future Enhancements

Potential protocol improvements:
- Automated liquidation mechanisms
- Dynamic interest rates based on utilization
- Cross-collateral support
- Integration with DeFi protocols
- Governance token distribution