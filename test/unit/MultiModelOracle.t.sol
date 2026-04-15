// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test, console2} from "forge-std/Test.sol";

import {MultiModelOracle} from "../../src/oracle/MultiModelOracle.sol";
import {IMultiModelOracle} from "../../src/interfaces/IMultiModelOracle.sol";
import {Market} from "../../src/core/Market.sol";
import {MarketDeployer} from "../../src/core/MarketDeployer.sol";
import {MarketFactory} from "../../src/core/MarketFactory.sol";
import {MarketPosition} from "../../src/core/MarketPosition.sol";
import {SimpleOracle} from "../../src/oracle/SimpleOracle.sol";
import {Treasury} from "../../src/treasury/Treasury.sol";
import {IMarket} from "../../src/interfaces/IMarket.sol";
import {Errors} from "../../src/libraries/Errors.sol";
import {BaseTest, MockERC20} from "../BaseTest.sol";

/// @title MultiModelOracleTest
/// @notice Unit tests for the MultiModelOracle contract
contract MultiModelOracleTest is BaseTest {
    MultiModelOracle public multiOracle;
    MarketFactory public factory;
    Treasury public treasuryContract;
    Market public market;

    address public multisig;
    address public node1;
    address public node2;
    address public node3;

    function setUp() public override {
        super.setUp();

        // Create additional addresses
        multisig = makeAddr("multisig");
        node1 = makeAddr("node1");
        node2 = makeAddr("node2");
        node3 = makeAddr("node3");

        // Deploy oracle
        multiOracle = new MultiModelOracle(owner, multisig);

        // Deploy treasury, deployer and factory
        treasuryContract = new Treasury(owner, 8000);
        MarketDeployer deployer = new MarketDeployer();
        factory = new MarketFactory(owner, address(treasuryContract), address(deployer), 30);

        vm.startPrank(owner);
        factory.whitelistCollateral(address(usdc), true);
        factory.setPermissionless(true);
        vm.stopPrank();

        // Create a market for testing
        _createTestMarket();

        // Register nodes
        vm.startPrank(owner);
        multiOracle.registerNode(node1, "claude");
        multiOracle.registerNode(node2, "gpt4");
        multiOracle.registerNode(node3, "grok");
        vm.stopPrank();
    }

    function _createTestMarket() internal {
        IMarket.MarketParams memory params = IMarket.MarketParams({
            question: "Test market",
            startTime: block.timestamp,
            resolutionTime: block.timestamp + 30 days,
            outcomeLowerBound: 0,
            outcomeUpperBound: 10000e18,
            collateralToken: address(usdc),
            oracle: address(multiOracle),
            tradingFeeBps: 30
        });

        vm.startPrank(alice);
        usdc.approve(address(factory), 10000e18);
        (address marketAddr,) = factory.createMarket(params, 5000e18, 1000e18, 1e18, 10000e18);
        vm.stopPrank();

        market = Market(marketAddr);
    }

    // ============ Node Management Tests ============

    function test_RegisterNode_Success() public {
        address newNode = makeAddr("newNode");

        vm.prank(owner);
        multiOracle.registerNode(newNode, "gemini");

        IMultiModelOracle.OracleNode memory node = multiOracle.getNode(newNode);
        assertEq(node.nodeAddress, newNode);
        assertEq(node.modelName, "gemini");
        assertTrue(node.isActive);
        assertEq(node.successCount, 0);
        assertEq(node.failureCount, 0);
    }

    function test_RegisterNode_RevertIfNotOwner() public {
        address newNode = makeAddr("newNode");

        vm.prank(alice);
        vm.expectRevert();
        multiOracle.registerNode(newNode, "gemini");
    }

    function test_RegisterNode_RevertIfAlreadyRegistered() public {
        vm.prank(owner);
        vm.expectRevert(Errors.NodeAlreadyRegistered.selector);
        multiOracle.registerNode(node1, "claude2");
    }

    function test_RegisterNode_RevertIfZeroAddress() public {
        vm.prank(owner);
        vm.expectRevert(Errors.ZeroAddress.selector);
        multiOracle.registerNode(address(0), "test");
    }

    function test_DeactivateNode_Success() public {
        vm.prank(owner);
        multiOracle.deactivateNode(node1);

        IMultiModelOracle.OracleNode memory node = multiOracle.getNode(node1);
        assertFalse(node.isActive);
    }

    function test_ReactivateNode_Success() public {
        vm.prank(owner);
        multiOracle.deactivateNode(node1);

        vm.prank(owner);
        multiOracle.reactivateNode(node1);

        IMultiModelOracle.OracleNode memory node = multiOracle.getNode(node1);
        assertTrue(node.isActive);
    }

    function test_GetNodeCount() public view {
        assertEq(multiOracle.getNodeCount(), 3);
    }

    function test_GetActiveNodeCount() public {
        assertEq(multiOracle.getActiveNodeCount(), 3);

        vm.prank(owner);
        multiOracle.deactivateNode(node1);

        assertEq(multiOracle.getActiveNodeCount(), 2);
    }

    function test_IsActiveNode() public view {
        assertTrue(multiOracle.isActiveNode(node1));
        assertFalse(multiOracle.isActiveNode(alice));
    }

    // ============ Resolution Request Tests ============

    function test_RequestResolution_Success() public {
        // Fast forward past resolution time
        vm.warp(block.timestamp + 31 days);

        bytes32 requestId = multiOracle.requestResolution(address(market));
        assertTrue(requestId != bytes32(0));

        IMultiModelOracle.ResolutionInfo memory info = multiOracle.getResolutionInfo(address(market));
        assertEq(uint256(info.state), uint256(IMultiModelOracle.ResolutionState.Pending));
    }

    function test_RequestResolution_RevertIfTooEarly() public {
        vm.expectRevert(Errors.ResolutionTimeNotReached.selector);
        multiOracle.requestResolution(address(market));
    }

    function test_RequestResolution_RevertIfAlreadyRequested() public {
        vm.warp(block.timestamp + 31 days);

        multiOracle.requestResolution(address(market));

        vm.expectRevert(Errors.ResolutionAlreadyRequested.selector);
        multiOracle.requestResolution(address(market));
    }

    // ============ Resolution Submission Tests ============

    function test_SubmitResolution_Success() public {
        vm.warp(block.timestamp + 31 days);
        multiOracle.requestResolution(address(market));

        bytes32 evidenceHash = keccak256("evidence1");

        vm.prank(node1);
        multiOracle.submitResolution(address(market), 3500e18, evidenceHash);

        IMultiModelOracle.NodeSubmission memory sub = multiOracle.getNodeSubmission(address(market), node1);
        assertEq(sub.value, 3500e18);
        assertEq(sub.evidenceHash, evidenceHash);
        assertTrue(sub.submitted);
    }

    function test_SubmitResolution_RevertIfNotNode() public {
        vm.warp(block.timestamp + 31 days);
        multiOracle.requestResolution(address(market));

        vm.prank(alice);
        vm.expectRevert(Errors.NodeNotRegistered.selector);
        multiOracle.submitResolution(address(market), 3500e18, bytes32(0));
    }

    function test_SubmitResolution_RevertIfNodeDeactivated() public {
        vm.warp(block.timestamp + 31 days);
        multiOracle.requestResolution(address(market));

        vm.prank(owner);
        multiOracle.deactivateNode(node1);

        vm.prank(node1);
        vm.expectRevert(Errors.NodeNotActive.selector);
        multiOracle.submitResolution(address(market), 3500e18, bytes32(0));
    }

    function test_SubmitResolution_RevertIfAlreadySubmitted() public {
        vm.warp(block.timestamp + 31 days);
        multiOracle.requestResolution(address(market));

        vm.prank(node1);
        multiOracle.submitResolution(address(market), 3500e18, bytes32(0));

        vm.prank(node1);
        vm.expectRevert(Errors.AlreadySubmitted.selector);
        multiOracle.submitResolution(address(market), 3600e18, bytes32(0));
    }

    function test_SubmitResolution_RevertIfWindowClosed() public {
        vm.warp(block.timestamp + 31 days);
        multiOracle.requestResolution(address(market));

        // Fast forward past submission window
        vm.warp(block.timestamp + 2 hours);

        vm.prank(node1);
        vm.expectRevert(Errors.SubmissionWindowClosed.selector);
        multiOracle.submitResolution(address(market), 3500e18, bytes32(0));
    }

    // ============ Consensus Tests ============

    function test_ConsensusNumeric_MedianCalculation() public {
        vm.warp(block.timestamp + 31 days);
        multiOracle.requestResolution(address(market));

        // Submit values within 2% deviation - median should be 3500e18
        // Max allowed deviation: 3500 * 2% = 70, so range is 3430-3570
        vm.prank(node1);
        multiOracle.submitResolution(address(market), 3480e18, bytes32(0));

        vm.prank(node2);
        multiOracle.submitResolution(address(market), 3500e18, bytes32(0));

        vm.prank(node3);
        multiOracle.submitResolution(address(market), 3520e18, bytes32(0));

        IMultiModelOracle.ResolutionInfo memory info = multiOracle.getResolutionInfo(address(market));
        assertEq(uint256(info.state), uint256(IMultiModelOracle.ResolutionState.Consensus));
        assertEq(info.consensusValue, 3500e18); // Median
    }

    function test_ConsensusNumeric_DisagreementAutoFlags() public {
        vm.warp(block.timestamp + 31 days);
        multiOracle.requestResolution(address(market));

        // Submit values with high deviation (>2%)
        vm.prank(node1);
        multiOracle.submitResolution(address(market), 3000e18, bytes32(0));

        vm.prank(node2);
        multiOracle.submitResolution(address(market), 3500e18, bytes32(0));

        vm.prank(node3);
        multiOracle.submitResolution(address(market), 4000e18, bytes32(0)); // ~14% deviation

        IMultiModelOracle.ResolutionInfo memory info = multiOracle.getResolutionInfo(address(market));
        assertEq(uint256(info.state), uint256(IMultiModelOracle.ResolutionState.Challenged));
    }

    function test_ConsensusNarrowRange_MedianConsensus() public {
        // Create a market with narrow range (still uses median consensus)
        IMarket.MarketParams memory params = IMarket.MarketParams({
            question: "Narrow range test",
            startTime: block.timestamp,
            resolutionTime: block.timestamp + 30 days,
            outcomeLowerBound: 0,
            outcomeUpperBound: 100e18,
            collateralToken: address(usdc),
            oracle: address(multiOracle),
            tradingFeeBps: 30
        });

        vm.startPrank(alice);
        usdc.approve(address(factory), 10000e18);
        (address narrowMarketAddr,) = factory.createMarket(params, 50e18, 10e18, 1e18, 10000e18);
        vm.stopPrank();

        vm.warp(block.timestamp + 31 days);
        multiOracle.requestResolution(narrowMarketAddr);

        // Submit values within 2% deviation of each other
        vm.prank(node1);
        multiOracle.submitResolution(narrowMarketAddr, 50e18, bytes32(0));

        vm.prank(node2);
        multiOracle.submitResolution(narrowMarketAddr, 505e17, bytes32(0)); // 50.5

        vm.prank(node3);
        multiOracle.submitResolution(narrowMarketAddr, 495e17, bytes32(0)); // 49.5

        // Sorted: [49.5e18, 50e18, 50.5e18] -> median is 50e18
        // Max deviation is 0.5e18 which is 1% of median -> within 2% threshold
        IMultiModelOracle.ResolutionInfo memory info = multiOracle.getResolutionInfo(narrowMarketAddr);
        assertEq(uint256(info.state), uint256(IMultiModelOracle.ResolutionState.Consensus));
        assertEq(info.consensusValue, 50e18); // Median value
    }

    function test_ConsensusExtremeDeviation_FlagsForReview() public {
        // Create a market to test extreme deviation detection
        IMarket.MarketParams memory params = IMarket.MarketParams({
            question: "Deviation test",
            startTime: block.timestamp,
            resolutionTime: block.timestamp + 30 days,
            outcomeLowerBound: 0,
            outcomeUpperBound: 100e18,
            collateralToken: address(usdc),
            oracle: address(multiOracle),
            tradingFeeBps: 30
        });

        vm.startPrank(alice);
        usdc.approve(address(factory), 10000e18);
        (address deviationMarketAddr,) = factory.createMarket(params, 50e18, 10e18, 1e18, 10000e18);
        vm.stopPrank();

        // Add a 4th node
        address node4 = makeAddr("node4");
        vm.prank(owner);
        multiOracle.registerNode(node4, "gemini");

        // Set required submissions to 4
        vm.prank(owner);
        multiOracle.setRequiredSubmissions(4);

        vm.warp(block.timestamp + 31 days);
        multiOracle.requestResolution(deviationMarketAddr);

        // Extreme deviation - nodes wildly disagree
        vm.prank(node1);
        multiOracle.submitResolution(deviationMarketAddr, 10e18, bytes32(0));

        vm.prank(node2);
        multiOracle.submitResolution(deviationMarketAddr, 50e18, bytes32(0));

        vm.prank(node3);
        multiOracle.submitResolution(deviationMarketAddr, 50e18, bytes32(0));

        vm.prank(node4);
        multiOracle.submitResolution(deviationMarketAddr, 90e18, bytes32(0));

        // Sorted: [10e18, 50e18, 50e18, 90e18] -> median is 50e18
        // Max deviation is 40e18 which is 80% of median -> exceeds 2% threshold
        IMultiModelOracle.ResolutionInfo memory info = multiOracle.getResolutionInfo(deviationMarketAddr);
        assertEq(uint256(info.state), uint256(IMultiModelOracle.ResolutionState.Challenged));
    }

    // ============ Finalization Tests ============

    function test_FinalizeResolution_Success() public {
        vm.warp(block.timestamp + 31 days);
        multiOracle.requestResolution(address(market));

        // All nodes agree
        vm.prank(node1);
        multiOracle.submitResolution(address(market), 3500e18, bytes32(0));
        vm.prank(node2);
        multiOracle.submitResolution(address(market), 3500e18, bytes32(0));
        vm.prank(node3);
        multiOracle.submitResolution(address(market), 3500e18, bytes32(0));

        // Fast forward past challenge window
        vm.warp(block.timestamp + 25 hours);

        multiOracle.finalizeResolution(address(market));

        IMultiModelOracle.ResolutionInfo memory info = multiOracle.getResolutionInfo(address(market));
        assertEq(uint256(info.state), uint256(IMultiModelOracle.ResolutionState.Finalized));

        // Market should be settled
        assertTrue(market.settled());
        assertEq(market.finalValue(), 3500e18);
    }

    function test_FinalizeResolution_RevertIfChallengeWindowActive() public {
        vm.warp(block.timestamp + 31 days);
        multiOracle.requestResolution(address(market));

        vm.prank(node1);
        multiOracle.submitResolution(address(market), 3500e18, bytes32(0));
        vm.prank(node2);
        multiOracle.submitResolution(address(market), 3500e18, bytes32(0));
        vm.prank(node3);
        multiOracle.submitResolution(address(market), 3500e18, bytes32(0));

        // Try to finalize before challenge window ends
        vm.expectRevert(Errors.ChallengeWindowActive.selector);
        multiOracle.finalizeResolution(address(market));
    }

    // ============ Challenge Tests ============

    function test_ChallengeResolution_Success() public {
        vm.warp(block.timestamp + 31 days);
        multiOracle.requestResolution(address(market));

        vm.prank(node1);
        multiOracle.submitResolution(address(market), 3500e18, bytes32(0));
        vm.prank(node2);
        multiOracle.submitResolution(address(market), 3500e18, bytes32(0));
        vm.prank(node3);
        multiOracle.submitResolution(address(market), 3500e18, bytes32(0));

        // Challenge with bond
        vm.deal(bob, 1 ether);
        vm.prank(bob);
        multiOracle.challengeResolution{value: 0.1 ether}(address(market), "I think this is wrong");

        IMultiModelOracle.ResolutionInfo memory info = multiOracle.getResolutionInfo(address(market));
        assertEq(uint256(info.state), uint256(IMultiModelOracle.ResolutionState.Challenged));
        assertEq(info.challenger, bob);
        assertEq(info.challengeBond, 0.1 ether);
    }

    function test_ChallengeResolution_RevertIfInsufficientBond() public {
        vm.warp(block.timestamp + 31 days);
        multiOracle.requestResolution(address(market));

        vm.prank(node1);
        multiOracle.submitResolution(address(market), 3500e18, bytes32(0));
        vm.prank(node2);
        multiOracle.submitResolution(address(market), 3500e18, bytes32(0));
        vm.prank(node3);
        multiOracle.submitResolution(address(market), 3500e18, bytes32(0));

        vm.deal(bob, 1 ether);
        vm.prank(bob);
        vm.expectRevert(abi.encodeWithSelector(Errors.InsufficientChallengeBond.selector, 0.1 ether, 0.05 ether));
        multiOracle.challengeResolution{value: 0.05 ether}(address(market), "Wrong");
    }

    function test_ChallengeResolution_RevertIfWindowClosed() public {
        vm.warp(block.timestamp + 31 days);
        multiOracle.requestResolution(address(market));

        vm.prank(node1);
        multiOracle.submitResolution(address(market), 3500e18, bytes32(0));
        vm.prank(node2);
        multiOracle.submitResolution(address(market), 3500e18, bytes32(0));
        vm.prank(node3);
        multiOracle.submitResolution(address(market), 3500e18, bytes32(0));

        // Fast forward past challenge window
        vm.warp(block.timestamp + 25 hours);

        vm.deal(bob, 1 ether);
        vm.prank(bob);
        vm.expectRevert(Errors.ChallengeWindowClosed.selector);
        multiOracle.challengeResolution{value: 0.1 ether}(address(market), "Too late");
    }

    // ============ Multisig Resolution Tests ============

    function test_ResolveChallenge_ChallengerWins() public {
        vm.warp(block.timestamp + 31 days);
        multiOracle.requestResolution(address(market));

        vm.prank(node1);
        multiOracle.submitResolution(address(market), 3500e18, bytes32(0));
        vm.prank(node2);
        multiOracle.submitResolution(address(market), 3500e18, bytes32(0));
        vm.prank(node3);
        multiOracle.submitResolution(address(market), 3500e18, bytes32(0));

        // Bob challenges
        vm.deal(bob, 1 ether);
        vm.prank(bob);
        multiOracle.challengeResolution{value: 0.1 ether}(address(market), "Wrong value");

        uint256 bobBalanceBefore = bob.balance;

        // Multisig resolves in challenger's favor
        vm.prank(multisig);
        multiOracle.resolveChallenge(address(market), 4000e18, true);

        // Bob should get bond back
        assertEq(bob.balance, bobBalanceBefore + 0.1 ether);

        // Market should be settled with correct value
        assertTrue(market.settled());
        assertEq(market.finalValue(), 4000e18);
    }

    function test_ResolveChallenge_ChallengerLoses() public {
        vm.warp(block.timestamp + 31 days);
        multiOracle.requestResolution(address(market));

        vm.prank(node1);
        multiOracle.submitResolution(address(market), 3500e18, bytes32(0));
        vm.prank(node2);
        multiOracle.submitResolution(address(market), 3500e18, bytes32(0));
        vm.prank(node3);
        multiOracle.submitResolution(address(market), 3500e18, bytes32(0));

        vm.deal(bob, 1 ether);
        vm.prank(bob);
        multiOracle.challengeResolution{value: 0.1 ether}(address(market), "Wrong value");

        uint256 bobBalanceBefore = bob.balance;

        // Multisig resolves against challenger
        vm.prank(multisig);
        multiOracle.resolveChallenge(address(market), 3500e18, false);

        // Bob should NOT get bond back
        assertEq(bob.balance, bobBalanceBefore);

        // Market settled with original consensus
        assertEq(market.finalValue(), 3500e18);
    }

    function test_ResolveChallenge_RevertIfNotMultisig() public {
        vm.warp(block.timestamp + 31 days);
        multiOracle.requestResolution(address(market));

        vm.prank(node1);
        multiOracle.submitResolution(address(market), 3500e18, bytes32(0));
        vm.prank(node2);
        multiOracle.submitResolution(address(market), 3500e18, bytes32(0));
        vm.prank(node3);
        multiOracle.submitResolution(address(market), 3500e18, bytes32(0));

        vm.deal(bob, 1 ether);
        vm.prank(bob);
        multiOracle.challengeResolution{value: 0.1 ether}(address(market), "Wrong");

        vm.prank(alice);
        vm.expectRevert(Errors.OnlyMultisig.selector);
        multiOracle.resolveChallenge(address(market), 4000e18, true);
    }

    // ============ Emergency Pause Tests ============

    function test_EmergencyPause_Success() public {
        vm.warp(block.timestamp + 31 days);
        multiOracle.requestResolution(address(market));

        vm.prank(multisig);
        multiOracle.emergencyPause(address(market));

        IMultiModelOracle.ResolutionInfo memory info = multiOracle.getResolutionInfo(address(market));
        assertEq(uint256(info.state), uint256(IMultiModelOracle.ResolutionState.Challenged));
    }

    function test_EmergencyPause_RevertIfNotMultisig() public {
        vm.warp(block.timestamp + 31 days);
        multiOracle.requestResolution(address(market));

        vm.prank(alice);
        vm.expectRevert(Errors.OnlyMultisig.selector);
        multiOracle.emergencyPause(address(market));
    }

    // ============ Admin Configuration Tests ============

    function test_SetRequiredSubmissions() public {
        vm.prank(owner);
        multiOracle.setRequiredSubmissions(5);
        assertEq(multiOracle.requiredSubmissions(), 5);
    }

    function test_SetSubmissionWindow() public {
        vm.prank(owner);
        multiOracle.setSubmissionWindow(2 hours);
        assertEq(multiOracle.submissionWindow(), 2 hours);
    }

    function test_SetChallengeWindow() public {
        vm.prank(owner);
        multiOracle.setChallengeWindow(48 hours);
        assertEq(multiOracle.challengeWindow(), 48 hours);
    }

    function test_SetChallengeBondAmount() public {
        vm.prank(owner);
        multiOracle.setChallengeBondAmount(0.5 ether);
        assertEq(multiOracle.challengeBondAmount(), 0.5 ether);
    }

    function test_SetHumanMultisig() public {
        address newMultisig = makeAddr("newMultisig");

        vm.prank(owner);
        multiOracle.setHumanMultisig(newMultisig);
        assertEq(multiOracle.humanMultisig(), newMultisig);
    }

    function test_WithdrawBonds() public {
        // Setup: challenge loses, bond stays in contract
        vm.warp(block.timestamp + 31 days);
        multiOracle.requestResolution(address(market));

        vm.prank(node1);
        multiOracle.submitResolution(address(market), 3500e18, bytes32(0));
        vm.prank(node2);
        multiOracle.submitResolution(address(market), 3500e18, bytes32(0));
        vm.prank(node3);
        multiOracle.submitResolution(address(market), 3500e18, bytes32(0));

        vm.deal(bob, 1 ether);
        vm.prank(bob);
        multiOracle.challengeResolution{value: 0.1 ether}(address(market), "Wrong");

        vm.prank(multisig);
        multiOracle.resolveChallenge(address(market), 3500e18, false);

        // Contract should have the bond
        assertEq(address(multiOracle).balance, 0.1 ether);

        // Owner withdraws
        uint256 treasuryBalanceBefore = treasury.balance;
        vm.prank(owner);
        multiOracle.withdrawBonds(treasury, 0.1 ether);

        assertEq(treasury.balance, treasuryBalanceBefore + 0.1 ether);
        assertEq(address(multiOracle).balance, 0);
    }

    // ============ View Function Tests ============

    function test_GetAllSubmissions() public {
        vm.warp(block.timestamp + 31 days);
        multiOracle.requestResolution(address(market));

        vm.prank(node1);
        multiOracle.submitResolution(address(market), 3400e18, bytes32(0));
        vm.prank(node2);
        multiOracle.submitResolution(address(market), 3500e18, bytes32(0));

        (int256[] memory values, address[] memory nodes) = multiOracle.getAllSubmissions(address(market));

        assertEq(values.length, 2);
        assertEq(nodes.length, 2);
    }
}
