// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {ERC20} from "@openzeppelin/token/ERC20/ERC20.sol";
import {ERC20Permit} from "@openzeppelin/token/ERC20/extensions/ERC20Permit.sol";
import {ERC20Votes} from "@openzeppelin/token/ERC20/extensions/ERC20Votes.sol";
import {Nonces} from "@openzeppelin/utils/Nonces.sol";
import {Ownable} from "@openzeppelin/access/Ownable.sol";

/// @title SigmaToken
/// @notice Governance and staking token for Sigma Protocol
/// @dev ERC20 with voting capabilities (ERC20Votes) and gasless approvals (ERC20Permit)
contract SigmaToken is ERC20, ERC20Permit, ERC20Votes, Ownable {
    /// @notice Maximum total supply: 1 billion tokens
    uint256 public constant MAX_SUPPLY = 1_000_000_000e18;

    /// @notice Tracks if initial minting has been done
    bool public initialMintDone;

    // ============ Events ============

    /// @notice Emitted when initial mint is performed
    event InitialMint(address indexed recipient, uint256 amount);

    // ============ Errors ============

    /// @notice Thrown when trying to mint beyond max supply
    error ExceedsMaxSupply(uint256 requested, uint256 available);

    /// @notice Thrown when initial mint is attempted twice
    error InitialMintAlreadyDone();

    // ============ Constructor ============

    /// @notice Deploy the SIGMA token
    /// @param initialOwner Address to receive ownership
    constructor(address initialOwner) ERC20("Sigma Protocol", "SIGMA") ERC20Permit("Sigma Protocol") Ownable(initialOwner) {}

    // ============ Minting Functions ============

    /// @notice Perform initial token distribution
    /// @param recipient Address to receive initial tokens
    /// @param amount Amount of tokens to mint
    /// @dev Can only be called once by owner
    function initialMint(address recipient, uint256 amount) external onlyOwner {
        if (initialMintDone) revert InitialMintAlreadyDone();
        if (amount > MAX_SUPPLY) revert ExceedsMaxSupply(amount, MAX_SUPPLY);

        initialMintDone = true;
        _mint(recipient, amount);

        emit InitialMint(recipient, amount);
    }

    /// @notice Mint additional tokens (for future governance-approved minting)
    /// @param to Address to receive tokens
    /// @param amount Amount to mint
    /// @dev Only callable by owner, respects max supply
    function mint(address to, uint256 amount) external onlyOwner {
        uint256 available = MAX_SUPPLY - totalSupply();
        if (amount > available) revert ExceedsMaxSupply(amount, available);

        _mint(to, amount);
    }

    // ============ Required Overrides ============

    /// @notice Override required by Solidity for ERC20Votes
    function _update(address from, address to, uint256 amount) internal override(ERC20, ERC20Votes) {
        super._update(from, to, amount);
    }

    /// @notice Override required by Solidity for ERC20Permit
    function nonces(address owner) public view override(ERC20Permit, Nonces) returns (uint256) {
        return super.nonces(owner);
    }
}
