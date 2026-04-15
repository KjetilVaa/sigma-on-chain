// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Ownable2Step, Ownable} from "@openzeppelin/access/Ownable2Step.sol";

import {IOracleCoordinator} from "../interfaces/IOracleCoordinator.sol";
import {IMarket} from "../interfaces/IMarket.sol";
import {Errors} from "../libraries/Errors.sol";

/// @title SimpleOracle
/// @notice Admin-controlled oracle for MVP market resolution
/// @dev Implements IOracleCoordinator for future upgrade to full AAON
contract SimpleOracle is IOracleCoordinator, Ownable2Step {
    // ============ State Variables ============

    /// @notice Authorized resolvers who can submit resolutions
    mapping(address => bool) public resolvers;

    /// @notice Resolution request tracking
    mapping(address => bytes32) public requestIds;

    /// @notice Submitted resolution values
    mapping(address => int256) private _resolutionValues;

    /// @notice Whether resolution has been submitted
    mapping(address => bool) private _resolutionSubmitted;

    /// @notice Request counter for generating unique IDs
    uint256 private _requestCounter;

    // ============ Constructor ============

    /// @notice Deploy the simple oracle
    /// @param _owner Initial owner address
    constructor(address _owner) Ownable(_owner) {
        // Owner is automatically a resolver
        resolvers[_owner] = true;
        emit ResolverAdded(_owner);
    }

    // ============ Resolver Management ============

    /// @inheritdoc IOracleCoordinator
    function addResolver(address resolver) external onlyOwner {
        if (resolver == address(0)) revert Errors.ZeroAddress();
        if (resolvers[resolver]) return; // Already a resolver

        resolvers[resolver] = true;
        emit ResolverAdded(resolver);
    }

    /// @inheritdoc IOracleCoordinator
    function removeResolver(address resolver) external onlyOwner {
        if (!resolvers[resolver]) return; // Not a resolver

        resolvers[resolver] = false;
        emit ResolverRemoved(resolver);
    }

    // ============ Resolution Functions ============

    /// @inheritdoc IOracleCoordinator
    function requestResolution(address market) external returns (bytes32 requestId) {
        // Verify market has passed resolution time
        uint256 resolutionTime = IMarket(market).resolutionTime();
        if (block.timestamp < resolutionTime) revert Errors.ResolutionTimeNotReached();

        // Check if already requested
        if (requestIds[market] != bytes32(0)) {
            return requestIds[market];
        }

        // Generate request ID
        requestId = keccak256(abi.encodePacked(market, block.timestamp, ++_requestCounter));
        requestIds[market] = requestId;

        emit ResolutionRequested(requestId, market, resolutionTime);
    }

    /// @inheritdoc IOracleCoordinator
    function submitResolution(address market, int256 value) external {
        if (!resolvers[msg.sender]) revert Errors.OnlyResolver();
        if (requestIds[market] == bytes32(0)) revert Errors.ResolutionNotRequested();
        if (_resolutionSubmitted[market]) revert Errors.ResolutionAlreadySubmitted();

        // Store resolution
        _resolutionValues[market] = value;
        _resolutionSubmitted[market] = true;

        // Call market's settle function
        IMarket(market).settle(value);

        emit ResolutionSubmitted(requestIds[market], market, value, msg.sender);
        emit MarketFinalized(requestIds[market], market, value);
    }

    // ============ View Functions ============

    /// @inheritdoc IOracleCoordinator
    function isResolver(address resolver) external view returns (bool) {
        return resolvers[resolver];
    }

    /// @inheritdoc IOracleCoordinator
    function getRequestId(address market) external view returns (bytes32) {
        return requestIds[market];
    }

    /// @inheritdoc IOracleCoordinator
    function isResolutionSubmitted(address market) external view returns (bool) {
        return _resolutionSubmitted[market];
    }

    /// @inheritdoc IOracleCoordinator
    function getResolutionValue(address market) external view returns (int256) {
        return _resolutionValues[market];
    }

    // ============ Emergency Functions ============

    /// @notice Emergency function to directly resolve a market (owner only)
    /// @param market Market address to resolve
    /// @param value Resolution value
    /// @dev Bypasses request requirement - use only in emergencies
    function emergencyResolve(address market, int256 value) external onlyOwner {
        // Generate request ID if not already requested
        if (requestIds[market] == bytes32(0)) {
            bytes32 requestId = keccak256(abi.encodePacked(market, block.timestamp, ++_requestCounter));
            requestIds[market] = requestId;
        }

        // Store resolution
        _resolutionValues[market] = value;
        _resolutionSubmitted[market] = true;

        // Call market's settle function
        IMarket(market).settle(value);

        emit ResolutionSubmitted(requestIds[market], market, value, msg.sender);
        emit MarketFinalized(requestIds[market], market, value);
    }
}
