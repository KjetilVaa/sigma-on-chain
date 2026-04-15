// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test, console2} from "forge-std/Test.sol";
import {IERC20} from "@openzeppelin/token/ERC20/IERC20.sol";

import {Market} from "../../src/core/Market.sol";
import {MarketPosition} from "../../src/core/MarketPosition.sol";
import {IMarket} from "../../src/interfaces/IMarket.sol";
import {Errors} from "../../src/libraries/Errors.sol";
import {BaseTest, MockERC20} from "../BaseTest.sol";

/// @title MarketTest
/// @notice Unit tests for the Market contract
contract MarketTest is BaseTest {
    Market public market;
    MarketPosition public positionNFT;

    // Test parameters
    int256 constant INITIAL_MEAN = 100e18;
    uint256 constant INITIAL_STD_DEV = 10e18;
    uint256 constant INITIAL_K = 1e18;
    uint256 constant INITIAL_BACKING = 1000e18; // 1000 USDC (18 decimals)
    uint256 constant TRADING_FEE_BPS = 30; // 0.3%
    uint256 constant RESOLUTION_TIME = 1 days;

    function setUp() public override {
        super.setUp();

        // Deploy position NFT (this test contract acts as factory/owner)
        positionNFT = new MarketPosition(address(this));

        // Deploy market (this test contract is the factory)
        market = new Market(address(positionNFT), address(this));

        // Link position NFT to market
        positionNFT.setMarket(address(market));
    }

    // ============ Helper Functions ============

    function _createMarketParams() internal view returns (IMarket.MarketParams memory) {
        return IMarket.MarketParams({
            question: "What will BTC price be on Dec 31, 2024?",
            startTime: block.timestamp,
            resolutionTime: block.timestamp + RESOLUTION_TIME,
            outcomeLowerBound: 0,
            outcomeUpperBound: 200e18,
            collateralToken: address(usdc),
            oracle: oracle,
            tradingFeeBps: TRADING_FEE_BPS
        });
    }

    function _initializeMarket() internal returns (uint256 positionId) {
        IMarket.MarketParams memory params = _createMarketParams();

        // Approve and initialize as if from factory
        vm.startPrank(alice);
        usdc.approve(address(market), INITIAL_BACKING);

        // Temporarily make this contract the factory for initialization
        vm.stopPrank();

        // Mock factory call
        vm.prank(address(market.factory()));
        positionId = market.initialize(params, INITIAL_MEAN, INITIAL_STD_DEV, INITIAL_K, INITIAL_BACKING, alice);
    }

    function _initializeMarketFromFactory() internal returns (uint256 positionId) {
        IMarket.MarketParams memory params = _createMarketParams();

        // Transfer collateral to market (simulating what factory does)
        vm.prank(alice);
        usdc.transfer(address(market), INITIAL_BACKING);

        // Factory initializes (market.factory() returns deployer which is this test contract)
        positionId = market.initialize(params, INITIAL_MEAN, INITIAL_STD_DEV, INITIAL_K, INITIAL_BACKING, alice);
    }

    // ============ Initialization Tests ============

    function test_initialize_Success() public {
        uint256 positionId = _initializeMarketFromFactory();

        // Check market state
        assertTrue(market.initialized());
        assertFalse(market.settled());
        assertEq(market.currentMean(), INITIAL_MEAN);
        assertEq(market.currentStdDev(), INITIAL_STD_DEV);
        assertEq(market.currentK(), INITIAL_K);
        assertEq(market.totalBacking(), INITIAL_BACKING);

        // Check LP tokens minted
        assertEq(market.balanceOf(alice), INITIAL_BACKING);

        // Check position NFT
        assertEq(positionNFT.ownerOf(positionId), alice);

        // Check position data
        IMarket.Position memory pos = market.getPosition(positionId);
        assertEq(pos.owner, alice);
        assertEq(pos.mean, INITIAL_MEAN);
        assertEq(pos.stdDev, INITIAL_STD_DEV);
        assertEq(pos.collateral, INITIAL_BACKING);
        assertTrue(pos.isLp);
    }

    function test_initialize_RevertIfAlreadyInitialized() public {
        _initializeMarketFromFactory();

        IMarket.MarketParams memory params = _createMarketParams();

        vm.expectRevert(Errors.MarketAlreadyInitialized.selector);
        market.initialize(params, INITIAL_MEAN, INITIAL_STD_DEV, INITIAL_K, INITIAL_BACKING, alice);
    }

    function test_initialize_RevertIfZeroBacking() public {
        IMarket.MarketParams memory params = _createMarketParams();

        vm.expectRevert(Errors.ZeroAmount.selector);
        market.initialize(params, INITIAL_MEAN, INITIAL_STD_DEV, INITIAL_K, 0, alice);
    }

    function test_initialize_RevertIfZeroStdDev() public {
        IMarket.MarketParams memory params = _createMarketParams();

        vm.expectRevert(Errors.InvalidDistributionParameters.selector);
        market.initialize(params, INITIAL_MEAN, 0, INITIAL_K, INITIAL_BACKING, alice);
    }

    function test_initialize_RevertIfNotFactory() public {
        IMarket.MarketParams memory params = _createMarketParams();

        vm.prank(alice);
        usdc.approve(address(market), INITIAL_BACKING);

        vm.prank(alice);
        vm.expectRevert(Errors.OnlyFactory.selector);
        market.initialize(params, INITIAL_MEAN, INITIAL_STD_DEV, INITIAL_K, INITIAL_BACKING, alice);
    }

    // ============ Trading Tests ============

    function test_trade_Success() public {
        _initializeMarketFromFactory();

        // Bob wants to trade
        vm.startPrank(bob);
        usdc.approve(address(market), 100e18);

        // Shift mean slightly
        int256 newMean = INITIAL_MEAN + 5e18;
        uint256 newStdDev = INITIAL_STD_DEV;

        (uint256 positionId, uint256 collateralUsed) = market.trade(newMean, newStdDev, 10e18, 1e18);
        vm.stopPrank();

        // Check position was created
        assertTrue(positionId > 0);
        assertTrue(collateralUsed > 0);

        // Check market state updated
        assertEq(market.currentMean(), newMean);
        assertEq(market.currentStdDev(), newStdDev);

        // Check position NFT
        assertEq(positionNFT.ownerOf(positionId), bob);

        // Check position data
        IMarket.Position memory pos = market.getPosition(positionId);
        assertEq(pos.owner, bob);
        assertEq(pos.mean, newMean);
        assertEq(pos.oldMean, INITIAL_MEAN);
        assertFalse(pos.isLp);
    }

    function test_trade_RevertIfNotInitialized() public {
        vm.prank(bob);
        vm.expectRevert(Errors.MarketNotInitialized.selector);
        market.trade(100e18, 10e18, 10e18, 1e18);
    }

    function test_trade_RevertIfZeroCollateral() public {
        _initializeMarketFromFactory();

        vm.prank(bob);
        vm.expectRevert(Errors.ZeroAmount.selector);
        market.trade(100e18, 10e18, 0, 1e18);
    }

    function test_trade_RevertIfZeroStdDev() public {
        _initializeMarketFromFactory();

        vm.prank(bob);
        vm.expectRevert(Errors.InvalidDistributionParameters.selector);
        market.trade(100e18, 0, 10e18, 1e18);
    }

    function test_trade_RevertIfSlippageExceeded() public {
        _initializeMarketFromFactory();

        vm.startPrank(bob);
        usdc.approve(address(market), 0.001e18);

        // Even a small mean shift requires some collateral
        int256 newMean = INITIAL_MEAN + 5e18;

        vm.expectRevert(); // SlippageExceeded (required collateral > 0.001e18)
        market.trade(newMean, INITIAL_STD_DEV, 0.001e18, 1e18);
        vm.stopPrank();
    }

    function test_trade_RevertWhenSettled() public {
        _initializeMarketFromFactory();

        // Fast forward and settle
        vm.warp(block.timestamp + RESOLUTION_TIME + 1);
        vm.prank(oracle);
        market.settle(INITIAL_MEAN);

        // Try to trade
        vm.prank(bob);
        vm.expectRevert(Errors.MarketAlreadySettled.selector);
        market.trade(100e18, 10e18, 10e18, 1e18);
    }

    function test_trade_RevertIfSizeTooSmall() public {
        _initializeMarketFromFactory();

        vm.startPrank(bob);
        usdc.approve(address(market), 100e18);

        // Try to trade with size < 1e18
        vm.expectRevert(abi.encodeWithSelector(Errors.SizeTooSmall.selector, 5e17, 1e18));
        market.trade(INITIAL_MEAN + 5e18, INITIAL_STD_DEV, 10e18, 5e17);
        vm.stopPrank();
    }

    function test_trade_WithSize2x() public {
        _initializeMarketFromFactory();

        vm.startPrank(bob);
        usdc.approve(address(market), 100e18);

        int256 newMean = INITIAL_MEAN + 5e18;

        // Trade with 2x size
        (uint256 positionId, uint256 collateralUsed) = market.trade(newMean, INITIAL_STD_DEV, 50e18, 2e18);
        vm.stopPrank();

        // Check position has size stored
        IMarket.Position memory pos = market.getPosition(positionId);
        assertEq(pos.size, 2e18);

        // Collateral should be approximately 2x the base requirement
        // (We can't easily verify exact amount without knowing base, but we can verify it's stored)
        assertTrue(pos.collateral > 0);
    }

    // ============ Liquidity Tests ============

    function test_addLiquidity_Success() public {
        _initializeMarketFromFactory();

        uint256 addAmount = 50e18; // 50 USDC

        vm.startPrank(bob);
        usdc.approve(address(market), addAmount);

        uint256 initialSupply = market.totalSupply();
        uint256 initialBacking = market.totalBacking();
        uint256 initialK = market.currentK();

        (uint256 positionId, uint256 sharesMinted) = market.addLiquidity(addAmount);
        vm.stopPrank();

        // Check shares minted proportionally
        uint256 expectedShares = (initialSupply * addAmount) / initialBacking;
        assertEq(sharesMinted, expectedShares);
        assertEq(market.balanceOf(bob), sharesMinted);

        // Check backing increased
        assertEq(market.totalBacking(), initialBacking + addAmount);

        // Check k scaled up
        assertTrue(market.currentK() > initialK);

        // Check position NFT and data
        assertEq(positionNFT.ownerOf(positionId), bob);
        IMarket.Position memory pos = market.getPosition(positionId);
        assertTrue(pos.isLp);
    }

    function test_removeLiquidity_Success() public {
        _initializeMarketFromFactory();

        uint256 initialBacking = market.totalBacking();
        uint256 sharesToRemove = market.balanceOf(alice) / 2;

        vm.prank(alice);
        uint256 amountReturned = market.removeLiquidity(sharesToRemove);

        // Check proportional return
        assertApproxEqRel(amountReturned, initialBacking / 2, 1e14);

        // Check backing decreased
        assertApproxEqRel(market.totalBacking(), initialBacking / 2, 1e14);

        // Check shares burned
        assertEq(market.balanceOf(alice), initialBacking - sharesToRemove);
    }

    function test_removeLiquidity_RevertIfInsufficientShares() public {
        _initializeMarketFromFactory();

        vm.prank(bob); // Bob has no shares
        vm.expectRevert(Errors.InsufficientShares.selector);
        market.removeLiquidity(1);
    }

    function test_removeLiquidity_RevertIfTooMuch() public {
        _initializeMarketFromFactory();

        // Try to remove almost all liquidity
        uint256 tooMuch = market.totalBacking() - 1;

        vm.prank(alice);
        vm.expectRevert(Errors.InsufficientLiquidity.selector);
        market.removeLiquidity(tooMuch);
    }

    // ============ Settlement Tests ============

    function test_settle_Success() public {
        _initializeMarketFromFactory();

        // Fast forward past resolution time
        vm.warp(block.timestamp + RESOLUTION_TIME + 1);

        int256 finalValue = INITIAL_MEAN + 10e18;

        vm.prank(oracle);
        market.settle(finalValue);

        assertTrue(market.settled());
        assertEq(market.finalValue(), finalValue);
    }

    function test_settle_RevertIfNotOracle() public {
        _initializeMarketFromFactory();

        vm.warp(block.timestamp + RESOLUTION_TIME + 1);

        vm.prank(alice);
        vm.expectRevert(Errors.OnlyOracle.selector);
        market.settle(INITIAL_MEAN);
    }

    function test_settle_RevertIfTooEarly() public {
        _initializeMarketFromFactory();

        vm.prank(oracle);
        vm.expectRevert(Errors.ResolutionTimeNotReached.selector);
        market.settle(INITIAL_MEAN);
    }

    function test_settle_RevertIfOutOfBounds() public {
        _initializeMarketFromFactory();

        vm.warp(block.timestamp + RESOLUTION_TIME + 1);

        vm.prank(oracle);
        vm.expectRevert(); // OutcomeOutOfBounds
        market.settle(300e18); // Above upper bound
    }

    function test_settle_RevertIfAlreadySettled() public {
        _initializeMarketFromFactory();

        vm.warp(block.timestamp + RESOLUTION_TIME + 1);

        vm.prank(oracle);
        market.settle(INITIAL_MEAN);

        vm.prank(oracle);
        vm.expectRevert(Errors.MarketAlreadySettled.selector);
        market.settle(INITIAL_MEAN);
    }

    // ============ Position Settlement Tests ============

    function test_settlePosition_TraderWins() public {
        _initializeMarketFromFactory();

        // Bob trades - predicts higher
        vm.startPrank(bob);
        usdc.approve(address(market), 100e18);
        (uint256 positionId,) = market.trade(INITIAL_MEAN + 20e18, INITIAL_STD_DEV, 10e18, 1e18);
        vm.stopPrank();

        uint256 bobInitialBalance = usdc.balanceOf(bob);

        // Fast forward and settle at Bob's prediction
        vm.warp(block.timestamp + RESOLUTION_TIME + 1);
        vm.prank(oracle);
        market.settle(INITIAL_MEAN + 20e18);

        // Bob settles position
        vm.prank(bob);
        uint256 payout = market.settlePosition(positionId);

        // Bob should profit
        assertTrue(payout > 0);
        assertEq(usdc.balanceOf(bob), bobInitialBalance + payout);
    }

    function test_settlePosition_RevertIfNotOwner() public {
        _initializeMarketFromFactory();

        // Bob trades
        vm.startPrank(bob);
        usdc.approve(address(market), 100e18);
        (uint256 positionId,) = market.trade(INITIAL_MEAN + 5e18, INITIAL_STD_DEV, 10e18, 1e18);
        vm.stopPrank();

        vm.warp(block.timestamp + RESOLUTION_TIME + 1);
        vm.prank(oracle);
        market.settle(INITIAL_MEAN);

        // Alice tries to settle Bob's position
        vm.prank(alice);
        vm.expectRevert(Errors.NotPositionOwner.selector);
        market.settlePosition(positionId);
    }

    function test_settlePosition_RevertIfAlreadySettled() public {
        _initializeMarketFromFactory();

        vm.startPrank(bob);
        usdc.approve(address(market), 100e18);
        (uint256 positionId,) = market.trade(INITIAL_MEAN + 5e18, INITIAL_STD_DEV, 10e18, 1e18);
        vm.stopPrank();

        vm.warp(block.timestamp + RESOLUTION_TIME + 1);
        vm.prank(oracle);
        market.settle(INITIAL_MEAN);

        vm.startPrank(bob);
        market.settlePosition(positionId);

        vm.expectRevert(Errors.PositionAlreadySettled.selector);
        market.settlePosition(positionId);
        vm.stopPrank();
    }

    // ============ LP Token Settlement Tests ============

    function test_settleLpTokens_Success() public {
        _initializeMarketFromFactory();

        uint256 aliceShares = market.balanceOf(alice);

        vm.warp(block.timestamp + RESOLUTION_TIME + 1);
        vm.prank(oracle);
        market.settle(INITIAL_MEAN);

        vm.prank(alice);
        uint256 payout = market.settleLpTokens();

        // Alice should get remaining funds
        assertTrue(payout > 0);
        assertEq(market.balanceOf(alice), 0);
    }

    function test_settleLpTokens_RevertIfNoShares() public {
        _initializeMarketFromFactory();

        vm.warp(block.timestamp + RESOLUTION_TIME + 1);
        vm.prank(oracle);
        market.settle(INITIAL_MEAN);

        vm.prank(bob); // Bob has no LP tokens
        vm.expectRevert(Errors.InsufficientShares.selector);
        market.settleLpTokens();
    }

    // ============ View Function Tests ============

    function test_getCurrentDistribution() public {
        _initializeMarketFromFactory();

        (int256 mean, uint256 stdDev, uint256 k) = market.getCurrentDistribution();

        assertEq(mean, INITIAL_MEAN);
        assertEq(stdDev, INITIAL_STD_DEV);
        assertEq(k, INITIAL_K);
    }

    function test_calculateCollateralRequired() public {
        _initializeMarketFromFactory();

        uint256 collateral = market.calculateCollateralRequired(INITIAL_MEAN + 10e18, INITIAL_STD_DEV);

        assertTrue(collateral > 0);
    }

    function test_calculateMinimumSigma() public {
        _initializeMarketFromFactory();

        uint256 minSigma = market.calculateMinimumSigma();

        assertTrue(minSigma > 0);
        assertTrue(minSigma < INITIAL_STD_DEV);
    }

    // ============ Admin Function Tests ============

    function test_pause_Success() public {
        _initializeMarketFromFactory();

        // Factory (this contract) can pause
        market.pause();

        assertTrue(market.paused());
    }

    function test_pause_RevertIfNotFactory() public {
        _initializeMarketFromFactory();

        vm.prank(alice);
        vm.expectRevert(Errors.OnlyFactory.selector);
        market.pause();
    }

    function test_unpause_Success() public {
        _initializeMarketFromFactory();

        market.pause();
        market.unpause();

        assertFalse(market.paused());
    }

    function test_setOracle_Success() public {
        _initializeMarketFromFactory();

        address newOracle = makeAddr("newOracle");
        market.setOracle(newOracle);

        assertEq(market.oracle(), newOracle);
    }

    function test_tradingWhenPaused_Reverts() public {
        _initializeMarketFromFactory();

        market.pause();

        vm.startPrank(bob);
        usdc.approve(address(market), 100e18);

        vm.expectRevert(); // EnforcedPause
        market.trade(INITIAL_MEAN + 5e18, INITIAL_STD_DEV, 10e18, 1e18);
        vm.stopPrank();
    }
}
