// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test, console2} from "forge-std/Test.sol";
import {IERC20} from "@openzeppelin/token/ERC20/IERC20.sol";

import {Market} from "../../src/core/Market.sol";
import {MarketDeployer} from "../../src/core/MarketDeployer.sol";
import {MarketFactory} from "../../src/core/MarketFactory.sol";
import {MarketPosition} from "../../src/core/MarketPosition.sol";
import {SimpleOracle} from "../../src/oracle/SimpleOracle.sol";
import {Treasury} from "../../src/treasury/Treasury.sol";
import {SigmaToken} from "../../src/token/SigmaToken.sol";
import {IMarket} from "../../src/interfaces/IMarket.sol";
import {BaseTest, MockERC20} from "../BaseTest.sol";

/// @title MarketLifecycleTest
/// @notice Integration tests for full market lifecycle
contract MarketLifecycleTest is BaseTest {
    MarketFactory public factory;
    SimpleOracle public oracleContract;
    Treasury public treasuryContract;

    // Market parameters
    string constant QUESTION = "What will ETH price be on Jan 1, 2025?";
    uint256 constant RESOLUTION_TIME = 30 days;
    int256 constant LOWER_BOUND = 0;
    int256 constant UPPER_BOUND = 10000e18; // $10,000
    int256 constant INITIAL_MEAN = 3000e18; // $3,000
    uint256 constant INITIAL_STD_DEV = 500e18; // $500
    uint256 constant INITIAL_K = 1e18;
    uint256 constant INITIAL_BACKING = 10000e18; // 10,000 USDC

    function setUp() public override {
        super.setUp();

        // Deploy oracle
        oracleContract = new SimpleOracle(owner);

        // Deploy treasury (80% LP, 20% treasury)
        treasuryContract = new Treasury(owner, 8000);

        // Deploy deployer and factory
        MarketDeployer deployer = new MarketDeployer();
        factory = new MarketFactory(owner, address(treasuryContract), address(deployer), 30); // 0.3% fee

        // Whitelist USDC as collateral and enable permissionless mode
        vm.startPrank(owner);
        factory.whitelistCollateral(address(usdc), true);
        factory.setPermissionless(true);
        vm.stopPrank();

        // Fund alice with more USDC for market creation
        usdc.mint(alice, 100_000e18);
    }

    // ============ Full Lifecycle Test ============

    function test_FullMarketLifecycle() public {
        // === 1. Create Market ===
        IMarket.MarketParams memory params = IMarket.MarketParams({
            question: QUESTION,
            startTime: block.timestamp,
            resolutionTime: block.timestamp + RESOLUTION_TIME,
            outcomeLowerBound: LOWER_BOUND,
            outcomeUpperBound: UPPER_BOUND,
            collateralToken: address(usdc),
            oracle: address(oracleContract),
            tradingFeeBps: 30
        });

        vm.startPrank(alice);
        usdc.approve(address(factory), INITIAL_BACKING);

        (address marketAddr, uint256 creatorPositionId) =
            factory.createMarket(params, INITIAL_MEAN, INITIAL_STD_DEV, INITIAL_K, INITIAL_BACKING);
        vm.stopPrank();

        Market market = Market(marketAddr);
        MarketPosition positionNFT = market.positionNFT();

        // Verify market state
        assertTrue(market.initialized());
        assertEq(market.question(), QUESTION);
        assertEq(market.currentMean(), INITIAL_MEAN);
        assertEq(market.totalBacking(), INITIAL_BACKING);

        // === 2. Bob Trades - Predicts Higher ===
        vm.startPrank(bob);
        usdc.approve(marketAddr, 1000e18);

        int256 bobMean = 3500e18; // $3,500
        (uint256 bobPositionId, uint256 bobCollateral) = market.trade(bobMean, INITIAL_STD_DEV, 1000e18, 1e18);
        vm.stopPrank();

        console2.log("Bob's collateral used:", bobCollateral);
        assertEq(market.currentMean(), bobMean);

        // === 3. Charlie Trades - Predicts Even Higher ===
        vm.startPrank(charlie);
        usdc.approve(marketAddr, 2000e18);

        int256 charlieMean = 4000e18; // $4,000
        (uint256 charliePositionId, uint256 charlieCollateral) = market.trade(charlieMean, INITIAL_STD_DEV, 2000e18, 1e18);
        vm.stopPrank();

        console2.log("Charlie's collateral used:", charlieCollateral);
        assertEq(market.currentMean(), charlieMean);

        // === 4. More Liquidity Added ===
        vm.startPrank(alice);
        usdc.approve(marketAddr, 5000e18);
        (uint256 lpPositionId, uint256 lpShares) = market.addLiquidity(5000e18);
        vm.stopPrank();

        console2.log("LP shares minted:", lpShares);
        assertTrue(market.totalBacking() > INITIAL_BACKING);

        // === 5. Time Passes, Market Resolves ===
        vm.warp(block.timestamp + RESOLUTION_TIME + 1);

        // Request resolution
        oracleContract.requestResolution(marketAddr);

        // Submit resolution - ETH ended at $3,800
        int256 finalValue = 3800e18;
        vm.prank(owner);
        oracleContract.submitResolution(marketAddr, finalValue);

        assertTrue(market.settled());
        assertEq(market.finalValue(), finalValue);

        // === 6. Settle Positions ===
        uint256 bobBalanceBefore = usdc.balanceOf(bob);
        vm.prank(bob);
        uint256 bobPayout = market.settlePosition(bobPositionId);
        console2.log("Bob's payout:", bobPayout);

        uint256 charlieBalanceBefore = usdc.balanceOf(charlie);
        vm.prank(charlie);
        uint256 charliePayout = market.settlePosition(charliePositionId);
        console2.log("Charlie's payout:", charliePayout);

        // Charlie predicted closer to final value, should do relatively well
        // But both may profit/lose depending on exact math

        // === 7. Settle LP Tokens ===
        uint256 aliceBalanceBefore = usdc.balanceOf(alice);
        vm.prank(alice);
        uint256 alicePayout = market.settleLpTokens();
        console2.log("Alice's LP payout:", alicePayout);

        // Verify all funds distributed (approximately)
        uint256 totalPayouts = bobPayout + charliePayout + alicePayout;
        console2.log("Total payouts:", totalPayouts);

        // Contract should be nearly empty (some dust may remain)
        uint256 remaining = usdc.balanceOf(marketAddr);
        console2.log("Remaining in contract:", remaining);
    }

    // ============ Multiple Markets Test ============

    function test_MultipleMarketsFromFactory() public {
        // Create first market
        IMarket.MarketParams memory params1 = IMarket.MarketParams({
            question: "ETH price end of Q1?",
            startTime: block.timestamp,
            resolutionTime: block.timestamp + 90 days,
            outcomeLowerBound: 0,
            outcomeUpperBound: 10000e18,
            collateralToken: address(usdc),
            oracle: address(oracleContract),
            tradingFeeBps: 30
        });

        vm.startPrank(alice);
        usdc.approve(address(factory), 20000e18);

        (address market1,) = factory.createMarket(params1, 3000e18, 500e18, 1e18, 10000e18);

        // Create second market
        IMarket.MarketParams memory params2 = IMarket.MarketParams({
            question: "BTC price end of Q1?",
            startTime: block.timestamp,
            resolutionTime: block.timestamp + 90 days,
            outcomeLowerBound: 0,
            outcomeUpperBound: 100000e18,
            collateralToken: address(usdc),
            oracle: address(oracleContract),
            tradingFeeBps: 30
        });

        (address market2,) = factory.createMarket(params2, 45000e18, 5000e18, 1e18, 10000e18);
        vm.stopPrank();

        // Verify both markets registered
        assertEq(factory.getMarketCount(), 2);

        address[] memory allMarkets = factory.getAllMarkets();
        assertEq(allMarkets[0], market1);
        assertEq(allMarkets[1], market2);

        address[] memory aliceMarkets = factory.getMarketsByCreator(alice);
        assertEq(aliceMarkets.length, 2);

        assertTrue(factory.isValidMarket(market1));
        assertTrue(factory.isValidMarket(market2));
    }

    // ============ Liquidity Provider Flow ============

    function test_LpAddRemoveLiquidity() public {
        // Create market
        IMarket.MarketParams memory params = IMarket.MarketParams({
            question: QUESTION,
            startTime: block.timestamp,
            resolutionTime: block.timestamp + RESOLUTION_TIME,
            outcomeLowerBound: LOWER_BOUND,
            outcomeUpperBound: UPPER_BOUND,
            collateralToken: address(usdc),
            oracle: address(oracleContract),
            tradingFeeBps: 30
        });

        vm.startPrank(alice);
        usdc.approve(address(factory), INITIAL_BACKING);
        (address marketAddr,) = factory.createMarket(params, INITIAL_MEAN, INITIAL_STD_DEV, INITIAL_K, INITIAL_BACKING);
        vm.stopPrank();

        Market market = Market(marketAddr);

        // Bob adds liquidity
        vm.startPrank(bob);
        usdc.approve(marketAddr, 5000e18);
        (uint256 bobLpPosition, uint256 bobShares) = market.addLiquidity(5000e18);
        vm.stopPrank();

        uint256 bobInitialShares = market.balanceOf(bob);
        assertEq(bobInitialShares, bobShares);

        // Trading happens
        vm.startPrank(charlie);
        usdc.approve(marketAddr, 1000e18);
        market.trade(INITIAL_MEAN + 100e18, INITIAL_STD_DEV, 1000e18, 1e18);
        vm.stopPrank();

        // Bob removes half his liquidity
        vm.prank(bob);
        uint256 returned = market.removeLiquidity(bobShares / 2);

        console2.log("Bob's returned amount:", returned);
        assertApproxEqRel(market.balanceOf(bob), bobShares / 2, 1e14);
    }

    // ============ Oracle Resolution Flow ============

    function test_OracleResolutionFlow() public {
        // Create market
        IMarket.MarketParams memory params = IMarket.MarketParams({
            question: QUESTION,
            startTime: block.timestamp,
            resolutionTime: block.timestamp + RESOLUTION_TIME,
            outcomeLowerBound: LOWER_BOUND,
            outcomeUpperBound: UPPER_BOUND,
            collateralToken: address(usdc),
            oracle: address(oracleContract),
            tradingFeeBps: 30
        });

        vm.startPrank(alice);
        usdc.approve(address(factory), INITIAL_BACKING);
        (address marketAddr,) = factory.createMarket(params, INITIAL_MEAN, INITIAL_STD_DEV, INITIAL_K, INITIAL_BACKING);
        vm.stopPrank();

        // Cannot resolve before time
        vm.expectRevert();
        oracleContract.requestResolution(marketAddr);

        // Fast forward
        vm.warp(block.timestamp + RESOLUTION_TIME + 1);

        // Request resolution
        bytes32 requestId = oracleContract.requestResolution(marketAddr);
        assertTrue(requestId != bytes32(0));

        // Non-resolver cannot submit
        vm.prank(alice);
        vm.expectRevert();
        oracleContract.submitResolution(marketAddr, 3500e18);

        // Add bob as resolver
        vm.prank(owner);
        oracleContract.addResolver(bob);

        // Bob submits resolution
        vm.prank(bob);
        oracleContract.submitResolution(marketAddr, 3500e18);

        // Verify market settled
        assertTrue(Market(marketAddr).settled());
        assertEq(Market(marketAddr).finalValue(), 3500e18);

        // Cannot submit again
        vm.prank(bob);
        vm.expectRevert();
        oracleContract.submitResolution(marketAddr, 3600e18);
    }

    // ============ Edge Case: No Trading Activity ============

    function test_MarketWithNoTrades() public {
        IMarket.MarketParams memory params = IMarket.MarketParams({
            question: QUESTION,
            startTime: block.timestamp,
            resolutionTime: block.timestamp + RESOLUTION_TIME,
            outcomeLowerBound: LOWER_BOUND,
            outcomeUpperBound: UPPER_BOUND,
            collateralToken: address(usdc),
            oracle: address(oracleContract),
            tradingFeeBps: 30
        });

        vm.startPrank(alice);
        usdc.approve(address(factory), INITIAL_BACKING);
        (address marketAddr, uint256 lpPositionId) =
            factory.createMarket(params, INITIAL_MEAN, INITIAL_STD_DEV, INITIAL_K, INITIAL_BACKING);
        vm.stopPrank();

        Market market = Market(marketAddr);

        // No trading, just settle
        vm.warp(block.timestamp + RESOLUTION_TIME + 1);
        oracleContract.requestResolution(marketAddr);
        vm.prank(owner);
        oracleContract.submitResolution(marketAddr, INITIAL_MEAN);

        // Alice settles LP position
        vm.prank(alice);
        uint256 payout = market.settlePosition(lpPositionId);

        // Should get back approximately initial backing
        assertTrue(payout > 0);

        // Also settle LP tokens
        vm.prank(alice);
        uint256 tokenPayout = market.settleLpTokens();
        assertTrue(tokenPayout > 0);
    }

    // ============ Edge Case: Extreme Outcome ============

    function test_ExtremeOutcome() public {
        IMarket.MarketParams memory params = IMarket.MarketParams({
            question: QUESTION,
            startTime: block.timestamp,
            resolutionTime: block.timestamp + RESOLUTION_TIME,
            outcomeLowerBound: LOWER_BOUND,
            outcomeUpperBound: UPPER_BOUND,
            collateralToken: address(usdc),
            oracle: address(oracleContract),
            tradingFeeBps: 30
        });

        vm.startPrank(alice);
        usdc.approve(address(factory), INITIAL_BACKING);
        (address marketAddr,) = factory.createMarket(params, INITIAL_MEAN, INITIAL_STD_DEV, INITIAL_K, INITIAL_BACKING);
        vm.stopPrank();

        Market market = Market(marketAddr);

        // Bob bets on extreme high
        vm.startPrank(bob);
        usdc.approve(marketAddr, 5000e18);
        (uint256 bobPosition,) = market.trade(8000e18, INITIAL_STD_DEV, 5000e18, 1e18);
        vm.stopPrank();

        // Resolve at extreme high (near upper bound)
        vm.warp(block.timestamp + RESOLUTION_TIME + 1);
        oracleContract.requestResolution(marketAddr);
        vm.prank(owner);
        oracleContract.submitResolution(marketAddr, 9000e18);

        // Bob should do very well
        vm.prank(bob);
        uint256 bobPayout = market.settlePosition(bobPosition);

        console2.log("Bob's payout on extreme outcome:", bobPayout);
        assertTrue(bobPayout > 0);
    }
}
