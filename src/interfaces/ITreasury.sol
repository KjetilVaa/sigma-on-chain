// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// @title ITreasury
/// @notice Interface for protocol treasury and fee collection
interface ITreasury {
    // ============ Events ============

    /// @notice Emitted when fees are collected from a market
    event FeesCollected(address indexed market, address indexed token, uint256 amount);

    /// @notice Emitted when fees are distributed
    event FeesDistributed(address indexed token, uint256 amount, address indexed recipient);

    /// @notice Emitted when fees are withdrawn
    event FeesWithdrawn(address indexed token, uint256 amount, address indexed recipient);

    /// @notice Emitted when fee share is updated
    event FeeShareUpdated(uint256 oldLpShare, uint256 newLpShare);

    // ============ View Functions ============

    /// @notice Get total collected fees for a token
    /// @param token Token address
    /// @return amount Total fees collected
    function collectedFees(address token) external view returns (uint256 amount);

    /// @notice Get LP fee share in basis points
    /// @return share LP share (e.g., 8000 = 80%)
    function lpShareBps() external view returns (uint256 share);

    /// @notice Get treasury fee share in basis points
    /// @return share Treasury share (e.g., 2000 = 20%)
    function treasuryShareBps() external view returns (uint256 share);

    // ============ State-Changing Functions ============

    /// @notice Collect fees from a market
    /// @param token Token to collect
    /// @param amount Amount to collect
    /// @dev Only callable by registered markets
    function collectFees(address token, uint256 amount) external;

    /// @notice Withdraw fees to a recipient
    /// @param token Token to withdraw
    /// @param amount Amount to withdraw
    /// @param recipient Address to receive fees
    /// @dev Only callable by admin
    function withdrawFees(address token, uint256 amount, address recipient) external;

    /// @notice Update fee share split
    /// @param newLpShareBps New LP share in basis points
    /// @dev Only callable by admin. Treasury share = 10000 - lpShare
    function setFeeShare(uint256 newLpShareBps) external;
}
