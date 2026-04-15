// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {ERC20} from "@openzeppelin/token/ERC20/ERC20.sol";

/// @title MockUSDC
/// @notice Mock USDC token for testnet deployments
/// @dev 18 decimals for compatibility with Sigma Protocol math library
contract MockUSDC is ERC20 {
    constructor() ERC20("Mock USDC", "USDC") {
        _mint(msg.sender, 1_000_000 * 1e18);
    }

    /// @notice Mint tokens to any address (testnet only)
    /// @param to Recipient address
    /// @param amount Amount to mint
    function mint(address to, uint256 amount) external {
        _mint(to, amount);
    }

    /// @notice Faucet function for easy testnet usage
    /// @dev Mints 10,000 USDC to caller
    function faucet() external {
        _mint(msg.sender, 10_000 * 1e18);
    }
}
