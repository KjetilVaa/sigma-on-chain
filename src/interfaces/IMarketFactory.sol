// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {IMarket} from "./IMarket.sol";

/// @title IMarketFactory
/// @notice Interface for permissionless market deployment
interface IMarketFactory {
    // ============ Structs ============

    /// @notice Market registry information
    struct MarketInfo {
        address creator;
        address positionNFT;
        address collateralToken;
        uint256 createdAt;
        bool active;
    }

    // ============ Events ============

    /// @notice Emitted when a new market is created
    event MarketCreated(
        address indexed market,
        address indexed creator,
        address indexed collateralToken,
        string question,
        uint256 startTime,
        uint256 resolutionTime,
        int256 initialMean,
        uint256 initialStdDev,
        uint256 initialK,
        uint256 initialBacking
    );

    /// @notice Emitted when default trading fee is updated
    event DefaultFeeUpdated(uint256 oldFee, uint256 newFee);

    /// @notice Emitted when treasury is updated
    event TreasuryUpdated(address oldTreasury, address newTreasury);

    /// @notice Emitted when collateral whitelist status changes
    event CollateralWhitelisted(address indexed token, bool status);

    // ============ View Functions ============

    /// @notice Get default trading fee in basis points
    /// @return feeBps Trading fee in basis points
    function defaultTradingFeeBps() external view returns (uint256 feeBps);

    /// @notice Get treasury address
    /// @return treasury Treasury contract address
    function treasury() external view returns (address treasury);

    /// @notice Check if token is whitelisted as collateral
    /// @param token Token address to check
    /// @return True if whitelisted
    function whitelistedCollateral(address token) external view returns (bool);

    /// @notice Get market info by address
    /// @param market Market address
    /// @return info Market information
    function getMarketInfo(address market) external view returns (MarketInfo memory info);

    /// @notice Get all deployed markets
    /// @return markets Array of market addresses
    function getAllMarkets() external view returns (address[] memory markets);

    /// @notice Get markets created by a specific address
    /// @param creator Creator address
    /// @return markets Array of market addresses
    function getMarketsByCreator(address creator) external view returns (address[] memory markets);

    /// @notice Get total number of markets
    /// @return count Number of markets deployed
    function getMarketCount() external view returns (uint256 count);

    /// @notice Check if address is a valid registered market
    /// @param market Address to check
    /// @return True if valid market
    function isValidMarket(address market) external view returns (bool);

    // ============ State-Changing Functions ============

    /// @notice Create a new distribution market
    /// @param params Market parameters struct
    /// @param initialMean Initial distribution mean
    /// @param initialStdDev Initial distribution standard deviation
    /// @param initialK Initial k constant
    /// @param initialBacking Initial backing liquidity
    /// @return market Deployed market address
    /// @return positionId Initial LP position ID
    function createMarket(
        IMarket.MarketParams calldata params,
        int256 initialMean,
        uint256 initialStdDev,
        uint256 initialK,
        uint256 initialBacking
    ) external returns (address market, uint256 positionId);

    /// @notice Set default trading fee
    /// @param newFeeBps New fee in basis points
    /// @dev Only callable by owner
    function setDefaultTradingFee(uint256 newFeeBps) external;

    /// @notice Set treasury address
    /// @param newTreasury New treasury address
    /// @dev Only callable by owner
    function setTreasury(address newTreasury) external;

    /// @notice Whitelist or delist a collateral token
    /// @param token Token address
    /// @param status True to whitelist, false to delist
    /// @dev Only callable by owner
    function whitelistCollateral(address token, bool status) external;
}
