// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test, console2} from "forge-std/Test.sol";
import {ERC20} from "@openzeppelin/token/ERC20/ERC20.sol";

/// @notice Mock ERC20 token for testing
contract MockERC20 is ERC20 {
    uint8 private _decimals;

    constructor(string memory name, string memory symbol, uint8 decimals_) ERC20(name, symbol) {
        _decimals = decimals_;
    }

    function mint(address to, uint256 amount) external {
        _mint(to, amount);
    }

    function burn(address from, uint256 amount) external {
        _burn(from, amount);
    }

    function decimals() public view override returns (uint8) {
        return _decimals;
    }
}

/// @title BaseTest
/// @notice Base test contract with common setup and utilities
abstract contract BaseTest is Test {
    // ============ Test Accounts ============

    address public owner;
    address public alice;
    address public bob;
    address public charlie;
    address public oracle;
    address public treasury;

    // ============ Mock Tokens ============

    MockERC20 public usdc;

    // ============ Constants ============

    uint256 public constant PRECISION = 1e18;
    uint256 public constant USDC_DECIMALS = 18; // Using 18 decimals for consistency with math library

    // ============ Setup ============

    function setUp() public virtual {
        // Create test accounts
        owner = makeAddr("owner");
        alice = makeAddr("alice");
        bob = makeAddr("bob");
        charlie = makeAddr("charlie");
        oracle = makeAddr("oracle");
        treasury = makeAddr("treasury");

        // Deploy mock USDC (18 decimals for precision compatibility with math library)
        usdc = new MockERC20("USD Coin", "USDC", 18);

        // Fund test accounts
        usdc.mint(alice, 1_000_000e18); // 1M USDC
        usdc.mint(bob, 1_000_000e18);
        usdc.mint(charlie, 1_000_000e18);

        // Label addresses for better trace output
        vm.label(address(usdc), "USDC");
    }

    // ============ Utilities ============

    /// @notice Skip time forward
    function skipTime(uint256 time) internal {
        vm.warp(block.timestamp + time);
    }

    /// @notice Bound int256 between min and max
    function boundInt(int256 x, int256 min, int256 max) internal pure returns (int256) {
        if (min > max) {
            (min, max) = (max, min);
        }
        uint256 range = uint256(max - min);
        return min + int256(uint256(x) % (range + 1));
    }

    /// @notice Get block timestamp
    function timestamp() internal view returns (uint256) {
        return block.timestamp;
    }

    /// @notice Expect a custom error
    function expectRevertSelector(bytes4 selector) internal {
        vm.expectRevert(selector);
    }
}
