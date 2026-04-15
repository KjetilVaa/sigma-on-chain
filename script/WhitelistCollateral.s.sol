// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Script, console} from "forge-std/Script.sol";
import {Base} from "./Base.s.sol";

import {MarketFactory} from "../src/core/MarketFactory.sol";

/// @title WhitelistCollateral
/// @notice Whitelist a collateral token in the MarketFactory
/// @dev Run with: TOKEN_ADDRESS=0x... forge script script/WhitelistCollateral.s.sol
contract WhitelistCollateral is Base {
    function run() external {
        loadConfig();
        loadDeployedAddresses();

        // Load token address from environment
        address tokenAddress = vm.envAddress("TOKEN_ADDRESS");

        logHeader("Whitelist Collateral");
        console.log("Factory: %s", marketFactoryAddress);
        console.log("Token: %s", tokenAddress);
        console.log("");

        vm.startBroadcast(deployerPrivateKey);

        MarketFactory factory = MarketFactory(marketFactoryAddress);
        factory.whitelistCollateral(tokenAddress, true);

        vm.stopBroadcast();

        console.log("Token whitelisted successfully!");
        console.log("Is Whitelisted: %s", factory.whitelistedCollateral(tokenAddress));
    }
}
