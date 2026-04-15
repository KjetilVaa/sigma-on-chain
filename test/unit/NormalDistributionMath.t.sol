// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test, console2} from "forge-std/Test.sol";
import {NormalDistributionMath} from "../../src/libraries/NormalDistributionMath.sol";
import {UD60x18, ud, intoUint256} from "@prb/math/UD60x18.sol";
import {SD59x18, sd, intoInt256} from "@prb/math/SD59x18.sol";

/// @title NormalDistributionMathTest
/// @notice Unit tests for the NormalDistributionMath library
contract NormalDistributionMathTest is Test {
    using {intoUint256} for UD60x18;
    using {intoInt256} for SD59x18;

    uint256 constant PRECISION = 1e18;

    // ============ L2 Norm Tests ============

    function test_l2Norm_StandardNormal() public pure {
        // For σ = 1, ||p||₂ = √(1 / (2 × 1 × √π))
        UD60x18 sigma = ud(1e18);
        UD60x18 result = NormalDistributionMath.l2Norm(sigma);

        // Result should be positive and reasonable
        assertTrue(result.intoUint256() > 0.3e18);
        assertTrue(result.intoUint256() < 0.7e18);
    }

    function test_l2Norm_LargeSigma() public pure {
        // For σ = 10, ||p||₂ should be smaller (wider distribution)
        UD60x18 sigma = ud(10e18);
        UD60x18 result = NormalDistributionMath.l2Norm(sigma);

        // Larger sigma means smaller L2 norm
        assertTrue(result.intoUint256() < 0.3e18);
    }

    function test_l2Norm_SmallSigma() public pure {
        // For σ = 0.1, ||p||₂ should be larger (narrower distribution)
        UD60x18 sigma = ud(0.1e18);
        UD60x18 result = NormalDistributionMath.l2Norm(sigma);

        // Smaller sigma means larger L2 norm
        assertTrue(result.intoUint256() > 1e18);
    }

    // ============ Lambda Tests ============

    function test_lambda_StandardParams() public pure {
        // λ = k × √(2σ√π)
        UD60x18 k = ud(1e18);
        UD60x18 sigma = ud(1e18);

        UD60x18 result = NormalDistributionMath.lambda(k, sigma);

        // Result should be positive and in expected range (~1.8 to ~2.2)
        assertTrue(result.intoUint256() > 1.5e18);
        assertTrue(result.intoUint256() < 2.5e18);
    }

    function test_lambda_ScalesWithK() public pure {
        UD60x18 sigma = ud(1e18);

        UD60x18 lambda1 = NormalDistributionMath.lambda(ud(1e18), sigma);
        UD60x18 lambda2 = NormalDistributionMath.lambda(ud(2e18), sigma);

        // Lambda should scale linearly with k
        assertApproxEqRel(lambda2.intoUint256(), lambda1.intoUint256() * 2, 1e14);
    }

    // ============ Scaled PDF Tests ============

    function test_scaledPdf_AtMean() public pure {
        // PDF is maximum at x = μ
        SD59x18 mean = sd(0);
        UD60x18 sigma = ud(1e18);
        UD60x18 k = ud(1e18);

        UD60x18 atMean = NormalDistributionMath.scaledPdf(mean, mean, sigma, k);
        UD60x18 awayFromMean = NormalDistributionMath.scaledPdf(sd(1e18), mean, sigma, k);

        assertTrue(atMean.intoUint256() > awayFromMean.intoUint256());
    }

    function test_scaledPdf_Symmetric() public pure {
        // PDF is symmetric around mean
        SD59x18 mean = sd(5e18);
        UD60x18 sigma = ud(1e18);
        UD60x18 k = ud(1e18);

        UD60x18 left = NormalDistributionMath.scaledPdf(sd(4e18), mean, sigma, k);
        UD60x18 right = NormalDistributionMath.scaledPdf(sd(6e18), mean, sigma, k);

        assertApproxEqRel(left.intoUint256(), right.intoUint256(), 1e14);
    }

    // ============ Calculate F Tests ============

    function test_calculateF_AtMean() public pure {
        // f(μ) should be maximum
        int256 mean = 0;
        uint256 sigma = 1e18;
        uint256 k = 1e18;

        uint256 atMean = NormalDistributionMath.calculateF(mean, mean, sigma, k);
        uint256 awayFromMean = NormalDistributionMath.calculateF(2e18, mean, sigma, k);

        assertTrue(atMean > awayFromMean);
    }

    function test_calculateF_ApproachesZeroAtTails() public pure {
        // f(x) approaches 0 as x → ±∞
        int256 mean = 0;
        uint256 sigma = 1e18;
        uint256 k = 1e18;

        uint256 farAway = NormalDistributionMath.calculateF(100e18, mean, sigma, k);

        // Should be very small (close to zero)
        assertTrue(farAway < 0.001e18);
    }

    // ============ Minimum Sigma Tests ============

    function test_minimumSigma_CalculatesCorrectly() public pure {
        // σ_min = k² / (b² × √π)
        UD60x18 k = ud(1e18);
        UD60x18 backing = ud(10e18);

        UD60x18 minSigma = NormalDistributionMath.minimumSigma(k, backing);

        // For k=1, b=10: σ_min = 1 / (100 × √π) ≈ 0.00564
        assertApproxEqRel(minSigma.intoUint256(), 5641895835477560, 1e15);
    }

    function test_minimumSigma_DecreasesWithBacking() public pure {
        UD60x18 k = ud(1e18);

        UD60x18 minSigma1 = NormalDistributionMath.minimumSigma(k, ud(10e18));
        UD60x18 minSigma2 = NormalDistributionMath.minimumSigma(k, ud(20e18));

        // More backing means lower minimum sigma
        assertTrue(minSigma2.intoUint256() < minSigma1.intoUint256());
    }

    function test_minimumSigma_IncreasesWithK() public pure {
        UD60x18 backing = ud(10e18);

        UD60x18 minSigma1 = NormalDistributionMath.minimumSigma(ud(1e18), backing);
        UD60x18 minSigma2 = NormalDistributionMath.minimumSigma(ud(2e18), backing);

        // Higher k means higher minimum sigma
        assertTrue(minSigma2.intoUint256() > minSigma1.intoUint256());
    }

    // ============ Maximum K Tests ============

    function test_maximumK_CalculatesCorrectly() public pure {
        // k_max = b × σ × √(√π)
        UD60x18 backing = ud(10e18);
        UD60x18 sigma = ud(1e18);

        UD60x18 maxK = NormalDistributionMath.maximumK(sigma, backing);

        // For b=10, σ=1: k_max = 10 × 1 × √(√π) ≈ 13.31
        assertApproxEqRel(maxK.intoUint256(), 13313353638003900000, 1e15);
    }

    // ============ Scale K Tests ============

    function test_scaleK_ProportionalScaling() public pure {
        UD60x18 oldK = ud(1e18);
        UD60x18 oldBacking = ud(10e18);
        UD60x18 newBacking = ud(20e18);

        UD60x18 newK = NormalDistributionMath.scaleK(oldK, oldBacking, newBacking);

        // k should double when backing doubles
        assertApproxEqRel(newK.intoUint256(), 2e18, 1e14);
    }

    // ============ Required Collateral Tests ============

    function test_calculateRequiredCollateral_ZeroForSameDistribution() public pure {
        // No collateral needed if distributions are identical
        int256 mean = 0;
        uint256 sigma = 1e18;
        uint256 k = 1e18;

        uint256 collateral = NormalDistributionMath.calculateRequiredCollateral(mean, sigma, mean, sigma, k, mean);

        assertEq(collateral, 0);
    }

    function test_calculateRequiredCollateral_PositiveForDifferentDistributions() public pure {
        // Collateral needed when moving to different distribution
        int256 oldMean = 0;
        uint256 oldSigma = 1e18;
        int256 newMean = 1e18;
        uint256 newSigma = 1e18;
        uint256 k = 1e18;

        uint256 collateral =
            NormalDistributionMath.calculateRequiredCollateral(oldMean, oldSigma, newMean, newSigma, k, newMean);

        assertTrue(collateral > 0);
    }

    function test_calculateRequiredCollateral_HigherForLargerShifts() public pure {
        int256 oldMean = 0;
        uint256 sigma = 1e18;
        uint256 k = 1e18;

        uint256 smallShift = NormalDistributionMath.calculateRequiredCollateral(oldMean, sigma, 1e18, sigma, k, 1e18);
        uint256 largeShift = NormalDistributionMath.calculateRequiredCollateral(oldMean, sigma, 3e18, sigma, k, 3e18);

        assertTrue(largeShift > smallShift);
    }

    // ============ Trader Payout Tests ============

    function test_calculateTraderPayout_CorrectOutcome() public pure {
        // When trader is correct, they should profit
        int256 finalValue = 2e18;
        int256 traderMean = 2e18; // Trader predicted correctly
        uint256 traderSigma = 1e18;
        uint256 k = 1e18;
        int256 oldMean = 0; // Market was at 0
        uint256 oldSigma = 1e18;
        uint256 collateral = 0.5e18;

        uint256 payout = NormalDistributionMath.calculateTraderPayout(
            finalValue, traderMean, traderSigma, k, oldMean, oldSigma, collateral
        );

        // Should get more than collateral back
        assertTrue(payout > collateral);
    }

    function test_calculateTraderPayout_IncorrectOutcome() public pure {
        // When trader is wrong, they should lose
        int256 finalValue = 0; // Outcome at old mean
        int256 traderMean = 5e18; // Trader predicted far off
        uint256 traderSigma = 1e18;
        uint256 k = 1e18;
        int256 oldMean = 0;
        uint256 oldSigma = 1e18;
        uint256 collateral = 0.5e18;

        uint256 payout = NormalDistributionMath.calculateTraderPayout(
            finalValue, traderMean, traderSigma, k, oldMean, oldSigma, collateral
        );

        // Should get less than collateral back
        assertTrue(payout < collateral);
    }

    // ============ LP Payout Tests ============

    function test_calculateLpPayout_ReturnsValue() public pure {
        // LP gets f(finalValue) scaled by their k contribution
        int256 finalValue = 0;
        int256 mean = 0;
        uint256 sigma = 1e18;
        uint256 k = 1e18;

        uint256 payout = NormalDistributionMath.calculateLpPayout(finalValue, mean, sigma, k);

        // Should return positive value
        assertTrue(payout > 0);
    }

    // ============ Fuzz Tests ============

    function testFuzz_l2Norm_AlwaysPositive(uint256 sigma) public pure {
        sigma = bound(sigma, 0.001e18, 1000e18);

        UD60x18 result = NormalDistributionMath.l2Norm(ud(sigma));

        assertTrue(result.intoUint256() > 0);
    }

    function testFuzz_scaledPdf_MaxAtMean(uint256 meanRaw, uint256 sigma) public pure {
        // Bound to reasonable range (use uint256 to avoid overflow)
        int256 mean = int256(bound(meanRaw, 0, 100e18));
        sigma = bound(sigma, 0.1e18, 10e18);
        UD60x18 k = ud(1e18);

        UD60x18 atMean = NormalDistributionMath.scaledPdf(sd(mean), sd(mean), ud(sigma), k);
        UD60x18 offsetPositive = NormalDistributionMath.scaledPdf(sd(mean + 1e18), sd(mean), ud(sigma), k);

        // PDF is maximum at mean
        assertTrue(atMean.intoUint256() >= offsetPositive.intoUint256());
    }

    function testFuzz_minimumSigma_DecreasesWithBacking(uint256 k, uint256 backing1, uint256 backing2) public pure {
        k = bound(k, 0.1e18, 10e18);
        backing1 = bound(backing1, 1e18, 100e18);
        backing2 = bound(backing2, backing1, 200e18);

        UD60x18 minSigma1 = NormalDistributionMath.minimumSigma(ud(k), ud(backing1));
        UD60x18 minSigma2 = NormalDistributionMath.minimumSigma(ud(k), ud(backing2));

        assertTrue(minSigma2.intoUint256() <= minSigma1.intoUint256());
    }
}
