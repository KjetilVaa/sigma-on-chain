// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// @title Errors
/// @notice Custom error definitions for the Sigma Protocol
library Errors {
    // Market Errors
    error MarketAlreadyInitialized();
    error MarketNotInitialized();
    error MarketAlreadySettled();
    error MarketNotSettled();
    error ResolutionTimeNotReached();
    error InvalidResolutionTime();
    error OutcomeOutOfBounds(int256 value, int256 lowerBound, int256 upperBound);

    // Trading Errors
    error InsufficientCollateral(uint256 required, uint256 provided);
    error SigmaBelowMinimum(uint256 provided, uint256 minimum);
    error SlippageExceeded(uint256 required, uint256 maxAllowed);
    error ZeroAmount();
    error InvalidDistributionParameters();
    error SizeTooSmall(uint256 provided, uint256 minimum);

    // Position Errors
    error PositionAlreadySettled();
    error NotPositionOwner();
    error InvalidPositionId();

    // Liquidity Errors
    error InsufficientLiquidity();
    error InsufficientShares();

    // Oracle Errors
    error OnlyOracle();
    error OnlyResolver();
    error InvalidOracleValue();
    error ResolutionNotRequested();
    error ResolutionAlreadySubmitted();

    // Multi-Model Oracle Errors
    error NodeAlreadyRegistered();
    error NodeNotRegistered();
    error NodeNotActive();
    error OnlyNode();
    error OnlyMultisig();
    error ResolutionAlreadyRequested();
    error SubmissionWindowClosed();
    error AlreadySubmitted();
    error NotPendingState();
    error NotConsensusState();
    error NotChallengedState();
    error ChallengeWindowClosed();
    error ChallengeWindowActive();
    error InsufficientChallengeBond(uint256 required, uint256 provided);

    // Access Control Errors
    error OnlyFactory();
    error OnlyMarket();
    error Unauthorized();
    error ZeroAddress();

    // Factory Errors
    error InvalidTreasury();
    error FeeTooHigh(uint256 provided, uint256 maximum);
    error CollateralNotWhitelisted(address token);
    error InvalidOutcomeBounds(int256 lower, int256 upper);
    error EmptyQuestion();
    error MarketNotActive();
    error NotMarketCreator();

    // Time Errors
    error TradingNotStarted();
    error InvalidStartTime();

    // Token Errors
    error TransferFailed();
    error InsufficientBalance();
    error InsufficientAllowance();

    // Math Errors
    error MathOverflow();
    error MathUnderflow();
    error DivisionByZero();
    error NewtonRaphsonNotConverged();
}
