// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {ERC20} from "@openzeppelin/token/ERC20/ERC20.sol";
import {IERC20} from "@openzeppelin/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/token/ERC20/utils/SafeERC20.sol";
import {ReentrancyGuard} from "@openzeppelin/utils/ReentrancyGuard.sol";
import {Pausable} from "@openzeppelin/utils/Pausable.sol";

import {IMarket} from "../interfaces/IMarket.sol";
import {NormalDistributionMath} from "../libraries/NormalDistributionMath.sol";
import {FixedPointConstants as C} from "../libraries/FixedPointConstants.sol";
import {Errors} from "../libraries/Errors.sol";
import {MarketPosition} from "./MarketPosition.sol";
import {ud} from "@prb/math/UD60x18.sol";

/// @title Market
/// @notice Distribution market implementing L2-norm AMM for Normal distributions
/// @dev LP shares are represented as ERC20 tokens, positions as ERC721 NFTs
contract Market is ERC20, ReentrancyGuard, Pausable, IMarket {
    using SafeERC20 for IERC20;

    // ============ Immutables ============

    /// @notice Factory that deployed this market
    address public immutable factory;

    /// @notice Position NFT contract
    MarketPosition public immutable positionNFT;

    // ============ Market Parameters ============

    /// @notice Prediction question
    string public question;

    /// @notice Unix timestamp when trading opens
    uint256 public startTime;

    /// @notice Unix timestamp for resolution
    uint256 public resolutionTime;

    /// @notice Minimum allowed outcome
    int256 public outcomeLowerBound;

    /// @notice Maximum allowed outcome
    int256 public outcomeUpperBound;

    /// @notice Collateral token (ERC20)
    IERC20 public collateralToken;

    /// @notice Oracle for resolution
    address public oracle;

    /// @notice Trading fee in basis points
    uint256 public tradingFeeBps;

    /// @notice Treasury for fee collection
    address public treasury;

    // ============ Market State ============

    /// @notice Whether market is initialized
    bool public initialized;

    /// @notice Whether market is settled
    bool public settled;

    /// @notice Final resolved value
    int256 public finalValue;

    /// @notice Current distribution mean (scaled by 1e18)
    int256 public currentMean;

    /// @notice Current distribution stdDev (scaled by 1e18)
    uint256 public currentStdDev;

    /// @notice Current k constant (scaled by 1e18)
    uint256 public currentK;

    /// @notice Total LP backing
    uint256 public totalBacking;

    /// @notice Total trader collateral
    uint256 public totalCollateral;

    /// @notice Accumulated treasury fees
    uint256 public accumulatedFees;

    // ============ Position Storage ============

    /// @notice Position data by ID
    mapping(uint256 => Position) private _positions;

    // ============ Modifiers ============

    /// @notice Restricts to oracle
    modifier onlyOracle() {
        if (msg.sender != oracle) revert Errors.OnlyOracle();
        _;
    }

    /// @notice Restricts to factory
    modifier onlyFactory() {
        if (msg.sender != factory) revert Errors.OnlyFactory();
        _;
    }

    /// @notice Requires market to be initialized
    modifier whenInitialized() {
        if (!initialized) revert Errors.MarketNotInitialized();
        _;
    }

    /// @notice Requires market to not be settled
    modifier whenNotSettled() {
        if (settled) revert Errors.MarketAlreadySettled();
        _;
    }

    /// @notice Requires market to be settled
    modifier whenSettled() {
        if (!settled) revert Errors.MarketNotSettled();
        _;
    }

    /// @notice Requires trading to be open
    modifier whenTradingOpen() {
        if (block.timestamp < startTime) revert Errors.TradingNotStarted();
        _;
    }

    // ============ Constructor ============

    /// @notice Deploy a new market
    /// @param _positionNFT Position NFT contract address
    /// @param _factory Factory contract address
    constructor(address _positionNFT, address _factory) ERC20("Sigma Market LP", "SMLP") {
        factory = _factory;
        positionNFT = MarketPosition(_positionNFT);
    }

    // ============ Initialization ============

    /// @inheritdoc IMarket
    function initialize(
        MarketParams calldata params,
        int256 initialMean,
        uint256 initialStdDev,
        uint256 initialK,
        uint256 initialBacking,
        address creator
    ) external onlyFactory returns (uint256 positionId) {
        if (initialized) revert Errors.MarketAlreadyInitialized();
        if (initialBacking == 0) revert Errors.ZeroAmount();
        if (initialStdDev == 0) revert Errors.InvalidDistributionParameters();
        if (params.startTime >= params.resolutionTime) revert Errors.InvalidStartTime();
        if (params.resolutionTime <= block.timestamp) revert Errors.InvalidResolutionTime();

        // Set parameters
        question = params.question;
        startTime = params.startTime;
        resolutionTime = params.resolutionTime;
        outcomeLowerBound = params.outcomeLowerBound;
        outcomeUpperBound = params.outcomeUpperBound;
        collateralToken = IERC20(params.collateralToken);
        oracle = params.oracle;
        tradingFeeBps = params.tradingFeeBps;
        treasury = msg.sender; // Factory acts as treasury initially

        // Set initial distribution state
        currentMean = initialMean;
        currentStdDev = initialStdDev;
        currentK = initialK;
        totalBacking = initialBacking;

        // Note: collateral is already transferred by the factory before calling initialize

        // Mint LP tokens (1:1 with backing)
        _mint(creator, initialBacking);

        // Create initial LP position
        positionId = positionNFT.mint(creator);
        _positions[positionId] = Position({
            owner: creator,
            mean: initialMean,
            stdDev: initialStdDev,
            k: initialK,
            collateral: initialBacking,
            isLp: true,
            oldMean: 0,
            oldStdDev: 0,
            settled: false,
            size: 1e18
        });

        initialized = true;

        emit MarketInitialized(positionId, initialMean, initialStdDev, initialK, initialBacking);
    }

    // ============ Trading ============

    /// @inheritdoc IMarket
    function trade(int256 newMean, uint256 newStdDev, uint256 maxCollateral, uint256 size)
        external
        nonReentrant
        whenNotPaused
        whenInitialized
        whenNotSettled
        whenTradingOpen
        returns (uint256 positionId, uint256 collateralUsed)
    {
        if (maxCollateral == 0) revert Errors.ZeroAmount();
        if (newStdDev == 0) revert Errors.InvalidDistributionParameters();
        if (size < 1e18) revert Errors.SizeTooSmall(size, 1e18);

        // Check mean is within outcome bounds
        if (newMean < outcomeLowerBound || newMean > outcomeUpperBound) {
            revert Errors.OutcomeOutOfBounds(newMean, outcomeLowerBound, outcomeUpperBound);
        }

        // Check minimum sigma constraint
        uint256 minSigma = calculateMinimumSigma();
        if (newStdDev < minSigma) revert Errors.SigmaBelowMinimum(newStdDev, minSigma);

        // Calculate base required collateral (for 1x position)
        uint256 baseRequired = NormalDistributionMath.calculateRequiredCollateral(
            currentMean, currentStdDev, newMean, newStdDev, currentK, newMean
        );

        // Scale by size (1e18 = 1x, 2e18 = 2x, etc.)
        uint256 requiredCollateral = (baseRequired * size) / 1e18;

        // Calculate fee on scaled collateral
        uint256 fee = (requiredCollateral * tradingFeeBps) / C.BPS_DENOMINATOR;
        collateralUsed = requiredCollateral + fee;

        // Check slippage
        if (collateralUsed > maxCollateral) {
            revert Errors.SlippageExceeded(collateralUsed, maxCollateral);
        }

        // Transfer collateral from trader
        collateralToken.safeTransferFrom(msg.sender, address(this), collateralUsed);

        // Track fee
        accumulatedFees += fee;

        // Create position NFT
        positionId = positionNFT.mint(msg.sender);

        // Store position with size (k is scaled so payout math works automatically)
        _positions[positionId] = Position({
            owner: msg.sender,
            mean: newMean,
            stdDev: newStdDev,
            k: (currentK * size) / 1e18,
            collateral: requiredCollateral,
            isLp: false,
            oldMean: currentMean,
            oldStdDev: currentStdDev,
            settled: false,
            size: size
        });

        // Update total collateral
        totalCollateral += requiredCollateral;

        // Update market state
        currentMean = newMean;
        currentStdDev = newStdDev;

        emit Trade(positionId, msg.sender, newMean, newStdDev, requiredCollateral, fee);
    }

    // ============ Liquidity ============

    /// @inheritdoc IMarket
    function addLiquidity(uint256 amount)
        external
        nonReentrant
        whenNotPaused
        whenInitialized
        whenNotSettled
        returns (uint256 positionId, uint256 sharesMinted)
    {
        if (amount == 0) revert Errors.ZeroAmount();

        // Transfer backing from LP
        collateralToken.safeTransferFrom(msg.sender, address(this), amount);

        // Calculate k scaling
        uint256 oldBacking = totalBacking;
        uint256 newBacking = oldBacking + amount;
        uint256 oldK = currentK;
        uint256 newK = (oldK * newBacking) / oldBacking;

        // Calculate LP tokens to mint
        sharesMinted = (totalSupply() * amount) / oldBacking;
        _mint(msg.sender, sharesMinted);

        // Update state
        totalBacking = newBacking;
        uint256 deltaK = newK - oldK;
        currentK = newK;

        // Create LP position NFT
        positionId = positionNFT.mint(msg.sender);
        _positions[positionId] = Position({
            owner: msg.sender,
            mean: currentMean,
            stdDev: currentStdDev,
            k: deltaK,
            collateral: amount,
            isLp: true,
            oldMean: 0,
            oldStdDev: 0,
            settled: false,
            size: 1e18
        });

        emit LiquidityAdded(positionId, msg.sender, amount, sharesMinted, newK);
    }

    /// @inheritdoc IMarket
    function removeLiquidity(uint256 shares)
        external
        nonReentrant
        whenNotPaused
        whenInitialized
        whenNotSettled
        returns (uint256 amountReturned)
    {
        if (shares == 0) revert Errors.ZeroAmount();
        if (balanceOf(msg.sender) < shares) revert Errors.InsufficientShares();

        // Calculate proportional backing to return
        amountReturned = (shares * totalBacking) / totalSupply();

        // Ensure minimum liquidity remains
        if (totalBacking - amountReturned < 1e18) revert Errors.InsufficientLiquidity();

        // Scale k down
        uint256 oldBacking = totalBacking;
        uint256 newBacking = oldBacking - amountReturned;
        currentK = (currentK * newBacking) / oldBacking;
        totalBacking = newBacking;

        // Burn LP tokens
        _burn(msg.sender, shares);

        // Transfer backing to LP
        collateralToken.safeTransfer(msg.sender, amountReturned);

        emit LiquidityRemoved(msg.sender, shares, amountReturned);
    }

    // ============ Settlement ============

    /// @inheritdoc IMarket
    function settle(int256 _finalValue) external onlyOracle whenInitialized whenNotSettled {
        if (block.timestamp < resolutionTime) revert Errors.ResolutionTimeNotReached();
        if (_finalValue < outcomeLowerBound || _finalValue > outcomeUpperBound) {
            revert Errors.OutcomeOutOfBounds(_finalValue, outcomeLowerBound, outcomeUpperBound);
        }

        finalValue = _finalValue;
        settled = true;

        emit MarketSettled(_finalValue, block.timestamp);
    }

    /// @inheritdoc IMarket
    function settlePosition(uint256 positionId) external nonReentrant whenSettled returns (uint256 payout) {
        Position storage pos = _positions[positionId];
        if (pos.settled) revert Errors.PositionAlreadySettled();
        if (positionNFT.ownerOf(positionId) != msg.sender) revert Errors.NotPositionOwner();

        pos.settled = true;

        if (pos.isLp) {
            // LP position: gets f(finalValue) for their k contribution
            payout = NormalDistributionMath.calculateLpPayout(finalValue, pos.mean, pos.stdDev, pos.k);
        } else {
            // Trader position: gets collateral + position value difference
            payout = NormalDistributionMath.calculateTraderPayout(
                finalValue, pos.mean, pos.stdDev, pos.k, pos.oldMean, pos.oldStdDev, pos.collateral
            );

            // Reduce total collateral
            totalCollateral -= pos.collateral;
        }

        // Transfer payout
        if (payout > 0) {
            collateralToken.safeTransfer(msg.sender, payout);
        }

        emit PositionSettled(positionId, msg.sender, payout);
    }

    /// @inheritdoc IMarket
    function settleLpTokens() external nonReentrant whenSettled returns (uint256 payout) {
        uint256 lpBalance = balanceOf(msg.sender);
        if (lpBalance == 0) revert Errors.InsufficientShares();

        uint256 supply = totalSupply();

        // Calculate remaining funds after final distribution
        uint256 finalDist = NormalDistributionMath.calculateF(finalValue, currentMean, currentStdDev, currentK);

        uint256 remainingFunds = 0;
        if (finalDist <= totalBacking) {
            remainingFunds = totalBacking - finalDist;
        }

        // Add accumulated fees
        remainingFunds += accumulatedFees;

        // Calculate proportional payout
        payout = (lpBalance * remainingFunds) / supply;

        // Burn LP tokens
        _burn(msg.sender, lpBalance);

        // Transfer payout
        if (payout > 0) {
            collateralToken.safeTransfer(msg.sender, payout);
        }

        emit LpTokensSettled(msg.sender, lpBalance, payout);
    }

    // ============ View Functions ============

    /// @inheritdoc IMarket
    function getCurrentDistribution() external view returns (int256 mean, uint256 stdDev, uint256 k) {
        return (currentMean, currentStdDev, currentK);
    }

    /// @inheritdoc IMarket
    function getPosition(uint256 positionId) external view returns (Position memory) {
        return _positions[positionId];
    }

    /// @inheritdoc IMarket
    function calculateCollateralRequired(int256 newMean, uint256 newStdDev) external view returns (uint256 collateral) {
        collateral = NormalDistributionMath.calculateRequiredCollateral(
            currentMean, currentStdDev, newMean, newStdDev, currentK, newMean
        );
    }

    /// @inheritdoc IMarket
    function calculateMinimumSigma() public view returns (uint256 minSigma) {
        // σ_min = k² / (b² × √π)
        minSigma = NormalDistributionMath.minimumSigma(ud(currentK), ud(totalBacking)).intoUint256();
    }

    /// @inheritdoc IMarket
    function isSettled() external view returns (bool) {
        return settled;
    }

    /// @inheritdoc IMarket
    function getFinalValue() external view returns (int256) {
        return finalValue;
    }

    // ============ Admin Functions ============

    /// @notice Pause trading
    /// @dev Only callable by factory
    function pause() external onlyFactory {
        _pause();
    }

    /// @notice Unpause trading
    /// @dev Only callable by factory
    function unpause() external onlyFactory {
        _unpause();
    }

    /// @notice Update oracle address
    /// @param newOracle New oracle address
    /// @dev Only callable by factory
    function setOracle(address newOracle) external onlyFactory {
        oracle = newOracle;
    }

    /// @notice Update treasury address
    /// @param newTreasury New treasury address
    /// @dev Only callable by factory
    function setTreasury(address newTreasury) external onlyFactory {
        treasury = newTreasury;
    }
}
