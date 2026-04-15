// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Script, console} from "forge-std/Script.sol";
import {Base} from "./Base.s.sol";

import {MultiModelOracle} from "../src/oracle/MultiModelOracle.sol";
import {IMarket} from "../src/interfaces/IMarket.sol";

/// @title RequestResolution
/// @notice Request resolution for a market from the oracle
/// @dev Run with: MARKET_ADDRESS=0x... forge script script/RequestResolution.s.sol
contract RequestResolution is Base {
    function run() external {
        loadConfig();
        loadDeployedAddresses();

        // Load market address from environment
        address marketAddress = vm.envAddress("MARKET_ADDRESS");

        IMarket market = IMarket(marketAddress);
        MultiModelOracle oracle = MultiModelOracle(multiModelOracleAddress);

        logHeader("Request Resolution");
        console.log("Oracle: %s", multiModelOracleAddress);
        console.log("Market: %s", marketAddress);
        console.log("");

        // Check prerequisites
        uint256 resolutionTime = market.resolutionTime();
        console.log("Resolution Time: %s", resolutionTime);
        console.log("Current Time: %s", block.timestamp);

        if (block.timestamp < resolutionTime) {
            console.log("");
            console.log("ERROR: Resolution time not reached yet!");
            console.log("Wait %s more seconds", resolutionTime - block.timestamp);
            return;
        }

        if (market.isSettled()) {
            console.log("");
            console.log("ERROR: Market already settled!");
            return;
        }

        console.log("");

        vm.startBroadcast(deployerPrivateKey);

        bytes32 requestId = oracle.requestResolution(marketAddress);

        vm.stopBroadcast();

        console.log("Resolution requested successfully!");
        console.log("Request ID: %s", vm.toString(requestId));
        console.log("");
        console.log("Oracle nodes can now submit their resolutions.");
        console.log("Submission window: %s seconds", oracle.submissionWindow());
    }
}
