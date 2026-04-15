// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// @title IMultiModelOracle
/// @notice Interface for multi-model AI oracle with consensus mechanism
/// @dev Supports multiple AI nodes with different LLMs reaching consensus on market resolutions
interface IMultiModelOracle {
    // ============ Enums ============

    /// @notice Resolution state machine
    enum ResolutionState {
        None,       // No resolution requested
        Pending,    // Waiting for node submissions
        Consensus,  // Consensus reached, in challenge window
        Challenged, // Challenged, needs human review
        Finalized   // Resolution complete
    }

    // Note: Sigma Protocol only supports continuous distribution markets.
    // All resolutions use median-based consensus for numeric values.

    // ============ Structs ============

    /// @notice Oracle node information
    struct OracleNode {
        address nodeAddress;
        string modelName;       // e.g., "claude", "gpt4", "grok"
        bool isActive;
        uint256 successCount;
        uint256 failureCount;
    }

    /// @notice Individual node submission
    struct NodeSubmission {
        int256 value;
        bytes32 evidenceHash;   // Hash of IPFS CID containing reasoning
        uint256 submittedAt;
        bool submitted;
    }

    /// @notice Resolution state (without mapping for interface)
    struct ResolutionInfo {
        ResolutionState state;
        uint256 requestedAt;
        uint256 consensusReachedAt;
        int256 consensusValue;
        uint256 submissionCount;
        uint256 challengeBond;
        address challenger;
    }

    // ============ Events ============

    /// @notice Emitted when a node is registered
    event NodeRegistered(address indexed nodeAddress, string modelName);

    /// @notice Emitted when a node is deactivated
    event NodeDeactivated(address indexed nodeAddress);

    /// @notice Emitted when a node is reactivated
    event NodeReactivated(address indexed nodeAddress);

    /// @notice Emitted when resolution is requested
    event ResolutionRequested(address indexed market);

    /// @notice Emitted when a node submits resolution
    event NodeSubmitted(address indexed market, address indexed node, int256 value, bytes32 evidenceHash);

    /// @notice Emitted when consensus is reached
    event ConsensusReached(address indexed market, int256 value, uint256 agreementCount);

    /// @notice Emitted when nodes disagree beyond threshold
    event DisagreementDetected(address indexed market, int256 median, uint256 maxDeviation);

    /// @notice Emitted when resolution is challenged
    event ResolutionChallenged(address indexed market, address indexed challenger, string reason);

    /// @notice Emitted when resolution is finalized
    event ResolutionFinalized(address indexed market, int256 finalValue);

    /// @notice Emitted when challenge is resolved by multisig
    event ChallengeResolved(address indexed market, int256 correctValue, bool challengerWon);

    // ============ Node Management ============

    /// @notice Register a new oracle node
    /// @param nodeAddress Address of the node
    /// @param modelName Name of the AI model (e.g., "claude", "gpt4")
    function registerNode(address nodeAddress, string calldata modelName) external;

    /// @notice Deactivate an oracle node
    /// @param nodeAddress Address of the node to deactivate
    function deactivateNode(address nodeAddress) external;

    /// @notice Reactivate an oracle node
    /// @param nodeAddress Address of the node to reactivate
    function reactivateNode(address nodeAddress) external;

    /// @notice Get node information
    /// @param nodeAddress Address of the node
    /// @return Node information struct
    function getNode(address nodeAddress) external view returns (OracleNode memory);

    /// @notice Get total number of registered nodes
    /// @return count Number of nodes
    function getNodeCount() external view returns (uint256 count);

    /// @notice Get number of active nodes
    /// @return count Number of active nodes
    function getActiveNodeCount() external view returns (uint256 count);

    /// @notice Check if address is an active node
    /// @param nodeAddress Address to check
    /// @return True if active node
    function isActiveNode(address nodeAddress) external view returns (bool);

    // ============ Resolution Flow ============

    /// @notice Request resolution for a market
    /// @param market Market address to resolve
    /// @return requestId Unique request identifier
    function requestResolution(address market) external returns (bytes32 requestId);

    /// @notice Submit resolution value as a node
    /// @param market Market address
    /// @param value Resolved value
    /// @param evidenceHash IPFS hash of evidence/reasoning
    function submitResolution(address market, int256 value, bytes32 evidenceHash) external;

    /// @notice Finalize resolution after challenge window
    /// @param market Market address to finalize
    function finalizeResolution(address market) external;

    // ============ Challenge Mechanism ============

    /// @notice Challenge a consensus resolution
    /// @param market Market address
    /// @param reason Reason for challenge
    function challengeResolution(address market, string calldata reason) external payable;

    /// @notice Resolve a challenged market (multisig only)
    /// @param market Market address
    /// @param correctValue The correct resolution value
    /// @param challengerWins Whether the challenger was correct
    function resolveChallenge(address market, int256 correctValue, bool challengerWins) external;

    /// @notice Emergency pause a market resolution (multisig only)
    /// @param market Market address
    function emergencyPause(address market) external;

    // ============ View Functions ============

    /// @notice Get resolution state for a market
    /// @param market Market address
    /// @return info Resolution information
    function getResolutionInfo(address market) external view returns (ResolutionInfo memory info);

    /// @notice Get node submission for a market
    /// @param market Market address
    /// @param node Node address
    /// @return submission Node's submission
    function getNodeSubmission(address market, address node) external view returns (NodeSubmission memory submission);

    /// @notice Get all submissions for a market
    /// @param market Market address
    /// @return values Array of submitted values
    /// @return nodes Array of node addresses
    function getAllSubmissions(address market) external view returns (int256[] memory values, address[] memory nodes);

    // ============ Configuration ============

    /// @notice Get required number of submissions for consensus
    /// @return count Required submission count
    function requiredSubmissions() external view returns (uint256 count);

    /// @notice Get submission window duration
    /// @return duration Duration in seconds
    function submissionWindow() external view returns (uint256 duration);

    /// @notice Get challenge window duration
    /// @return duration Duration in seconds
    function challengeWindow() external view returns (uint256 duration);

    /// @notice Get challenge bond amount
    /// @return amount Bond amount in wei
    function challengeBondAmount() external view returns (uint256 amount);

    /// @notice Get numeric deviation threshold for auto-flagging
    /// @return threshold Threshold as 18-decimal percentage
    function numericDeviationThreshold() external view returns (uint256 threshold);

    /// @notice Get human multisig address
    /// @return multisig Multisig address
    function humanMultisig() external view returns (address multisig);
}
