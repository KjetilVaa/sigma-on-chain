// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Script, console} from "forge-std/Script.sol";
import {Base} from "./Base.s.sol";

import {MockUSDC} from "../src/mocks/MockUSDC.sol";
import {Treasury} from "../src/treasury/Treasury.sol";
import {MarketDeployer} from "../src/core/MarketDeployer.sol";
import {MarketFactory} from "../src/core/MarketFactory.sol";
import {MultiModelOracle} from "../src/oracle/MultiModelOracle.sol";

/// @title Deploy
/// @notice Deploy the entire Sigma Protocol to testnet
/// @dev Run with: forge script script/Deploy.s.sol --rpc-url $RPC_URL --broadcast --verify
contract Deploy is Base {
    function run() external {
        loadConfig();

        logHeader("Sigma Protocol Deployment");
        console.log("Deployer: %s", deployer);
        console.log("Multisig: %s", multisig);
        console.log("Chain ID: %s", block.chainid);
        console.log("");

        vm.startBroadcast(deployerPrivateKey);

        // Step 1: Deploy MockUSDC
        console.log("Deploying MockUSDC...");
        MockUSDC mockUsdc = new MockUSDC();
        mockUsdcAddress = address(mockUsdc);
        logDeployment("MockUSDC", mockUsdcAddress);

        // Step 2: Deploy Treasury
        console.log("Deploying Treasury...");
        Treasury treasury = new Treasury(deployer, lpShareBps);
        treasuryAddress = address(treasury);
        logDeployment("Treasury", treasuryAddress);

        // Step 3: Deploy MarketDeployer
        console.log("Deploying MarketDeployer...");
        MarketDeployer marketDeployer = new MarketDeployer();
        marketDeployerAddress = address(marketDeployer);
        logDeployment("MarketDeployer", marketDeployerAddress);

        // Step 4: Deploy MarketFactory
        console.log("Deploying MarketFactory...");
        MarketFactory factory = new MarketFactory(deployer, treasuryAddress, marketDeployerAddress, defaultFeeBps);
        marketFactoryAddress = address(factory);
        logDeployment("MarketFactory", marketFactoryAddress);

        // Step 5: Link Treasury to Factory
        console.log("Linking Treasury to Factory...");
        treasury.setFactory(marketFactoryAddress);

        // Step 6: Deploy MultiModelOracle
        console.log("Deploying MultiModelOracle...");
        MultiModelOracle oracle = new MultiModelOracle(deployer, multisig);
        multiModelOracleAddress = address(oracle);
        logDeployment("MultiModelOracle", multiModelOracleAddress);

        // Step 7: Whitelist MockUSDC as collateral
        console.log("Whitelisting MockUSDC as collateral...");
        factory.whitelistCollateral(mockUsdcAddress, true);

        // Step 8: Set deployer as market creator
        console.log("Setting deployer as market creator...");
        factory.setMarketCreator(deployer);

        // Step 9: Set required submissions to 1 for testnet (single node)
        console.log("Setting required submissions to 1...");
        oracle.setRequiredSubmissions(1);

        // Step 10: Register Oracle Nodes (if different addresses provided)
        console.log("Registering Oracle Nodes...");

        // Register node 1
        oracle.registerNode(oracleNode1, "claude");
        console.log("  Node 1 (claude): %s", oracleNode1);

        // Only register additional nodes if they're different addresses
        if (oracleNode2 != oracleNode1) {
            oracle.registerNode(oracleNode2, "gpt4");
            console.log("  Node 2 (gpt4): %s", oracleNode2);
        }

        if (oracleNode3 != oracleNode1 && oracleNode3 != oracleNode2) {
            oracle.registerNode(oracleNode3, "grok");
            console.log("  Node 3 (grok): %s", oracleNode3);
        }

        vm.stopBroadcast();

        // Log summary
        logHeader("Deployment Complete");
        console.log("");
        console.log("Add these to your .env file:");
        console.log("MOCK_USDC_ADDRESS=%s", mockUsdcAddress);
        console.log("TREASURY_ADDRESS=%s", treasuryAddress);
        console.log("MARKET_DEPLOYER_ADDRESS=%s", marketDeployerAddress);
        console.log("MARKET_FACTORY_ADDRESS=%s", marketFactoryAddress);
        console.log("MULTI_MODEL_ORACLE_ADDRESS=%s", multiModelOracleAddress);

        // Write deployment JSON
        _writeDeploymentJson();
    }

    /// @notice Write deployment addresses to JSON file
    function _writeDeploymentJson() internal {
        string memory json = string.concat(
            '{\n',
            '  "chainId": ', vm.toString(block.chainid), ',\n',
            '  "deployedAt": "', vm.toString(block.timestamp), '",\n',
            '  "contracts": {\n',
            '    "mockUSDC": "', vm.toString(mockUsdcAddress), '",\n',
            '    "treasury": "', vm.toString(treasuryAddress), '",\n',
            '    "marketDeployer": "', vm.toString(marketDeployerAddress), '",\n',
            '    "marketFactory": "', vm.toString(marketFactoryAddress), '",\n',
            '    "multiModelOracle": "', vm.toString(multiModelOracleAddress), '"\n',
            '  },\n',
            '  "config": {\n',
            '    "deployer": "', vm.toString(deployer), '",\n',
            '    "marketCreator": "', vm.toString(deployer), '",\n',
            '    "multisig": "', vm.toString(multisig), '",\n',
            '    "defaultFeeBps": ', vm.toString(defaultFeeBps), ',\n',
            '    "lpShareBps": ', vm.toString(lpShareBps), '\n',
            '  },\n',
            '  "oracleNodes": {\n',
            '    "node1": "', vm.toString(oracleNode1), '",\n',
            '    "node2": "', vm.toString(oracleNode2), '",\n',
            '    "node3": "', vm.toString(oracleNode3), '"\n',
            '  }\n',
            '}'
        );

        // Create deployments directory if it doesn't exist
        string memory dir = "deployments";
        vm.createDir(dir, true);

        // Write to chain-specific file
        string memory filename = string.concat(dir, "/", _getChainName(), ".json");
        vm.writeFile(filename, json);
        console.log("");
        console.log("Deployment JSON written to: %s", filename);
    }

    /// @notice Get chain name for file naming
    function _getChainName() internal view returns (string memory) {
        if (block.chainid == 84532) return "base-sepolia";
        if (block.chainid == 8453) return "base";
        if (block.chainid == 1) return "mainnet";
        if (block.chainid == 11155111) return "sepolia";
        if (block.chainid == 31337) return "anvil";
        return vm.toString(block.chainid);
    }
}
