# USDCorp

A corporate treasury solution that automatically earns yield on USD token balances. Built on M0 protocol with flexible fee structures for different business segments.

## What It Does

USDCorp enables businesses to hold USD-backed tokens that continuously earn yield without complexity. No staking, no manual claiming unless you want to, no rebasing balances that break accounting systems.

**Key Features**
- Automatic yield accrual on all balances
- Flexible fee tiers based on business size
- Permissioned access with whitelist controls
- Clean accounting with non-rebasing tokens

## User Stories

**As a Corporate Treasurer**
> "I need our idle treasury balances to earn yield without changing our accounting systems. USDCorp tokens earn yield automatically while our balance stays constant, making it compatible with our existing financial reporting."

**As a Finance Operations Manager**
> "Onboarding new business units used to be manual and error-prone. With batch whitelisting, I can add 50 accounts with their appropriate fee tiers in a single transaction."

**As a CFO**
> "Different business units have different economics. Premium clients get 2.5% fees while smaller accounts pay 15%. This lets us segment our offering while using a single treasury solution."

**As a Compliance Officer**
> "Whitelist controls ensure only approved entities can hold tokens. I can check any account's status instantly and revoke access if needed."

**As a Business Development Lead**
> "We can offer strategic partners zero-fee accounts to incentivize adoption, while standard enterprise clients pay 10%. The tiered system makes pricing conversations straightforward."

## Fee Tiers

- **Premium** (2.5%) - Large enterprise treasuries
- **Standard** (5.0%) - Mid-market companies
- **Professional** (7.5%) - Growth-stage businesses
- **Enterprise** (10.0%) - Standard corporate accounts
- **Institutional** (15.0%) - Specialty segments
- **Zero** (0.0%) - Strategic partnerships

## Technical Foundation

Built on M0's MEarnerManager, which provides battle-tested yield accrual and permissioned access controls

## Development
```bash
forge install
forge t
forge script script/Deploy.sol --rpc-url mainnet --broadcast --verify
```
