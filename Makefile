# Sigma Protocol - Makefile
# Usage: make <target>

# Load environment variables
-include .env

# Default RPC URL for local testing
RPC_URL ?= http://localhost:8545

# Forge script base command
FORGE_SCRIPT = forge script --rpc-url $(RPC_URL)

# ============ Deployment ============

# Deploy full protocol (testnet)
deploy:
	$(FORGE_SCRIPT) script/Deploy.s.sol --broadcast

# Deploy with verification (for public testnets)
deploy-verify:
	$(FORGE_SCRIPT) script/Deploy.s.sol --broadcast --verify --etherscan-api-key $(ETHERSCAN_API_KEY)

# Deploy to Anvil (local)
deploy-local:
	$(FORGE_SCRIPT) script/Deploy.s.sol --broadcast --rpc-url http://localhost:8545

# ============ Market Operations ============

# Create market with custom parameters (set env vars first)
create-market:
	$(FORGE_SCRIPT) script/CreateMarket.s.sol --broadcast

# ============ Oracle Operations ============

# Register a new oracle node
# Usage: make register-node addr=0x... name=claude
register-node:
	NODE_ADDRESS=$(addr) MODEL_NAME=$(name) \
	$(FORGE_SCRIPT) script/RegisterOracleNode.s.sol --broadcast

# Request resolution for a market
# Usage: make request-resolution market=0x...
request-resolution:
	MARKET_ADDRESS=$(market) \
	$(FORGE_SCRIPT) script/RequestResolution.s.sol --broadcast

# Finalize resolution for a market
# Usage: make finalize-resolution market=0x...
finalize-resolution:
	MARKET_ADDRESS=$(market) \
	$(FORGE_SCRIPT) script/FinalizeResolution.s.sol --broadcast

# ============ Admin Operations ============

# Whitelist a collateral token
# Usage: make whitelist-token token=0x...
whitelist-token:
	TOKEN_ADDRESS=$(token) \
	$(FORGE_SCRIPT) script/WhitelistCollateral.s.sol --broadcast

# ============ Status & Debugging ============

# View protocol status
status:
	$(FORGE_SCRIPT) script/ProtocolStatus.s.sol

# View specific market status
# Usage: make market-status market=0x...
market-status:
	MARKET_ADDRESS=$(market) $(FORGE_SCRIPT) script/ProtocolStatus.s.sol

# ============ Development ============

# Build contracts
build:
	forge build

# Run tests
test:
	forge test

# Run tests with verbosity
test-v:
	forge test -vvv

# Format code
fmt:
	forge fmt

# Gas report
gas:
	forge test --gas-report

# Clean build artifacts
clean:
	forge clean

# Start local Anvil node
anvil:
	anvil --block-time 1

# ============ Verification ============

# Verify a contract on Etherscan
# Usage: make verify contract=Treasury address=0x... args="0x... 8000"
verify:
	forge verify-contract $(address) $(contract) \
		--chain-id 84532 \
		--etherscan-api-key $(ETHERSCAN_API_KEY) \
		--constructor-args $(shell cast abi-encode "constructor(address,uint256)" $(args))

# ============ Help ============

help:
	@echo "Sigma Protocol - Available Commands"
	@echo ""
	@echo "Deployment:"
	@echo "  deploy              Deploy full protocol"
	@echo "  deploy-verify       Deploy with Etherscan verification"
	@echo "  deploy-local        Deploy to local Anvil"
	@echo ""
	@echo "Market Operations:"
	@echo "  create-btc-market   Create test BTC market (5 min)"
	@echo "  create-eth-market   Create test ETH market (5 min)"
	@echo "  create-market       Create market with env vars"
	@echo ""
	@echo "Oracle Operations:"
	@echo "  register-node       Register oracle node (addr=, name=)"
	@echo "  request-resolution  Request resolution (market=)"
	@echo "  finalize-resolution Finalize resolution (market=)"
	@echo ""
	@echo "Admin:"
	@echo "  whitelist-token     Whitelist collateral (token=)"
	@echo ""
	@echo "Status:"
	@echo "  status              View protocol status"
	@echo "  market-status       View market status (market=)"
	@echo ""
	@echo "Development:"
	@echo "  build               Build contracts"
	@echo "  test                Run tests"
	@echo "  anvil               Start local node"

.PHONY: deploy deploy-verify deploy-local create-btc-market create-eth-market \
        create-market register-node request-resolution finalize-resolution \
        whitelist-token status market-status build test test-v fmt gas clean \
        anvil verify help
