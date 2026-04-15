// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Script, console} from "forge-std/Script.sol";
import {Base} from "./Base.s.sol";

import {MultiModelOracle} from "../src/oracle/MultiModelOracle.sol";

/// @title RegisterOracleNode
/// @notice Register a new oracle node in the MultiModelOracle
/// @dev Run with: NODE_ADDRESS=0x... MODEL_NAME=claude forge script script/RegisterOracleNode.s.sol
contract RegisterOracleNode is Base {
    function run() external {
        loadConfig();
        loadDeployedAddresses();

        // Load node parameters from environment
        address nodeAddress = vm.envAddress("NODE_ADDRESS");
        string memory modelName = vm.envString("MODEL_NAME");

        logHeader("Register Oracle Node");
        console.log("Oracle: %s", multiModelOracleAddress);
        console.log("Node Address: %s", nodeAddress);
        console.log("Model Name: %s", modelName);
        console.log("");

        vm.startBroadcast(deployerPrivateKey);

        MultiModelOracle oracle = MultiModelOracle(multiModelOracleAddress);
        oracle.registerNode(nodeAddress, modelName);

        vm.stopBroadcast();

        console.log("Node registered successfully!");
        console.log("Active Node Count: %s", oracle.getActiveNodeCount());
    }
}
