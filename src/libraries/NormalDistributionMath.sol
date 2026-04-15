// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {SD59x18, sd, abs as sdAbs} from "@prb/math/SD59x18.sol";
import {UD60x18, ud, exp, sqrt, UNIT} from "@prb/math/UD60x18.sol";
import {FixedPointConstants as C} from "./FixedPointConstants.sol";

/// @title NormalDistributionMath
/// @notice Fixed-point math library for Normal (Gaussian) distribution calculations
/// @dev Implements L2-norm AMM mechanics for distribution markets
/// @dev All values use 18 decimal precision (1e18 = 1.0)
library NormalDistributionMath {
    // ============ L2-Norm Functions ============

    /// @notice Calculate L2 norm for Normal distribution
    /// @dev ||p||₂ = sqrt(1 / (2σ√π))
    /// @param sigma Standard deviation (UD60x18, must be > 0)
    /// @return norm L2 norm value (UD60x18)
    function l2Norm(UD60x18 sigma) internal pure returns (UD60x18 norm) {
        // denominator = 2 * sigma * sqrt(pi)
        UD60x18 denominator = sigma.mul(ud(C.TWO_SQRT_PI));
        // norm = sqrt(1 / denominator)
        norm = sqrt(UNIT.div(denominator));
    }

    /// @notice Calculate lambda scaling factor
    /// @dev λ = k × sqrt(2σ√π)
    /// @param k The k constant (UD60x18)
    /// @param sigma Standard deviation (UD60x18)
    /// @return lam Lambda value (UD60x18)
    function lambda(UD60x18 k, UD60x18 sigma) internal pure returns (UD60x18 lam) {
        // inner = 2 * sigma * sqrt(pi)
        UD60x18 inner = sigma.mul(ud(C.TWO_SQRT_PI));
        lam = k.mul(sqrt(inner));
    }

    // ============ PDF Functions ============

    /// @notice Calculate scaled PDF value at point x
    /// @dev f(x) = λ × (1/(σ√2π)) × exp(-(x-μ)²/(2σ²))
    /// @param x The point to evaluate (SD59x18)
    /// @param mu Distribution mean (SD59x18)
    /// @param sigma Standard deviation (UD60x18)
    /// @param k The k constant (UD60x18)
    /// @return value Scaled PDF value (UD60x18)
    function scaledPdf(SD59x18 x, SD59x18 mu, UD60x18 sigma, UD60x18 k) internal pure returns (UD60x18 value) {
        // Calculate lambda
        UD60x18 lam = lambda(k, sigma);

        // Calculate (x - mu)
        SD59x18 diff = x.sub(mu);

        // Calculate (x - mu)² / precision for proper scaling
        UD60x18 diffSquared = ud(uint256(sdAbs(diff).intoInt256())).mul(ud(uint256(sdAbs(diff).intoInt256()))).div(
            ud(C.PRECISION)
        );

        // Calculate sigma²
        UD60x18 sigmaSquared = sigma.mul(sigma).div(ud(C.PRECISION));

        // Calculate exponent = (x-μ)² / (2σ²)
        UD60x18 exponent = diffSquared.div(ud(2e18).mul(sigmaSquared));

        // If exponent is too large, return 0 (probability is effectively zero)
        // exp(-133) ≈ 0 in fixed point
        if (exponent.gt(ud(133e18))) {
            return ud(0);
        }

        // Calculate e^(-exponent) using PRBMath
        // exp(0) / exp(exponent) = e^(-exponent)
        UD60x18 expTerm = exp(ud(0)).div(exp(exponent));

        // Calculate 1/(σ√2π)
        UD60x18 coefficient = ud(C.PRECISION).div(sigma.mul(ud(C.SQRT_2PI)));

        // PDF = coefficient × exp(-exponent)
        UD60x18 pdf = coefficient.mul(expTerm);

        // Scale by lambda
        value = lam.mul(pdf).div(ud(C.PRECISION));
    }

    /// @notice Calculate scaled PDF value (convenience overload)
    /// @param x The point to evaluate (int256)
    /// @param mu Distribution mean (int256)
    /// @param sigma Standard deviation (uint256)
    /// @param k The k constant (uint256)
    /// @return value Scaled PDF value (uint256)
    function calculateF(int256 x, int256 mu, uint256 sigma, uint256 k) internal pure returns (uint256 value) {
        return scaledPdf(sd(x), sd(mu), ud(sigma), ud(k)).intoUint256();
    }

    // ============ Constraint Functions ============

    /// @notice Calculate minimum sigma given k and backing
    /// @dev σ_min = k² / (b² × √π)
    /// @param k The k constant (UD60x18)
    /// @param backing Total backing amount (UD60x18)
    /// @return minSigma Minimum allowed sigma (UD60x18)
    function minimumSigma(UD60x18 k, UD60x18 backing) internal pure returns (UD60x18 minSigma) {
        UD60x18 kSquared = k.mul(k);
        UD60x18 bSquared = backing.mul(backing);
        // σ_min = k² × precision² / (b² × √π)
        minSigma = kSquared.mul(ud(C.PRECISION)).mul(ud(C.PRECISION)).div(bSquared.mul(ud(C.SQRT_PI)));
    }

    /// @notice Calculate maximum k given sigma and backing
    /// @dev k_max = b × sqrt(σ × √π)
    /// @param sigma Standard deviation (UD60x18)
    /// @param backing Total backing amount (UD60x18)
    /// @return maxK Maximum allowed k (UD60x18)
    function maximumK(UD60x18 sigma, UD60x18 backing) internal pure returns (UD60x18 maxK) {
        UD60x18 inner = sigma.mul(ud(C.SQRT_PI)).div(ud(C.PRECISION));
        maxK = backing.mul(sqrt(inner));
    }

    /// @notice Calculate new k after liquidity change
    /// @dev newK = oldK × totalBacking / oldBacking
    /// @param oldK Previous k value (UD60x18)
    /// @param oldBacking Previous backing amount (UD60x18)
    /// @param newBacking New total backing amount (UD60x18)
    /// @return newK Scaled k value (UD60x18)
    function scaleK(UD60x18 oldK, UD60x18 oldBacking, UD60x18 newBacking) internal pure returns (UD60x18 newK) {
        newK = oldK.mul(newBacking).div(oldBacking);
    }

    // ============ Derivative Functions ============

    /// @notice Calculate first derivative of scaled PDF
    /// @dev f'(x) = -(x-μ)/σ² × f(x)
    /// @param x The point to evaluate (SD59x18)
    /// @param mu Distribution mean (SD59x18)
    /// @param sigma Standard deviation (UD60x18)
    /// @param k The k constant (UD60x18)
    /// @return deriv First derivative (SD59x18)
    function firstDerivative(SD59x18 x, SD59x18 mu, UD60x18 sigma, UD60x18 k) internal pure returns (SD59x18 deriv) {
        uint256 fValue = scaledPdf(x, mu, sigma, k).intoUint256();
        if (fValue == 0) return sd(0);

        SD59x18 diff = x.sub(mu);
        UD60x18 sigmaSquared = sigma.mul(sigma).div(ud(C.PRECISION));

        // multiplier = -(x - mu) / sigma²
        SD59x18 multiplier = diff.div(sd(int256(sigmaSquared.intoUint256())));
        multiplier = multiplier.mul(sd(-1e18));

        deriv = multiplier.mul(sd(int256(fValue)));
    }

    /// @notice Calculate second derivative of scaled PDF
    /// @dev f''(x) = ((x-μ)²/σ⁴ - 1/σ²) × f(x)
    /// @param x The point to evaluate (SD59x18)
    /// @param mu Distribution mean (SD59x18)
    /// @param sigma Standard deviation (UD60x18)
    /// @param k The k constant (UD60x18)
    /// @return deriv Second derivative (SD59x18)
    function secondDerivative(SD59x18 x, SD59x18 mu, UD60x18 sigma, UD60x18 k) internal pure returns (SD59x18 deriv) {
        uint256 fValue = scaledPdf(x, mu, sigma, k).intoUint256();
        if (fValue == 0) return sd(0);

        SD59x18 diff = x.sub(mu);

        // Calculate sigma² and sigma⁴
        UD60x18 sigmaSquared = sigma.mul(sigma).div(ud(C.PRECISION));
        UD60x18 sigmaQuad = sigmaSquared.mul(sigmaSquared).div(ud(C.PRECISION));

        // Calculate (x-μ)²
        UD60x18 diffSquared =
            ud(uint256(sdAbs(diff).intoInt256())).mul(ud(uint256(sdAbs(diff).intoInt256()))).div(ud(C.PRECISION));

        // First term: (x-μ)²/σ⁴
        UD60x18 firstTerm = diffSquared.div(sigmaQuad);

        // Second term: 1/σ²
        UD60x18 secondTerm = ud(C.PRECISION).div(sigmaSquared);

        // Calculate ((x-μ)²/σ⁴ - 1/σ²)
        SD59x18 multiplier;
        if (firstTerm.gt(secondTerm)) {
            multiplier = sd(int256(firstTerm.sub(secondTerm).intoUint256()));
        } else {
            multiplier = sd(-int256(secondTerm.sub(firstTerm).intoUint256()));
        }

        deriv = multiplier.mul(sd(int256(fValue)));
    }

    // ============ Collateral Calculation ============

    /// @notice Calculate required collateral for a trade using Newton-Raphson
    /// @dev Finds min_x[g(x) - f(x)] where g is new distribution, f is old
    /// @param fromMu Previous mean (int256)
    /// @param fromSigma Previous stdDev (uint256)
    /// @param toMu New mean (int256)
    /// @param toSigma New stdDev (uint256)
    /// @param k The k constant (uint256)
    /// @param hint Starting point for optimization (int256)
    /// @return collateral Required collateral (uint256)
    function calculateRequiredCollateral(
        int256 fromMu,
        uint256 fromSigma,
        int256 toMu,
        uint256 toSigma,
        uint256 k,
        int256 hint
    ) internal pure returns (uint256 collateral) {
        // Generate smart hint if not provided
        if (hint == 0) {
            if (fromMu < toMu) {
                hint = toMu + int256(toSigma);
            } else {
                hint = toMu - int256(toSigma);
            }
        }

        (uint256 maxLoss,) = findMaximumLoss(fromMu, fromSigma, toMu, toSigma, k, hint);
        return maxLoss;
    }

    /// @notice Find maximum loss point using Newton-Raphson optimization
    /// @param fromMu Previous mean (int256)
    /// @param fromSigma Previous stdDev (uint256)
    /// @param toMu New mean (int256)
    /// @param toSigma New stdDev (uint256)
    /// @param k The k constant (uint256)
    /// @param hint Starting point (int256)
    /// @return maxLoss Maximum loss value (uint256)
    /// @return xAtMaxLoss Point where maximum loss occurs (int256)
    function findMaximumLoss(
        int256 fromMu,
        uint256 fromSigma,
        int256 toMu,
        uint256 toSigma,
        uint256 k,
        int256 hint
    ) internal pure returns (uint256 maxLoss, int256 xAtMaxLoss) {
        SD59x18 x = sd(hint);

        // Adjust hint based on direction of mean shift
        if (fromMu < toMu && hint <= toMu) {
            x = sd(toMu + int256(toSigma));
        } else if (fromMu > toMu && hint >= toMu) {
            x = sd(toMu - int256(toSigma));
        }

        SD59x18 prevX = x;
        UD60x18 damping = ud(C.DAMPING_FACTOR);

        for (uint256 i = 0; i < C.MAX_ITERATIONS; i++) {
            // Calculate combined first derivatives
            SD59x18 f1Deriv = firstDerivative(x, sd(fromMu), ud(fromSigma), ud(k));
            SD59x18 g1Deriv = firstDerivative(x, sd(toMu), ud(toSigma), ud(k));

            // Calculate combined second derivatives
            SD59x18 f2Deriv = secondDerivative(x, sd(fromMu), ud(fromSigma), ud(k));
            SD59x18 g2Deriv = secondDerivative(x, sd(toMu), ud(toSigma), ud(k));

            // Net derivatives
            SD59x18 derivative = g1Deriv.sub(f1Deriv);
            SD59x18 secondDeriv = g2Deriv.sub(f2Deriv);

            // Check convergence
            if (sdAbs(derivative).intoUint256() < C.TOLERANCE) {
                break;
            }

            // Prevent division by very small numbers
            if (sdAbs(secondDeriv).intoUint256() < 1e8) {
                break;
            }

            // Newton step with damping
            SD59x18 step = derivative.div(secondDeriv);
            step = step.mul(sd(int256(damping.intoUint256())));

            x = x.sub(step);

            // Enforce bounds based on direction
            if (fromMu < toMu) {
                if (x.lt(sd(toMu))) x = sd(toMu);
            } else {
                if (x.gt(sd(toMu))) x = sd(toMu);
            }

            // Check if x has converged
            SD59x18 delta = sdAbs(x.sub(prevX));
            if (delta.intoUint256() < C.TOLERANCE) {
                break;
            }
            prevX = x;
        }

        xAtMaxLoss = x.intoInt256();

        // Calculate position delta at the found minimum point
        uint256 f1 = calculateF(xAtMaxLoss, fromMu, fromSigma, k);
        uint256 f2 = calculateF(xAtMaxLoss, toMu, toSigma, k);

        // Return absolute difference
        maxLoss = f2 >= f1 ? f2 - f1 : f1 - f2;
    }

    // ============ Settlement Functions ============

    /// @notice Calculate settlement payout for a trader position
    /// @param finalValue The resolved outcome value (int256)
    /// @param positionMu Position's mean (int256)
    /// @param positionSigma Position's stdDev (uint256)
    /// @param positionK Position's k value (uint256)
    /// @param oldMu Market mean when position was opened (int256)
    /// @param oldSigma Market stdDev when position was opened (uint256)
    /// @param collateral Collateral deposited (uint256)
    /// @return payout Total payout amount (uint256)
    function calculateTraderPayout(
        int256 finalValue,
        int256 positionMu,
        uint256 positionSigma,
        uint256 positionK,
        int256 oldMu,
        uint256 oldSigma,
        uint256 collateral
    ) internal pure returns (uint256 payout) {
        // Calculate f(finalValue) for new position
        uint256 newPositionValue = calculateF(finalValue, positionMu, positionSigma, positionK);

        // Calculate f(finalValue) for old position
        uint256 oldPositionValue = calculateF(finalValue, oldMu, oldSigma, positionK);

        // Payout = collateral + (newPositionValue - oldPositionValue)
        // If new position value is higher, trader profits
        // If lower, trader loses from collateral
        if (newPositionValue >= oldPositionValue) {
            payout = collateral + (newPositionValue - oldPositionValue);
        } else {
            uint256 loss = oldPositionValue - newPositionValue;
            payout = collateral > loss ? collateral - loss : 0;
        }
    }

    /// @notice Calculate settlement payout for an LP position
    /// @param finalValue The resolved outcome value (int256)
    /// @param positionMu Position's mean (int256)
    /// @param positionSigma Position's stdDev (uint256)
    /// @param positionK Position's k value (uint256)
    /// @return payout LP payout amount (uint256)
    function calculateLpPayout(int256 finalValue, int256 positionMu, uint256 positionSigma, uint256 positionK)
        internal
        pure
        returns (uint256 payout)
    {
        payout = calculateF(finalValue, positionMu, positionSigma, positionK);
    }
}
