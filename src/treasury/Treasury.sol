// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Ownable2Step, Ownable} from "@openzeppelin/access/Ownable2Step.sol";
import {IERC20} from "@openzeppelin/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/token/ERC20/utils/SafeERC20.sol";

import {ITreasury} from "../interfaces/ITreasury.sol";
import {Errors} from "../libraries/Errors.sol";

/// @title Treasury
/// @notice Protocol treasury for fee collection and distribution
/// @dev Collects trading fees from markets and allows controlled withdrawal
contract Treasury is ITreasury, Ownable2Step {
    using SafeERC20 for IERC20;

    // ============ Constants ============

    /// @notice Basis points denominator (100%)
    uint256 public constant BPS_DENOMINATOR = 10000;

    // ============ State Variables ============

    /// @notice LP share of fees in basis points (default 80%)
    uint256 public lpShareBps;

    /// @notice Collected fees by token address
    mapping(address => uint256) public collectedFees;

    /// @notice Authorized markets that can deposit fees
    mapping(address => bool) public authorizedMarkets;

    /// @notice Market factory address (can authorize markets)
    address public factory;

    // ============ Constructor ============

    /// @notice Deploy the treasury
    /// @param _owner Initial owner address
    /// @param _lpShareBps Initial LP share in basis points
    constructor(address _owner, uint256 _lpShareBps) Ownable(_owner) {
        if (_lpShareBps > BPS_DENOMINATOR) revert Errors.FeeTooHigh(_lpShareBps, BPS_DENOMINATOR);
        lpShareBps = _lpShareBps;
    }

    // ============ Modifiers ============

    /// @notice Restricts to authorized markets only
    modifier onlyAuthorized() {
        if (!authorizedMarkets[msg.sender] && msg.sender != factory) {
            revert Errors.Unauthorized();
        }
        _;
    }

    // ============ Admin Functions ============

    /// @notice Set the market factory address
    /// @param _factory Factory address
    function setFactory(address _factory) external onlyOwner {
        if (_factory == address(0)) revert Errors.ZeroAddress();
        factory = _factory;
    }

    /// @notice Authorize a market to deposit fees
    /// @param market Market address to authorize
    function authorizeMarket(address market) external {
        if (msg.sender != owner() && msg.sender != factory) {
            revert Errors.Unauthorized();
        }
        authorizedMarkets[market] = true;
    }

    /// @notice Revoke market authorization
    /// @param market Market address to revoke
    function revokeMarket(address market) external onlyOwner {
        authorizedMarkets[market] = false;
    }

    /// @inheritdoc ITreasury
    function setFeeShare(uint256 newLpShareBps) external onlyOwner {
        if (newLpShareBps > BPS_DENOMINATOR) {
            revert Errors.FeeTooHigh(newLpShareBps, BPS_DENOMINATOR);
        }

        uint256 oldShare = lpShareBps;
        lpShareBps = newLpShareBps;

        emit FeeShareUpdated(oldShare, newLpShareBps);
    }

    // ============ Fee Collection ============

    /// @inheritdoc ITreasury
    function collectFees(address token, uint256 amount) external onlyAuthorized {
        if (amount == 0) return;

        // Transfer fees from market
        IERC20(token).safeTransferFrom(msg.sender, address(this), amount);

        // Track collected amount
        collectedFees[token] += amount;

        emit FeesCollected(msg.sender, token, amount);
    }

    /// @notice Receive fees directly (when market pushes fees)
    /// @param token Token address
    /// @param amount Amount received
    /// @dev Called by markets that push fees instead of pull
    function receiveFees(address token, uint256 amount) external onlyAuthorized {
        if (amount == 0) return;

        // Fees already transferred, just track
        collectedFees[token] += amount;

        emit FeesCollected(msg.sender, token, amount);
    }

    // ============ Fee Withdrawal ============

    /// @inheritdoc ITreasury
    function withdrawFees(address token, uint256 amount, address recipient) external onlyOwner {
        if (recipient == address(0)) revert Errors.ZeroAddress();
        if (amount == 0) revert Errors.ZeroAmount();
        if (amount > collectedFees[token]) {
            revert Errors.InsufficientBalance();
        }

        // Update tracked amount
        collectedFees[token] -= amount;

        // Transfer to recipient
        IERC20(token).safeTransfer(recipient, amount);

        emit FeesWithdrawn(token, amount, recipient);
    }

    /// @notice Withdraw all fees of a token
    /// @param token Token address
    /// @param recipient Address to receive fees
    function withdrawAllFees(address token, address recipient) external onlyOwner {
        if (recipient == address(0)) revert Errors.ZeroAddress();

        uint256 amount = collectedFees[token];
        if (amount == 0) return;

        // Update tracked amount
        collectedFees[token] = 0;

        // Transfer to recipient
        IERC20(token).safeTransfer(recipient, amount);

        emit FeesWithdrawn(token, amount, recipient);
    }

    // ============ View Functions ============

    /// @inheritdoc ITreasury
    function treasuryShareBps() external view returns (uint256) {
        return BPS_DENOMINATOR - lpShareBps;
    }

    /// @notice Get the actual token balance
    /// @param token Token address
    /// @return balance Token balance
    function getBalance(address token) external view returns (uint256 balance) {
        return IERC20(token).balanceOf(address(this));
    }

    /// @notice Check if a market is authorized
    /// @param market Market address
    /// @return True if authorized
    function isAuthorized(address market) external view returns (bool) {
        return authorizedMarkets[market] || market == factory;
    }

    // ============ Emergency Functions ============

    /// @notice Emergency rescue of stuck tokens
    /// @param token Token to rescue
    /// @param amount Amount to rescue
    /// @param recipient Address to receive tokens
    /// @dev Only for tokens not tracked as fees
    function emergencyRescue(address token, uint256 amount, address recipient) external onlyOwner {
        if (recipient == address(0)) revert Errors.ZeroAddress();

        IERC20(token).safeTransfer(recipient, amount);
    }
}
