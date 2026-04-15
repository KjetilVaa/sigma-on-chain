// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {UD60x18, ud} from "@prb/math/UD60x18.sol";
import {SD59x18, sd} from "@prb/math/SD59x18.sol";

/// @title FixedPointConstants
/// @notice Mathematical constants for Gaussian distribution calculations
/// @dev All values are scaled to 18 decimal places (1e18 = 1.0)
library FixedPointConstants {
    // ============ Core Precision ============

    /// @notice Base precision for fixed-point calculations
    uint256 internal constant PRECISION = 1e18;

    /// @notice Epsilon for convergence checks (0.1% of precision)
    uint256 internal constant EPSILON = 1e15;

    /// @notice Tolerance for Newton-Raphson convergence
    uint256 internal constant TOLERANCE = 1e12;

    // ============ Mathematical Constants ============

    /// @notice Pi = 3.141592653589793238...
    uint256 internal constant PI = 3_141592653589793238;

    /// @notice sqrt(Pi) = 1.772453850905516027...
    uint256 internal constant SQRT_PI = 1_772453850905516027;

    /// @notice sqrt(2) = 1.414213562373095048...
    uint256 internal constant SQRT_2 = 1_414213562373095048;

    /// @notice sqrt(2 * Pi) = 2.506628274631000502...
    uint256 internal constant SQRT_2PI = 2_506628274631000502;

    /// @notice 1 / (2 * sqrt(Pi)) = 0.282094791773878140...
    uint256 internal constant INV_2_SQRT_PI = 282094791773878140;

    /// @notice 2 * sqrt(Pi) = 3.544907701811032054...
    uint256 internal constant TWO_SQRT_PI = 3_544907701811032054;

    // ============ Newton-Raphson Parameters ============

    /// @notice Maximum iterations for Newton-Raphson optimization
    uint256 internal constant MAX_ITERATIONS = 20;

    /// @notice Damping factor for Newton-Raphson (0.875)
    /// @dev Prevents overshooting in highly nonlinear regions
    uint256 internal constant DAMPING_FACTOR = 875000000000000000;

    // ============ Market Parameters ============

    /// @notice Default trading fee in basis points (0.3% = 30 bps)
    uint256 internal constant DEFAULT_TRADING_FEE_BPS = 30;

    /// @notice LP share of trading fees in basis points (80%)
    uint256 internal constant LP_FEE_SHARE_BPS = 8000;

    /// @notice Treasury share of trading fees in basis points (20%)
    uint256 internal constant TREASURY_FEE_SHARE_BPS = 2000;

    /// @notice Basis points denominator
    uint256 internal constant BPS_DENOMINATOR = 10000;

    // ============ Helper Functions ============

    /// @notice Get PRECISION as UD60x18
    function precision() internal pure returns (UD60x18) {
        return ud(PRECISION);
    }

    /// @notice Get SQRT_PI as UD60x18
    function sqrtPi() internal pure returns (UD60x18) {
        return ud(SQRT_PI);
    }

    /// @notice Get SQRT_2PI as UD60x18
    function sqrt2Pi() internal pure returns (UD60x18) {
        return ud(SQRT_2PI);
    }

    /// @notice Get SQRT_2 as UD60x18
    function sqrt2() internal pure returns (UD60x18) {
        return ud(SQRT_2);
    }

    /// @notice Get damping factor as UD60x18
    function dampingFactor() internal pure returns (UD60x18) {
        return ud(DAMPING_FACTOR);
    }

    /// @notice Get epsilon as UD60x18
    function epsilon() internal pure returns (UD60x18) {
        return ud(EPSILON);
    }

    /// @notice Get tolerance as UD60x18
    function tolerance() internal pure returns (UD60x18) {
        return ud(TOLERANCE);
    }
}
