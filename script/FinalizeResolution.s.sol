// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Script, console} from "forge-std/Script.sol";
import {Base} from "./Base.s.sol";

import {MultiModelOracle} from "../src/oracle/MultiModelOracle.sol";
import {IMultiModelOracle} from "../src/interfaces/IMultiModelOracle.sol";
import {IMarket} from "../src/interfaces/IMarket.sol";

/// @title FinalizeResolution
/// @notice Finalize resolution for a market after challenge window
/// @dev Run with: MARKET_ADDRESS=0x... forge script script/FinalizeResolution.s.sol
contract FinalizeResolution is Base {
    function run() external {
        loadConfig();
        loadDeployedAddresses();

        // Load market address from environment
        address marketAddress = vm.envAddress("MARKET_ADDRESS");

        IMarket market = IMarket(marketAddress);
        MultiModelOracle oracle = MultiModelOracle(multiModelOracleAddress);
        IMultiModelOracle.ResolutionInfo memory info = oracle.getResolutionInfo(marketAddress);

        logHeader("Finalize Resolution");
        console.log("Oracle: %s", multiModelOracleAddress);
        console.log("Market: %s", marketAddress);
        console.log("");

        // Log current state
        console.log("Resolution State: %s", _stateToString(info.state));
        console.log("Consensus Value: %s", uint256(info.consensusValue));
        console.log("Submission Count: %s", info.submissionCount);
        console.log("Consensus Reached At: %s", info.consensusReachedAt);
        console.log("");

        // Check prerequisites
        if (info.state != IMultiModelOracle.ResolutionState.Consensus) {
            console.log("ERROR: Resolution not in Consensus state!");
            console.log("Current state must be Consensus (2) to finalize.");
            return;
        }

        uint256 challengeWindow = oracle.challengeWindow();
        uint256 challengeEnds = info.consensusReachedAt + challengeWindow;

        if (block.timestamp <= challengeEnds) {
            console.log("ERROR: Challenge window still active!");
            console.log("Challenge ends at: %s", challengeEnds);
            console.log("Wait %s more seconds", challengeEnds - block.timestamp);
            return;
        }

        vm.startBroadcast(deployerPrivateKey);

        oracle.finalizeResolution(marketAddress);

        vm.stopBroadcast();

        console.log("Resolution finalized successfully!");
        console.log("Market settled with value: %s", uint256(info.consensusValue));

        // Verify market is settled
        if (market.isSettled()) {
            console.log("Market is now settled.");
            console.log("Final Value: %s", uint256(market.getFinalValue()));
        }
    }

    function _stateToString(IMultiModelOracle.ResolutionState state) internal pure returns (string memory) {
        if (state == IMultiModelOracle.ResolutionState.None) return "None (0)";
        if (state == IMultiModelOracle.ResolutionState.Pending) return "Pending (1)";
        if (state == IMultiModelOracle.ResolutionState.Consensus) return "Consensus (2)";
        if (state == IMultiModelOracle.ResolutionState.Challenged) return "Challenged (3)";
        if (state == IMultiModelOracle.ResolutionState.Finalized) return "Finalized (4)";
        return "Unknown";
    }
}
