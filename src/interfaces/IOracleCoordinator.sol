// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// @title IOracleCoordinator
/// @notice Interface for oracle coordination and market resolution
/// @dev Designed to support both simple admin oracle and future AAON implementation
interface IOracleCoordinator {
    // ============ Events ============

    /// @notice Emitted when resolution is requested for a market
    event ResolutionRequested(bytes32 indexed requestId, address indexed market, uint256 resolutionTime);

    /// @notice Emitted when a resolution is submitted
    event ResolutionSubmitted(bytes32 indexed requestId, address indexed market, int256 value, address indexed resolver);

    /// @notice Emitted when a market is finalized
    event MarketFinalized(bytes32 indexed requestId, address indexed market, int256 finalValue);

    /// @notice Emitted when a resolver is added
    event ResolverAdded(address indexed resolver);

    /// @notice Emitted when a resolver is removed
    event ResolverRemoved(address indexed resolver);

    // ============ View Functions ============

    /// @notice Check if an address is an authorized resolver
    /// @param resolver Address to check
    /// @return True if authorized resolver
    function isResolver(address resolver) external view returns (bool);

    /// @notice Get resolution request ID for a market
    /// @param market Market address
    /// @return requestId The resolution request ID
    function getRequestId(address market) external view returns (bytes32 requestId);

    /// @notice Check if resolution has been submitted for a market
    /// @param market Market address
    /// @return True if resolution submitted
    function isResolutionSubmitted(address market) external view returns (bool);

    /// @notice Get the submitted resolution value
    /// @param market Market address
    /// @return value The submitted resolution value
    function getResolutionValue(address market) external view returns (int256 value);

    // ============ State-Changing Functions ============

    /// @notice Request resolution for a market
    /// @param market Market address to resolve
    /// @return requestId The resolution request ID
    /// @dev Can be called by anyone after market's resolution time
    function requestResolution(address market) external returns (bytes32 requestId);

    /// @notice Submit resolution value for a market
    /// @param market Market address
    /// @param value The resolved outcome value
    /// @dev Only callable by authorized resolvers
    function submitResolution(address market, int256 value) external;

    /// @notice Add an authorized resolver
    /// @param resolver Address to add
    /// @dev Only callable by admin
    function addResolver(address resolver) external;

    /// @notice Remove an authorized resolver
    /// @param resolver Address to remove
    /// @dev Only callable by admin
    function removeResolver(address resolver) external;
}
