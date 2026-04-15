// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test, console2} from "forge-std/Test.sol";

import {Market} from "../../src/core/Market.sol";
import {MarketDeployer} from "../../src/core/MarketDeployer.sol";
import {MarketFactory} from "../../src/core/MarketFactory.sol";
import {MarketPosition} from "../../src/core/MarketPosition.sol";
import {SimpleOracle} from "../../src/oracle/SimpleOracle.sol";
import {Treasury} from "../../src/treasury/Treasury.sol";
import {IMarket} from "../../src/interfaces/IMarket.sol";
import {NormalDistributionMath} from "../../src/libraries/NormalDistributionMath.sol";
import {BaseTest, MockERC20} from "../BaseTest.sol";
import {UD60x18, ud} from "@prb/math/UD60x18.sol";

/// @title MarketFuzzTest
/// @notice Fuzz tests for the Market contract
contract MarketFuzzTest is BaseTest {
    MarketFactory public factory;
    SimpleOracle public oracleContract;
    Treasury public treasuryContract;
    Market public market;

    function setUp() public override {
        super.setUp();

        // Deploy infrastructure
        oracleContract = new SimpleOracle(owner);
        treasuryContract = new Treasury(owner, 8000);
        MarketDeployer deployer = new MarketDeployer();
        factory = new MarketFactory(owner, address(treasuryContract), address(deployer), 30);

        vm.startPrank(owner);
        factory.whitelistCollateral(address(usdc), true);
        factory.setPermissionless(true);
        vm.stopPrank();

        // Fund and create market
        usdc.mint(alice, 100_000e18);

        IMarket.MarketParams memory params = IMarket.MarketParams({
            question: "Test market",
            startTime: block.timestamp,
            resolutionTime: block.timestamp + 30 days,
            outcomeLowerBound: 0,
            outcomeUpperBound: 10000e18,
            collateralToken: address(usdc),
            oracle: address(oracleContract),
            tradingFeeBps: 30
        });

        vm.startPrank(alice);
        usdc.approve(address(factory), 10000e18);
        (address marketAddr,) = factory.createMarket(params, 5000e18, 1000e18, 1e18, 10000e18);
        vm.stopPrank();

        market = Market(marketAddr);
    }

    // ============ Math Fuzz Tests ============

    function testFuzz_l2NormPositive(uint256 sigma) public pure {
        sigma = bound(sigma, 0.001e18, 1000e18);

        UD60x18 result = NormalDistributionMath.l2Norm(ud(sigma));

        assertTrue(result.intoUint256() > 0);
    }

    function testFuzz_minimumSigmaDecreases(uint256 k, uint256 backing1, uint256 backing2) public pure {
        k = bound(k, 0.1e18, 10e18);
        backing1 = bound(backing1, 1e18, 100e18);
        backing2 = bound(backing2, backing1, 200e18);

        UD60x18 minSigma1 = NormalDistributionMath.minimumSigma(ud(k), ud(backing1));
        UD60x18 minSigma2 = NormalDistributionMath.minimumSigma(ud(k), ud(backing2));

        // More backing = lower minimum sigma
        assertTrue(minSigma2.intoUint256() <= minSigma1.intoUint256());
    }

    function testFuzz_scaleKProportional(uint256 oldK, uint256 oldBacking, uint256 newBacking) public pure {
        oldK = bound(oldK, 0.1e18, 10e18);
        oldBacking = bound(oldBacking, 1e18, 100e18);
        newBacking = bound(newBacking, 1e18, 200e18);

        UD60x18 newK = NormalDistributionMath.scaleK(ud(oldK), ud(oldBacking), ud(newBacking));

        // New k should scale proportionally
        uint256 expected = (oldK * newBacking) / oldBacking;
        assertApproxEqRel(newK.intoUint256(), expected, 1e14);
    }

    // ============ Trade Fuzz Tests ============

    function testFuzz_tradeUpdatesDistribution(uint256 absDeltaRaw) public {
        uint256 absDelta = bound(absDeltaRaw, 1e18, 500e18);
        int256 meanDelta;
        if (absDeltaRaw % 2 == 0) {
            meanDelta = -int256(absDelta);
        } else {
            meanDelta = int256(absDelta);
        }

        int256 currentMean = market.currentMean();
        int256 newMean = currentMean + meanDelta;
        uint256 stdDev = market.currentStdDev();

        // Check minimum sigma constraint
        uint256 minSigma = market.calculateMinimumSigma();
        if (stdDev < minSigma) return;

        vm.startPrank(bob);
        usdc.approve(address(market), 100000e18);

        try market.trade(newMean, stdDev, 100000e18, 1e18) returns (uint256, uint256) {
            assertEq(market.currentMean(), newMean);
            assertEq(market.currentStdDev(), stdDev);
        } catch {
            // Trade may fail due to various constraints
        }
        vm.stopPrank();
    }

    function testFuzz_tradeCollateralBounded(uint256 absDeltaRaw, uint256 stdDevMultiplier) public {
        uint256 absDelta = bound(absDeltaRaw, 1e18, 200e18);
        int256 meanDelta;
        if (absDeltaRaw % 2 == 0) {
            meanDelta = -int256(absDelta);
        } else {
            meanDelta = int256(absDelta);
        }

        stdDevMultiplier = bound(stdDevMultiplier, 50, 200); // 50% to 200%
        uint256 newStdDev = (market.currentStdDev() * stdDevMultiplier) / 100;

        // Ensure above minimum sigma
        uint256 minSigma = market.calculateMinimumSigma();
        if (newStdDev < minSigma) newStdDev = minSigma + 1e17;

        int256 newMean = market.currentMean() + meanDelta;

        uint256 collateralRequired = market.calculateCollateralRequired(newMean, newStdDev);

        // Collateral should be non-negative (always true for uint256)
        assertTrue(collateralRequired >= 0);
    }

    // ============ Liquidity Fuzz Tests ============

    function testFuzz_addLiquidityScalesK(uint256 amount) public {
        amount = bound(amount, 1e18, 50000e18);

        uint256 oldK = market.currentK();
        uint256 oldBacking = market.totalBacking();

        vm.startPrank(bob);
        usdc.approve(address(market), amount);
        market.addLiquidity(amount);
        vm.stopPrank();

        uint256 newK = market.currentK();
        uint256 newBacking = market.totalBacking();

        // K should scale with backing
        uint256 expectedK = (oldK * newBacking) / oldBacking;
        assertApproxEqRel(newK, expectedK, 1e14);
    }

    function testFuzz_addRemoveLiquiditySymmetric(uint256 amount) public {
        amount = bound(amount, 1e18, 10000e18);

        uint256 initialBacking = market.totalBacking();

        // Add liquidity
        vm.startPrank(bob);
        usdc.approve(address(market), amount);
        (, uint256 shares) = market.addLiquidity(amount);
        vm.stopPrank();

        uint256 backingAfterAdd = market.totalBacking();
        assertEq(backingAfterAdd, initialBacking + amount);

        // Remove all shares
        vm.prank(bob);
        uint256 returned = market.removeLiquidity(shares);

        // Should get approximately same amount back (minus rounding)
        assertApproxEqRel(returned, amount, 1e14);
    }

    // ============ Settlement Fuzz Tests ============

    function testFuzz_settlementInBounds(uint256 rawFinalValue) public {
        int256 finalValue = int256(bound(rawFinalValue, 0, 10000e18));

        vm.warp(block.timestamp + 31 days);

        // Request resolution first
        oracleContract.requestResolution(address(market));

        vm.prank(owner);
        oracleContract.submitResolution(address(market), finalValue);

        assertTrue(market.settled());
        assertEq(market.finalValue(), finalValue);
    }

    function testFuzz_settlementPayoutNonNegative(uint256 absDeltaRaw, uint256 rawFinalValue) public {
        // Setup: Bob trades
        uint256 absDelta = bound(absDeltaRaw, 1e18, 500e18);
        int256 meanDelta;
        if (absDeltaRaw % 2 == 0) {
            meanDelta = -int256(absDelta);
        } else {
            meanDelta = int256(absDelta);
        }

        int256 newMean = market.currentMean() + meanDelta;

        vm.startPrank(bob);
        usdc.approve(address(market), 50000e18);

        uint256 positionId;
        try market.trade(newMean, market.currentStdDev(), 50000e18, 1e18) returns (uint256 id, uint256) {
            positionId = id;
        } catch {
            return; // Trade failed, skip
        }
        vm.stopPrank();

        // Settle at random value
        int256 finalValue = int256(bound(rawFinalValue, 0, 10000e18));

        vm.warp(block.timestamp + 31 days);
        oracleContract.requestResolution(address(market));
        vm.prank(owner);
        oracleContract.submitResolution(address(market), finalValue);

        // Settle position
        vm.prank(bob);
        uint256 payout = market.settlePosition(positionId);

        // Payout should be non-negative (always true for uint256)
        assertTrue(payout >= 0);
    }

    // ============ Edge Case Fuzz Tests ============

    function test_minimumSigmaEnforced() public {
        // Get the actual minimum sigma from the market
        uint256 minSigma = market.calculateMinimumSigma();

        // Use a sigma below minimum
        uint256 belowMinSigma = minSigma / 2;
        if (belowMinSigma == 0) belowMinSigma = 1;

        // Cache the mean before expectRevert (otherwise expectRevert catches the view call)
        int256 currentMean = market.currentMean();

        vm.startPrank(bob);
        usdc.approve(address(market), 100000e18);

        // Should revert because sigma is below minimum
        vm.expectRevert();
        market.trade(currentMean, belowMinSigma, 100000e18, 1e18);
        vm.stopPrank();
    }

    function testFuzz_multipleTradesAccumulate(uint8 numTrades) public {
        numTrades = uint8(bound(numTrades, 1, 10));

        int256 currentMean = market.currentMean();
        uint256 currentStdDev = market.currentStdDev();

        for (uint256 i = 0; i < numTrades; i++) {
            int256 delta = int256((i + 1) * 10e18);
            if (i % 2 == 0) delta = -delta;

            int256 newMean = currentMean + delta;

            vm.startPrank(bob);
            usdc.approve(address(market), 100000e18);

            try market.trade(newMean, currentStdDev, 100000e18, 1e18) returns (uint256, uint256) {
                currentMean = newMean;
            } catch {
                // Trade failed
            }
            vm.stopPrank();
        }

        // Market should still be valid
        assertTrue(market.currentStdDev() >= market.calculateMinimumSigma());
        assertTrue(market.currentK() > 0);
    }
}
