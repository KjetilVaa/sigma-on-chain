// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Script, console} from "forge-std/Script.sol";

/// @title Base
/// @notice Shared base contract for deployment scripts
/// @dev Loads configuration from environment variables
abstract contract Base is Script {
    // ============ Environment Variables ============

    /// @notice Deployer private key
    uint256 internal deployerPrivateKey;

    /// @notice Deployer address (derived from private key)
    address internal deployer;

    /// @notice Multisig address for oracle dispute resolution
    address internal multisig;

    /// @notice Default trading fee in basis points
    uint256 internal defaultFeeBps;

    /// @notice LP share of fees in basis points
    uint256 internal lpShareBps;

    /// @notice Oracle node addresses
    address internal oracleNode1;
    address internal oracleNode2;
    address internal oracleNode3;

    // ============ Deployed Contract Addresses ============

    address internal mockUsdcAddress;
    address internal treasuryAddress;
    address internal marketDeployerAddress;
    address internal marketFactoryAddress;
    address internal multiModelOracleAddress;

    // ============ Setup ============

    /// @notice Load configuration from environment
    function loadConfig() internal {
        // Required
        deployerPrivateKey = vm.envUint("PRIVATE_KEY");
        deployer = vm.addr(deployerPrivateKey);

        // Optional with defaults
        multisig = vm.envOr("MULTISIG_ADDRESS", deployer);
        defaultFeeBps = vm.envOr("DEFAULT_FEE_BPS", uint256(30));
        lpShareBps = vm.envOr("LP_SHARE_BPS", uint256(8000));

        // Oracle nodes (optional, default to deployer for testing)
        oracleNode1 = vm.envOr("ORACLE_NODE_1", deployer);
        oracleNode2 = vm.envOr("ORACLE_NODE_2", deployer);
        oracleNode3 = vm.envOr("ORACLE_NODE_3", deployer);

        // Deployed addresses (optional, for post-deployment scripts)
        mockUsdcAddress = vm.envOr("MOCK_USDC_ADDRESS", address(0));
        treasuryAddress = vm.envOr("TREASURY_ADDRESS", address(0));
        marketDeployerAddress = vm.envOr("MARKET_DEPLOYER_ADDRESS", address(0));
        marketFactoryAddress = vm.envOr("MARKET_FACTORY_ADDRESS", address(0));
        multiModelOracleAddress = vm.envOr("MULTI_MODEL_ORACLE_ADDRESS", address(0));
    }

    /// @notice Load deployed contract addresses (required for post-deployment scripts)
    function loadDeployedAddresses() internal {
        mockUsdcAddress = vm.envAddress("MOCK_USDC_ADDRESS");
        treasuryAddress = vm.envAddress("TREASURY_ADDRESS");
        marketDeployerAddress = vm.envAddress("MARKET_DEPLOYER_ADDRESS");
        marketFactoryAddress = vm.envAddress("MARKET_FACTORY_ADDRESS");
        multiModelOracleAddress = vm.envAddress("MULTI_MODEL_ORACLE_ADDRESS");
    }

    // ============ Helpers ============

    /// @notice Log a separator line
    function logSeparator() internal pure {
        console.log("========================================");
    }

    /// @notice Log deployment header
    /// @param title Header title
    function logHeader(string memory title) internal pure {
        logSeparator();
        console.log(title);
        logSeparator();
    }

    /// @notice Log contract deployment
    /// @param name Contract name
    /// @param addr Deployed address
    function logDeployment(string memory name, address addr) internal pure {
        console.log("%s: %s", name, addr);
    }

    /// @notice Get current timestamp
    function currentTimestamp() internal view returns (uint256) {
        return block.timestamp;
    }
}
