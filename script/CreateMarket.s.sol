// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Script, console} from "forge-std/Script.sol";
import {IERC20} from "@openzeppelin/token/ERC20/IERC20.sol";
import {Base} from "./Base.s.sol";

import {MarketFactory} from "../src/core/MarketFactory.sol";
import {IMarket} from "../src/interfaces/IMarket.sol";

/// @title CreateMarket
/// @notice Create a new prediction market
/// @dev Run with environment variables or modify defaults below
contract CreateMarket is Base {
    function run() external {
        loadConfig();
        loadDeployedAddresses();

        // Load market parameters from environment (with sensible defaults)
        string memory question = vm.envOr("QUESTION", string("BTC/USD price at resolution"));
        uint256 startTime = vm.envOr("START_TIME", block.timestamp); // Trading starts immediately by default
        uint256 resolutionTime = vm.envOr("RESOLUTION_TIME", block.timestamp + 1 hours);
        int256 lowerBound = vm.envOr("LOWER_BOUND", int256(0));
        int256 upperBound = vm.envOr("UPPER_BOUND", int256(200_000 * 1e18)); // $200k max
        int256 initialMean = vm.envOr("INITIAL_MEAN", int256(100_000 * 1e18)); // $100k
        uint256 initialStdDev = vm.envOr("INITIAL_STD_DEV", uint256(10_000 * 1e18)); // $10k stddev
        uint256 initialK = vm.envOr("INITIAL_K", uint256(1e18));
        uint256 initialBacking = vm.envOr("INITIAL_BACKING", uint256(1000 * 1e18)); // 1000 USDC (18 decimals)
        uint256 tradingFeeBps = vm.envOr("TRADING_FEE_BPS", uint256(30)); // 0.3%

        logHeader("Create Market");
        console.log("Factory: %s", marketFactoryAddress);
        console.log("Oracle: %s", multiModelOracleAddress);
        console.log("Collateral: %s", mockUsdcAddress);
        console.log("");
        console.log("Question: %s", question);
        console.log("Start Time: %s", startTime);
        console.log("Resolution Time: %s", resolutionTime);
        console.log("Initial Mean: %s", uint256(initialMean));
        console.log("Initial StdDev: %s", initialStdDev);
        console.log("Initial Backing: %s", initialBacking);
        console.log("");

        vm.startBroadcast(deployerPrivateKey);

        // Approve factory to spend collateral
        IERC20(mockUsdcAddress).approve(marketFactoryAddress, initialBacking);

        // Create market params
        IMarket.MarketParams memory params = IMarket.MarketParams({
            question: question,
            startTime: startTime,
            resolutionTime: resolutionTime,
            outcomeLowerBound: lowerBound,
            outcomeUpperBound: upperBound,
            collateralToken: mockUsdcAddress,
            oracle: multiModelOracleAddress,
            tradingFeeBps: tradingFeeBps
        });

        // Create market
        MarketFactory factory = MarketFactory(marketFactoryAddress);
        (address market, uint256 positionId) = factory.createMarket(
            params,
            initialMean,
            initialStdDev,
            initialK,
            initialBacking
        );

        vm.stopBroadcast();

        logHeader("Market Created");
        console.log("Market Address: %s", market);
        console.log("LP Position ID: %s", positionId);
        console.log("");
        console.log("Set MARKET_ADDRESS=%s for other scripts", market);
    }
}
