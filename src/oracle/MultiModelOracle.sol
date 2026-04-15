// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Ownable2Step, Ownable} from "@openzeppelin/access/Ownable2Step.sol";
import {ReentrancyGuard} from "@openzeppelin/utils/ReentrancyGuard.sol";

import {IMultiModelOracle} from "../interfaces/IMultiModelOracle.sol";
import {IMarket} from "../interfaces/IMarket.sol";
import {Errors} from "../libraries/Errors.sol";

/// @title MultiModelOracle
/// @notice Multi-model AI oracle with consensus mechanism for market resolution
/// @dev Supports multiple AI nodes with different LLMs reaching consensus
contract MultiModelOracle is IMultiModelOracle, Ownable2Step, ReentrancyGuard {
    // ============ Storage ============

    /// @notice Array of all registered nodes
    OracleNode[] private _nodes;

    /// @notice Mapping from node address to index+1 (0 means not registered)
    mapping(address => uint256) private _nodeIndex;

    /// @notice Resolution data for each market
    mapping(address => Resolution) private _resolutions;

    // ============ Configuration ============

    /// @inheritdoc IMultiModelOracle
    uint256 public override requiredSubmissions = 3;

    /// @inheritdoc IMultiModelOracle
    uint256 public override submissionWindow = 1 hours;

    /// @inheritdoc IMultiModelOracle
    uint256 public override challengeWindow = 24 hours;

    /// @inheritdoc IMultiModelOracle
    uint256 public override challengeBondAmount = 0.1 ether;

    /// @inheritdoc IMultiModelOracle
    uint256 public override numericDeviationThreshold = 2e16; // 2%

    /// @inheritdoc IMultiModelOracle
    address public override humanMultisig;

    // ============ Internal Structs ============

    /// @dev Full resolution data including mapping
    struct Resolution {
        ResolutionState state;
        uint256 requestedAt;
        uint256 consensusReachedAt;
        int256 consensusValue;
        uint256 submissionCount;
        uint256 challengeBond;
        address challenger;
        string challengeReason;
        mapping(address => NodeSubmission) submissions;
    }

    // ============ Modifiers ============

    /// @notice Restricts to active oracle nodes
    modifier onlyNode() {
        if (_nodeIndex[msg.sender] == 0) revert Errors.NodeNotRegistered();
        if (!_nodes[_nodeIndex[msg.sender] - 1].isActive) revert Errors.NodeNotActive();
        _;
    }

    /// @notice Restricts to human multisig
    modifier onlyMultisig() {
        if (msg.sender != humanMultisig) revert Errors.OnlyMultisig();
        _;
    }

    // ============ Constructor ============

    /// @notice Deploy the multi-model oracle
    /// @param _owner Initial owner address
    /// @param _multisig Human multisig address for dispute resolution
    constructor(address _owner, address _multisig) Ownable(_owner) {
        if (_multisig == address(0)) revert Errors.ZeroAddress();
        humanMultisig = _multisig;
    }

    // ============ Node Management ============

    /// @inheritdoc IMultiModelOracle
    function registerNode(address nodeAddress, string calldata modelName) external onlyOwner {
        if (nodeAddress == address(0)) revert Errors.ZeroAddress();
        if (_nodeIndex[nodeAddress] != 0) revert Errors.NodeAlreadyRegistered();

        _nodes.push(OracleNode({
            nodeAddress: nodeAddress,
            modelName: modelName,
            isActive: true,
            successCount: 0,
            failureCount: 0
        }));
        _nodeIndex[nodeAddress] = _nodes.length; // 1-indexed

        emit NodeRegistered(nodeAddress, modelName);
    }

    /// @inheritdoc IMultiModelOracle
    function deactivateNode(address nodeAddress) external onlyOwner {
        if (_nodeIndex[nodeAddress] == 0) revert Errors.NodeNotRegistered();

        _nodes[_nodeIndex[nodeAddress] - 1].isActive = false;

        emit NodeDeactivated(nodeAddress);
    }

    /// @inheritdoc IMultiModelOracle
    function reactivateNode(address nodeAddress) external onlyOwner {
        if (_nodeIndex[nodeAddress] == 0) revert Errors.NodeNotRegistered();

        _nodes[_nodeIndex[nodeAddress] - 1].isActive = true;

        emit NodeReactivated(nodeAddress);
    }

    /// @inheritdoc IMultiModelOracle
    function getNode(address nodeAddress) external view returns (OracleNode memory) {
        if (_nodeIndex[nodeAddress] == 0) revert Errors.NodeNotRegistered();
        return _nodes[_nodeIndex[nodeAddress] - 1];
    }

    /// @inheritdoc IMultiModelOracle
    function getNodeCount() external view returns (uint256) {
        return _nodes.length;
    }

    /// @inheritdoc IMultiModelOracle
    function getActiveNodeCount() external view returns (uint256 count) {
        for (uint256 i = 0; i < _nodes.length; i++) {
            if (_nodes[i].isActive) count++;
        }
    }

    /// @inheritdoc IMultiModelOracle
    function isActiveNode(address nodeAddress) external view returns (bool) {
        if (_nodeIndex[nodeAddress] == 0) return false;
        return _nodes[_nodeIndex[nodeAddress] - 1].isActive;
    }

    // ============ Resolution Flow ============

    /// @inheritdoc IMultiModelOracle
    function requestResolution(address market) external returns (bytes32 requestId) {
        IMarket m = IMarket(market);

        // Validate market state
        if (block.timestamp < m.resolutionTime()) revert Errors.ResolutionTimeNotReached();
        if (m.isSettled()) revert Errors.MarketAlreadySettled();

        Resolution storage res = _resolutions[market];
        if (res.state != ResolutionState.None) revert Errors.ResolutionAlreadyRequested();

        // Initialize resolution
        res.state = ResolutionState.Pending;
        res.requestedAt = block.timestamp;

        requestId = keccak256(abi.encodePacked(market, block.timestamp));

        emit ResolutionRequested(market);
    }

    /// @inheritdoc IMultiModelOracle
    function submitResolution(
        address market,
        int256 value,
        bytes32 evidenceHash
    ) external onlyNode nonReentrant {
        Resolution storage res = _resolutions[market];

        if (res.state != ResolutionState.Pending) revert Errors.NotPendingState();
        if (res.submissions[msg.sender].submitted) revert Errors.AlreadySubmitted();
        if (block.timestamp > res.requestedAt + submissionWindow) revert Errors.SubmissionWindowClosed();

        // Store submission
        res.submissions[msg.sender] = NodeSubmission({
            value: value,
            evidenceHash: evidenceHash,
            submittedAt: block.timestamp,
            submitted: true
        });
        res.submissionCount++;

        emit NodeSubmitted(market, msg.sender, value, evidenceHash);

        // Check if we have enough submissions for consensus
        if (res.submissionCount >= requiredSubmissions) {
            _calculateConsensus(market);
        }
    }

    /// @notice Calculate consensus from node submissions using median
    /// @dev Sigma Protocol uses continuous distributions, so all markets use median consensus
    /// @param market Market address
    function _calculateConsensus(address market) internal {
        Resolution storage res = _resolutions[market];

        // Collect all submitted values
        int256[] memory values = new int256[](res.submissionCount);
        uint256 idx = 0;

        for (uint256 i = 0; i < _nodes.length; i++) {
            if (res.submissions[_nodes[i].nodeAddress].submitted) {
                values[idx] = res.submissions[_nodes[i].nodeAddress].value;
                idx++;
            }
        }

        // Sort values for median calculation
        _sortArray(values);

        // Use median as consensus value
        int256 consensusValue = values[values.length / 2];

        // Calculate max deviation from median
        uint256 maxDeviation = 0;
        for (uint256 i = 0; i < values.length; i++) {
            uint256 deviation = _absoluteDifference(values[i], consensusValue);
            if (deviation > maxDeviation) maxDeviation = deviation;
        }

        // Check if deviation exceeds threshold (auto-flag for human review)
        // Only check if consensusValue is non-zero to avoid division issues
        if (consensusValue != 0) {
            uint256 absConsensus = consensusValue > 0 ? uint256(consensusValue) : uint256(-consensusValue);
            if (maxDeviation > (absConsensus * numericDeviationThreshold) / 1e18) {
                res.state = ResolutionState.Challenged;
                emit DisagreementDetected(market, consensusValue, maxDeviation);
                return;
            }
        }

        res.consensusValue = consensusValue;
        res.consensusReachedAt = block.timestamp;
        res.state = ResolutionState.Consensus;

        emit ConsensusReached(market, consensusValue, res.submissionCount);
    }

    /// @inheritdoc IMultiModelOracle
    function finalizeResolution(address market) external nonReentrant {
        Resolution storage res = _resolutions[market];

        if (res.state != ResolutionState.Consensus) revert Errors.NotConsensusState();
        if (block.timestamp <= res.consensusReachedAt + challengeWindow) revert Errors.ChallengeWindowActive();

        res.state = ResolutionState.Finalized;

        // Settle the market
        IMarket(market).settle(res.consensusValue);

        // Update node success counts
        for (uint256 i = 0; i < _nodes.length; i++) {
            if (res.submissions[_nodes[i].nodeAddress].submitted) {
                _nodes[i].successCount++;
            }
        }

        emit ResolutionFinalized(market, res.consensusValue);
    }

    // ============ Challenge Mechanism ============

    /// @inheritdoc IMultiModelOracle
    function challengeResolution(address market, string calldata reason) external payable nonReentrant {
        Resolution storage res = _resolutions[market];

        if (res.state != ResolutionState.Consensus) revert Errors.NotConsensusState();
        if (block.timestamp > res.consensusReachedAt + challengeWindow) revert Errors.ChallengeWindowClosed();
        if (msg.value < challengeBondAmount) revert Errors.InsufficientChallengeBond(challengeBondAmount, msg.value);

        res.state = ResolutionState.Challenged;
        res.challengeBond = msg.value;
        res.challenger = msg.sender;
        res.challengeReason = reason;

        emit ResolutionChallenged(market, msg.sender, reason);
    }

    /// @inheritdoc IMultiModelOracle
    function resolveChallenge(
        address market,
        int256 correctValue,
        bool challengerWins
    ) external onlyMultisig nonReentrant {
        Resolution storage res = _resolutions[market];

        if (res.state != ResolutionState.Challenged) revert Errors.NotChallengedState();

        res.consensusValue = correctValue;
        res.state = ResolutionState.Finalized;

        // Settle the market
        IMarket(market).settle(correctValue);

        // Handle challenge bond
        if (challengerWins && res.challenger != address(0) && res.challengeBond > 0) {
            // Return bond to challenger
            (bool success,) = payable(res.challenger).call{value: res.challengeBond}("");
            if (!success) revert Errors.TransferFailed();
        }
        // If challenger loses, bond stays in contract (can be withdrawn by owner)

        // Update node stats based on who was correct
        for (uint256 i = 0; i < _nodes.length; i++) {
            if (res.submissions[_nodes[i].nodeAddress].submitted) {
                int256 nodeValue = res.submissions[_nodes[i].nodeAddress].value;
                // Consider node correct if within 1% of correct value
                if (_absoluteDifference(nodeValue, correctValue) <= uint256(correctValue > 0 ? correctValue : -correctValue) / 100) {
                    _nodes[i].successCount++;
                } else {
                    _nodes[i].failureCount++;
                }
            }
        }

        emit ChallengeResolved(market, correctValue, challengerWins);
        emit ResolutionFinalized(market, correctValue);
    }

    /// @inheritdoc IMultiModelOracle
    function emergencyPause(address market) external onlyMultisig {
        Resolution storage res = _resolutions[market];

        // Can pause from Pending or Consensus state
        if (res.state != ResolutionState.Pending && res.state != ResolutionState.Consensus) {
            revert Errors.NotPendingState();
        }

        res.state = ResolutionState.Challenged; // Forces human review
    }

    // ============ View Functions ============

    /// @inheritdoc IMultiModelOracle
    function getResolutionInfo(address market) external view returns (ResolutionInfo memory info) {
        Resolution storage res = _resolutions[market];
        return ResolutionInfo({
            state: res.state,
            requestedAt: res.requestedAt,
            consensusReachedAt: res.consensusReachedAt,
            consensusValue: res.consensusValue,
            submissionCount: res.submissionCount,
            challengeBond: res.challengeBond,
            challenger: res.challenger
        });
    }

    /// @inheritdoc IMultiModelOracle
    function getNodeSubmission(
        address market,
        address node
    ) external view returns (NodeSubmission memory) {
        return _resolutions[market].submissions[node];
    }

    /// @inheritdoc IMultiModelOracle
    function getAllSubmissions(
        address market
    ) external view returns (int256[] memory values, address[] memory nodes) {
        Resolution storage res = _resolutions[market];

        // Count submissions
        uint256 count = 0;
        for (uint256 i = 0; i < _nodes.length; i++) {
            if (res.submissions[_nodes[i].nodeAddress].submitted) count++;
        }

        values = new int256[](count);
        nodes = new address[](count);

        uint256 idx = 0;
        for (uint256 i = 0; i < _nodes.length; i++) {
            if (res.submissions[_nodes[i].nodeAddress].submitted) {
                values[idx] = res.submissions[_nodes[i].nodeAddress].value;
                nodes[idx] = _nodes[i].nodeAddress;
                idx++;
            }
        }
    }

    // ============ Admin Functions ============

    /// @notice Update required submissions for consensus
    /// @param count New required count
    function setRequiredSubmissions(uint256 count) external onlyOwner {
        requiredSubmissions = count;
    }

    /// @notice Update submission window
    /// @param duration New duration in seconds
    function setSubmissionWindow(uint256 duration) external onlyOwner {
        submissionWindow = duration;
    }

    /// @notice Update challenge window
    /// @param duration New duration in seconds
    function setChallengeWindow(uint256 duration) external onlyOwner {
        challengeWindow = duration;
    }

    /// @notice Update challenge bond amount
    /// @param amount New bond amount in wei
    function setChallengeBondAmount(uint256 amount) external onlyOwner {
        challengeBondAmount = amount;
    }

    /// @notice Update numeric deviation threshold
    /// @param threshold New threshold (18-decimal percentage)
    function setNumericDeviationThreshold(uint256 threshold) external onlyOwner {
        numericDeviationThreshold = threshold;
    }

    /// @notice Update human multisig address
    /// @param newMultisig New multisig address
    function setHumanMultisig(address newMultisig) external onlyOwner {
        if (newMultisig == address(0)) revert Errors.ZeroAddress();
        humanMultisig = newMultisig;
    }

    /// @notice Withdraw accumulated challenge bonds (from lost challenges)
    /// @param to Recipient address
    /// @param amount Amount to withdraw
    function withdrawBonds(address to, uint256 amount) external onlyOwner {
        if (to == address(0)) revert Errors.ZeroAddress();
        (bool success,) = payable(to).call{value: amount}("");
        if (!success) revert Errors.TransferFailed();
    }

    // ============ Internal Helpers ============

    /// @notice Sort an array of int256 values (bubble sort for small arrays)
    /// @param arr Array to sort in place
    function _sortArray(int256[] memory arr) internal pure {
        for (uint256 i = 0; i < arr.length; i++) {
            for (uint256 j = i + 1; j < arr.length; j++) {
                if (arr[i] > arr[j]) {
                    (arr[i], arr[j]) = (arr[j], arr[i]);
                }
            }
        }
    }

    /// @notice Calculate absolute difference between two int256 values
    /// @param a First value
    /// @param b Second value
    /// @return Absolute difference as uint256
    function _absoluteDifference(int256 a, int256 b) internal pure returns (uint256) {
        if (a > b) return uint256(a - b);
        return uint256(b - a);
    }
}
