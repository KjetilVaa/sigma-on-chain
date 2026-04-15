// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Market} from "./Market.sol";
import {MarketPosition} from "./MarketPosition.sol";

/// @title MarketDeployer
/// @notice Deploys Market and MarketPosition contracts
/// @dev Separated from factory to reduce factory bytecode size
contract MarketDeployer {
    /// @notice Deploy a new market and position NFT pair
    /// @param factory Factory address (for position NFT ownership)
    /// @return market The deployed market address
    /// @return positionNFT The deployed position NFT address
    /// @dev Factory must call positionNFT.setMarket(market) after this
    function deploy(address factory) external returns (address market, address positionNFT) {
        // Create position NFT contract (factory is owner)
        MarketPosition position = new MarketPosition(factory);
        positionNFT = address(position);

        // Create market contract (pass factory address)
        Market newMarket = new Market(positionNFT, factory);
        market = address(newMarket);

        // Note: Factory must call position.setMarket(market) since it's the owner
    }
}
