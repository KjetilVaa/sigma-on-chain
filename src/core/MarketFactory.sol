// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Ownable2Step, Ownable} from "@openzeppelin/access/Ownable2Step.sol";
import {IERC20} from "@openzeppelin/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/token/ERC20/utils/SafeERC20.sol";

import {IMarketFactory} from "../interfaces/IMarketFactory.sol";
import {IMarket} from "../interfaces/IMarket.sol";
import {Market} from "./Market.sol";
import {MarketDeployer} from "./MarketDeployer.sol";
import {MarketPosition} from "./MarketPosition.sol";
import {Errors} from "../libraries/Errors.sol";

/// @title MarketFactory
/// @notice Factory for deploying distribution markets with access control
/// @dev Deploys Market contracts and associated MarketPosition NFTs
contract MarketFactory is IMarketFactory, Ownable2Step {
    using SafeERC20 for IERC20;

    // ============ Events ============

    /// @notice Emitted when market creator is updated
    event MarketCreatorUpdated(address oldCreator, address newCreator);

    /// @notice Emitted when permissionless mode is toggled
    event PermissionlessUpdated(bool enabled);

    // ============ Modifiers ============

    /// @notice Restricts market creation to authorized addresses
    modifier canCreateMarket() {
        if (!permissionless && msg.sender != marketCreator && msg.sender != owner()) {
            revert Errors.NotMarketCreator();
        }
        _;
    }

    // ============ State Variables ============

    /// @notice Default trading fee in basis points (0.3% = 30 bps)
    uint256 public defaultTradingFeeBps;

    /// @notice Protocol treasury address
    address public treasury;

    /// @notice Market deployer contract
    MarketDeployer public deployer;

    /// @notice Dedicated market creator address
    address public marketCreator;

    /// @notice Whether market creation is permissionless
    bool public permissionless;

    /// @notice Whether a token is whitelisted as collateral
    mapping(address => bool) public whitelistedCollateral;

    /// @notice Array of all deployed markets
    address[] private _allMarkets;

    /// @notice Markets created by a specific creator
    mapping(address => address[]) private _creatorMarkets;

    /// @notice Market info by address
    mapping(address => MarketInfo) private _marketInfo;

    // ============ Constants ============

    /// @notice Maximum trading fee (5% = 500 bps)
    uint256 public constant MAX_TRADING_FEE_BPS = 500;

    /// @notice Minimum initial backing (to prevent dust markets)
    uint256 public constant MIN_INITIAL_BACKING = 1e15; // 0.001 tokens with 18 decimals

    // ============ Constructor ============

    /// @notice Deploy the market factory
    /// @param _owner Initial owner address
    /// @param _treasury Treasury address for fee collection
    /// @param _deployer Market deployer contract address
    /// @param _defaultFeeBps Default trading fee in basis points
    constructor(address _owner, address _treasury, address _deployer, uint256 _defaultFeeBps) Ownable(_owner) {
        if (_treasury == address(0)) revert Errors.InvalidTreasury();
        if (_deployer == address(0)) revert Errors.ZeroAddress();
        if (_defaultFeeBps > MAX_TRADING_FEE_BPS) revert Errors.FeeTooHigh(_defaultFeeBps, MAX_TRADING_FEE_BPS);

        treasury = _treasury;
        deployer = MarketDeployer(_deployer);
        defaultTradingFeeBps = _defaultFeeBps;
    }

    // ============ Market Creation ============

    /// @inheritdoc IMarketFactory
    function createMarket(
        IMarket.MarketParams calldata params,
        int256 initialMean,
        uint256 initialStdDev,
        uint256 initialK,
        uint256 initialBacking
    ) external canCreateMarket returns (address market, uint256 positionId) {
        // Validate parameters
        _validateMarketParams(params, initialBacking);

        // Validate distribution parameters
        if (initialStdDev == 0) revert Errors.InvalidDistributionParameters();
        if (initialK == 0) revert Errors.InvalidDistributionParameters();

        // Validate initial mean is within outcome bounds
        if (initialMean < params.outcomeLowerBound || initialMean > params.outcomeUpperBound) {
            revert Errors.OutcomeOutOfBounds(initialMean, params.outcomeLowerBound, params.outcomeUpperBound);
        }

        // Deploy market and position NFT via deployer
        (address newMarketAddr, address positionNFTAddr) = deployer.deploy(address(this));
        Market newMarket = Market(newMarketAddr);

        // Link position NFT to market (we're the owner)
        MarketPosition(positionNFTAddr).setMarket(newMarketAddr);

        // Store market info
        _marketInfo[newMarketAddr] = MarketInfo({
            creator: msg.sender,
            positionNFT: positionNFTAddr,
            collateralToken: params.collateralToken,
            createdAt: block.timestamp,
            active: true
        });

        // Track market
        _allMarkets.push(newMarketAddr);
        _creatorMarkets[msg.sender].push(newMarketAddr);

        // Transfer collateral from creator to the new market directly
        IERC20(params.collateralToken).safeTransferFrom(msg.sender, newMarketAddr, initialBacking);

        // Initialize market (collateral already transferred)
        positionId = newMarket.initialize(params, initialMean, initialStdDev, initialK, initialBacking, msg.sender);

        emit MarketCreated(
            newMarketAddr,
            msg.sender,
            params.collateralToken,
            params.question,
            params.startTime,
            params.resolutionTime,
            initialMean,
            initialStdDev,
            initialK,
            initialBacking
        );

        return (newMarketAddr, positionId);
    }

    // ============ Admin Functions ============

    /// @inheritdoc IMarketFactory
    function setDefaultTradingFee(uint256 newFeeBps) external onlyOwner {
        if (newFeeBps > MAX_TRADING_FEE_BPS) revert Errors.FeeTooHigh(newFeeBps, MAX_TRADING_FEE_BPS);

        uint256 oldFee = defaultTradingFeeBps;
        defaultTradingFeeBps = newFeeBps;

        emit DefaultFeeUpdated(oldFee, newFeeBps);
    }

    /// @inheritdoc IMarketFactory
    function setTreasury(address newTreasury) external onlyOwner {
        if (newTreasury == address(0)) revert Errors.InvalidTreasury();

        address oldTreasury = treasury;
        treasury = newTreasury;

        emit TreasuryUpdated(oldTreasury, newTreasury);
    }

    /// @inheritdoc IMarketFactory
    function whitelistCollateral(address token, bool status) external onlyOwner {
        if (token == address(0)) revert Errors.ZeroAddress();

        whitelistedCollateral[token] = status;

        emit CollateralWhitelisted(token, status);
    }

    /// @notice Set the dedicated market creator address
    /// @param newCreator New market creator address
    function setMarketCreator(address newCreator) external onlyOwner {
        address oldCreator = marketCreator;
        marketCreator = newCreator;
        emit MarketCreatorUpdated(oldCreator, newCreator);
    }

    /// @notice Enable or disable permissionless market creation
    /// @param enabled True to allow anyone to create markets
    function setPermissionless(bool enabled) external onlyOwner {
        permissionless = enabled;
        emit PermissionlessUpdated(enabled);
    }

    /// @notice Pause a market
    /// @param market Market address to pause
    function pauseMarket(address market) external onlyOwner {
        if (!_marketInfo[market].active) revert Errors.MarketNotActive();
        Market(market).pause();
    }

    /// @notice Unpause a market
    /// @param market Market address to unpause
    function unpauseMarket(address market) external onlyOwner {
        if (!_marketInfo[market].active) revert Errors.MarketNotActive();
        Market(market).unpause();
    }

    /// @notice Update oracle for a market
    /// @param market Market address
    /// @param newOracle New oracle address
    function setMarketOracle(address market, address newOracle) external onlyOwner {
        if (!_marketInfo[market].active) revert Errors.MarketNotActive();
        Market(market).setOracle(newOracle);
    }

    /// @notice Update treasury for a market
    /// @param market Market address
    /// @param newTreasury New treasury address
    function setMarketTreasury(address market, address newTreasury) external onlyOwner {
        if (!_marketInfo[market].active) revert Errors.MarketNotActive();
        Market(market).setTreasury(newTreasury);
    }

    /// @notice Deactivate a market in the registry
    /// @param market Market address to deactivate
    function deactivateMarket(address market) external onlyOwner {
        if (!_marketInfo[market].active) revert Errors.MarketNotActive();
        _marketInfo[market].active = false;
    }

    // ============ View Functions ============

    /// @inheritdoc IMarketFactory
    function getMarketInfo(address market) external view returns (MarketInfo memory) {
        return _marketInfo[market];
    }

    /// @inheritdoc IMarketFactory
    function getAllMarkets() external view returns (address[] memory) {
        return _allMarkets;
    }

    /// @inheritdoc IMarketFactory
    function getMarketsByCreator(address creator) external view returns (address[] memory) {
        return _creatorMarkets[creator];
    }

    /// @inheritdoc IMarketFactory
    function getMarketCount() external view returns (uint256) {
        return _allMarkets.length;
    }

    /// @inheritdoc IMarketFactory
    function isValidMarket(address market) external view returns (bool) {
        return _marketInfo[market].createdAt > 0;
    }

    // ============ Internal Functions ============

    /// @notice Validate market creation parameters
    /// @param params Market parameters
    /// @param initialBacking Initial liquidity amount
    function _validateMarketParams(IMarket.MarketParams calldata params, uint256 initialBacking) internal view {
        // Check collateral is whitelisted
        if (!whitelistedCollateral[params.collateralToken]) {
            revert Errors.CollateralNotWhitelisted(params.collateralToken);
        }

        // Check start time is valid (can be now or in future)
        if (params.startTime < block.timestamp) {
            revert Errors.InvalidStartTime();
        }

        // Check start time is before resolution time
        if (params.startTime >= params.resolutionTime) {
            revert Errors.InvalidStartTime();
        }

        // Check resolution time is in future
        if (params.resolutionTime <= block.timestamp) {
            revert Errors.InvalidResolutionTime();
        }

        // Check outcome bounds
        if (params.outcomeLowerBound >= params.outcomeUpperBound) {
            revert Errors.InvalidOutcomeBounds(params.outcomeLowerBound, params.outcomeUpperBound);
        }

        // Check oracle is set
        if (params.oracle == address(0)) {
            revert Errors.ZeroAddress();
        }

        // Check trading fee
        if (params.tradingFeeBps > MAX_TRADING_FEE_BPS) {
            revert Errors.FeeTooHigh(params.tradingFeeBps, MAX_TRADING_FEE_BPS);
        }

        // Check minimum backing
        if (initialBacking < MIN_INITIAL_BACKING) {
            revert Errors.InsufficientLiquidity();
        }

        // Check question is not empty
        if (bytes(params.question).length == 0) {
            revert Errors.EmptyQuestion();
        }
    }
}
