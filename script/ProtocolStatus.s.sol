// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Script, console} from "forge-std/Script.sol";
import {IERC20} from "@openzeppelin/token/ERC20/IERC20.sol";
import {Base} from "./Base.s.sol";

import {MockUSDC} from "../src/mocks/MockUSDC.sol";
import {Treasury} from "../src/treasury/Treasury.sol";
import {Market} from "../src/core/Market.sol";
import {MarketFactory} from "../src/core/MarketFactory.sol";
import {MultiModelOracle} from "../src/oracle/MultiModelOracle.sol";
import {IMarket} from "../src/interfaces/IMarket.sol";
import {IMultiModelOracle} from "../src/interfaces/IMultiModelOracle.sol";

/// @title ProtocolStatus
/// @notice Read-only script to display protocol state
/// @dev Run with: forge script script/ProtocolStatus.s.sol --rpc-url $RPC_URL
contract ProtocolStatus is Base {
    function run() external view {
        // Try to load deployed addresses, with graceful fallback
        address usdc = vm.envOr("MOCK_USDC_ADDRESS", address(0));
        address treasury = vm.envOr("TREASURY_ADDRESS", address(0));
        address deployer = vm.envOr("MARKET_DEPLOYER_ADDRESS", address(0));
        address factory = vm.envOr("MARKET_FACTORY_ADDRESS", address(0));
        address oracle = vm.envOr("MULTI_MODEL_ORACLE_ADDRESS", address(0));

        logHeader("Sigma Protocol Status");
        console.log("Chain ID: %s", block.chainid);
        console.log("Block: %s", block.number);
        console.log("Timestamp: %s", block.timestamp);
        console.log("");

        // Contract Addresses
        logHeader("Contract Addresses");
        console.log("MockUSDC: %s", usdc);
        console.log("Treasury: %s", treasury);
        console.log("MarketDeployer: %s", deployer);
        console.log("MarketFactory: %s", factory);
        console.log("MultiModelOracle: %s", oracle);

        if (usdc == address(0) || treasury == address(0) || factory == address(0) || oracle == address(0)) {
            console.log("");
            console.log("WARNING: Some addresses not set. Set environment variables.");
            return;
        }

        // Treasury Status
        logHeader("Treasury");
        Treasury t = Treasury(treasury);
        console.log("Owner: %s", t.owner());
        console.log("Linked Factory: %s", t.factory());
        console.log("LP Share: %s bps", t.lpShareBps());
        console.log("USDC Balance: %s", IERC20(usdc).balanceOf(treasury));
        console.log("USDC Collected Fees: %s", t.collectedFees(usdc));

        // Factory Status
        logHeader("Market Factory");
        MarketFactory f = MarketFactory(factory);
        console.log("Owner: %s", f.owner());
        console.log("Linked Treasury: %s", f.treasury());
        console.log("Linked Deployer: %s", address(f.deployer()));
        console.log("Default Fee: %s bps", f.defaultTradingFeeBps());
        console.log("Markets Created: %s", f.getMarketCount());
        console.log("USDC Whitelisted: %s", f.whitelistedCollateral(usdc));

        // Oracle Status
        logHeader("Multi Model Oracle");
        MultiModelOracle o = MultiModelOracle(oracle);
        console.log("Owner: %s", o.owner());
        console.log("Multisig: %s", o.humanMultisig());
        console.log("Required Submissions: %s", o.requiredSubmissions());
        console.log("Submission Window: %s seconds", o.submissionWindow());
        console.log("Challenge Window: %s seconds", o.challengeWindow());
        console.log("Total Nodes: %s", o.getNodeCount());
        console.log("Active Nodes: %s", o.getActiveNodeCount());

        // List all markets
        if (f.getMarketCount() > 0) {
            logHeader("Markets");
            address[] memory markets = f.getAllMarkets();
            for (uint256 i = 0; i < markets.length && i < 10; i++) {
                _logMarketInfo(markets[i], i);
            }
            if (markets.length > 10) {
                console.log("... and %s more markets", markets.length - 10);
            }
        }

        // Check specific market if provided
        address specificMarket = vm.envOr("MARKET_ADDRESS", address(0));
        if (specificMarket != address(0)) {
            logHeader("Specific Market Details");
            _logMarketDetails(specificMarket, oracle);
        }
    }

    function _logMarketInfo(address market, uint256 index) internal view {
        IMarket m = IMarket(market);
        Market mkt = Market(market);
        (int256 mean, uint256 stdDev, uint256 k) = m.getCurrentDistribution();

        console.log("");
        console.log("Market #%s: %s", index, market);
        console.log("  Factory: %s", mkt.factory());
        console.log("  Settled: %s", m.isSettled());
        console.log("  Resolution Time: %s", m.resolutionTime());
        console.log("  Mean: %s", uint256(mean));
        console.log("  StdDev: %s", stdDev);
        console.log("  K: %s", k);
        console.log("  Total Backing: %s", m.totalBacking());
    }

    function _logMarketDetails(address market, address oracleAddr) internal view {
        IMarket m = IMarket(market);
        Market mkt = Market(market);
        MultiModelOracle o = MultiModelOracle(oracleAddr);

        console.log("Market: %s", market);
        console.log("Factory: %s", mkt.factory());
        console.log("");

        // Market state
        (int256 mean, uint256 stdDev, uint256 k) = m.getCurrentDistribution();
        console.log("Distribution:");
        console.log("  Mean: %s", uint256(mean));
        console.log("  StdDev: %s", stdDev);
        console.log("  K: %s", k);
        console.log("");

        console.log("Bounds:");
        console.log("  Lower: %s", uint256(m.outcomeLowerBound()));
        console.log("  Upper: %s", uint256(m.outcomeUpperBound()));
        console.log("");

        console.log("Status:");
        console.log("  Settled: %s", m.isSettled());
        console.log("  Resolution Time: %s", m.resolutionTime());
        console.log("  Total Backing: %s", m.totalBacking());
        console.log("  Total Collateral: %s", m.totalCollateral());

        if (m.isSettled()) {
            console.log("  Final Value: %s", uint256(m.getFinalValue()));
        }

        // Resolution info
        console.log("");
        console.log("Resolution Info:");
        IMultiModelOracle.ResolutionInfo memory info = o.getResolutionInfo(market);
        console.log("  State: %s", uint256(info.state));
        console.log("  Requested At: %s", info.requestedAt);
        console.log("  Consensus Reached At: %s", info.consensusReachedAt);
        console.log("  Consensus Value: %s", uint256(info.consensusValue));
        console.log("  Submission Count: %s", info.submissionCount);
    }
}
