# Sigma Protocol — On-Chain

Smart contracts for Sigma, a prediction market protocol with continuous outcome distributions (mean + std dev) and multi-model AI oracle resolution. Built with Foundry, deployed on Base Sepolia.

## Architecture

- `core/` — `MarketFactory`, `MarketDeployer`, `Market`, `MarketPosition` (trading + LP)
- `oracle/` — `MultiModelOracle` (multi-node AI resolution with disputes), `SimpleOracle`
- `treasury/` — fee collection and LP/protocol split
- `token/` — `SigmaToken`
- `libraries/` — `NormalDistributionMath`, fixed-point helpers, errors
- `interfaces/` — external ABIs

## Quick Start

```bash
cp .env.example .env    # fill in RPC_URL, PRIVATE_KEY
forge install
forge build
forge test
```

## Deploy

```bash
make deploy                     # to $RPC_URL
make deploy-verify              # + Etherscan verification
```

See `Makefile` for market creation, oracle node registration, and resolution commands.

## Deployments

Base Sepolia addresses: [`deployments/base-sepolia.json`](deployments/base-sepolia.json)
