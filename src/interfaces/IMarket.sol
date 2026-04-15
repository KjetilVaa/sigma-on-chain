// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// @title IMarket
/// @notice Interface for Sigma Protocol distribution markets
/// @dev Implements L2-norm AMM for continuous probability distributions
interface IMarket {
    // ============ Structs ============

    /// @notice Position data for traders and LPs
    struct Position {
        address owner;
        int256 mean; // Position's distribution mean
        uint256 stdDev; // Position's distribution stdDev
        uint256 k; // K constant at time of position
        uint256 collateral; // Collateral deposited (scaled by size)
        bool isLp; // True if LP position, false if trader
        int256 oldMean; // Market mean when position opened (traders only)
        uint256 oldStdDev; // Market stdDev when position opened (traders only)
        bool settled; // True if position has been settled
        uint256 size; // Position size multiplier (1e18 = 1x, 2e18 = 2x)
    }

    /// @notice Market initialization parameters
    struct MarketParams {
        string question; // Prediction question
        uint256 startTime; // Unix timestamp when trading opens
        uint256 resolutionTime; // Unix timestamp for resolution
        int256 outcomeLowerBound; // Minimum allowed outcome
        int256 outcomeUpperBound; // Maximum allowed outcome
        address collateralToken; // ERC20 token for collateral
        address oracle; // Oracle address for resolution
        uint256 tradingFeeBps; // Trading fee in basis points
    }

    // ============ Events ============

    /// @notice Emitted when market is initialized
    event MarketInitialized(
        uint256 indexed positionId, int256 initialMean, uint256 initialStdDev, uint256 initialK, uint256 initialBacking
    );

    /// @notice Emitted when a trade is executed
    event Trade(
        uint256 indexed positionId,
        address indexed trader,
        int256 newMean,
        uint256 newStdDev,
        uint256 collateralRequired,
        uint256 feePaid
    );

    /// @notice Emitted when liquidity is added
    event LiquidityAdded(
        uint256 indexed positionId, address indexed provider, uint256 amount, uint256 sharesMinted, uint256 newK
    );

    /// @notice Emitted when liquidity is removed
    event LiquidityRemoved(address indexed provider, uint256 sharesRedeemed, uint256 amountReturned);

    /// @notice Emitted when market is settled
    event MarketSettled(int256 finalValue, uint256 timestamp);

    /// @notice Emitted when a position is settled
    event PositionSettled(uint256 indexed positionId, address indexed owner, uint256 payout);

    /// @notice Emitted when LP tokens are settled
    event LpTokensSettled(address indexed holder, uint256 sharesRedeemed, uint256 payout);

    // ============ View Functions ============

    /// @notice Get the current market distribution parameters
    /// @return mean Current distribution mean
    /// @return stdDev Current distribution standard deviation
    /// @return k Current k constant
    function getCurrentDistribution() external view returns (int256 mean, uint256 stdDev, uint256 k);

    /// @notice Get total backing amount
    /// @return Total collateral backing the market
    function totalBacking() external view returns (uint256);

    /// @notice Get total trader collateral deposited
    /// @return Total collateral from trader positions
    function totalCollateral() external view returns (uint256);

    /// @notice Get position data by ID
    /// @param positionId The position NFT ID
    /// @return position The position data
    function getPosition(uint256 positionId) external view returns (Position memory position);

    /// @notice Calculate required collateral for a trade
    /// @param newMean Proposed new mean
    /// @param newStdDev Proposed new stdDev
    /// @return collateral Required collateral amount
    function calculateCollateralRequired(int256 newMean, uint256 newStdDev) external view returns (uint256 collateral);

    /// @notice Calculate minimum allowed sigma
    /// @return minSigma Minimum standard deviation
    function calculateMinimumSigma() external view returns (uint256 minSigma);

    /// @notice Check if market is settled
    /// @return True if market has been settled
    function isSettled() external view returns (bool);

    /// @notice Get final settlement value
    /// @return Final resolved outcome value
    function getFinalValue() external view returns (int256);

    /// @notice Get trading start time
    /// @return Unix timestamp when trading opens
    function startTime() external view returns (uint256);

    /// @notice Get resolution time
    /// @return Unix timestamp for resolution
    function resolutionTime() external view returns (uint256);

    /// @notice Get outcome lower bound
    /// @return Minimum allowed outcome value
    function outcomeLowerBound() external view returns (int256);

    /// @notice Get outcome upper bound
    /// @return Maximum allowed outcome value
    function outcomeUpperBound() external view returns (int256);

    // ============ State-Changing Functions ============

    /// @notice Initialize the market with initial distribution
    /// @param params Market parameters
    /// @param initialMean Initial distribution mean
    /// @param initialStdDev Initial distribution stdDev
    /// @param initialK Initial k constant
    /// @param initialBacking Initial liquidity backing
    /// @param creator Address to receive initial LP position
    /// @return positionId The initial LP position ID
    function initialize(
        MarketParams calldata params,
        int256 initialMean,
        uint256 initialStdDev,
        uint256 initialK,
        uint256 initialBacking,
        address creator
    ) external returns (uint256 positionId);

    /// @notice Execute a trade to move market distribution
    /// @param newMean New distribution mean
    /// @param newStdDev New distribution stdDev
    /// @param maxCollateral Maximum collateral willing to pay
    /// @param size Position size multiplier (1e18 = 1x minimum, 2e18 = 2x, etc.)
    /// @return positionId New position NFT ID
    /// @return collateralUsed Actual collateral used
    function trade(int256 newMean, uint256 newStdDev, uint256 maxCollateral, uint256 size)
        external
        returns (uint256 positionId, uint256 collateralUsed);

    /// @notice Add liquidity to the market
    /// @param amount Amount of collateral to add
    /// @return positionId LP position NFT ID
    /// @return sharesMinted Number of LP tokens minted
    function addLiquidity(uint256 amount) external returns (uint256 positionId, uint256 sharesMinted);

    /// @notice Remove liquidity from the market
    /// @param shares Number of LP tokens to redeem
    /// @return amountReturned Collateral returned
    function removeLiquidity(uint256 shares) external returns (uint256 amountReturned);

    /// @notice Settle the market with final value
    /// @param finalValue The resolved outcome value
    /// @dev Can only be called by oracle after resolution time
    function settle(int256 finalValue) external;

    /// @notice Settle a position and claim payout
    /// @param positionId The position NFT ID to settle
    /// @return payout Amount paid out
    function settlePosition(uint256 positionId) external returns (uint256 payout);

    /// @notice Settle LP tokens and claim payout
    /// @return payout Amount paid out
    function settleLpTokens() external returns (uint256 payout);
}
