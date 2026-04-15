// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {ERC721} from "@openzeppelin/token/ERC721/ERC721.sol";
import {ERC721Enumerable} from "@openzeppelin/token/ERC721/extensions/ERC721Enumerable.sol";
import {Ownable} from "@openzeppelin/access/Ownable.sol";
import {Errors} from "../libraries/Errors.sol";

/// @title MarketPosition
/// @notice ERC721 token representing positions in a distribution market
/// @dev Only the associated market contract can mint position NFTs
contract MarketPosition is ERC721, ERC721Enumerable, Ownable {
    /// @notice The market contract that can mint positions
    address public market;

    /// @notice Next token ID to mint (starts at 1)
    uint256 private _nextTokenId;

    /// @notice Base URI for token metadata
    string private _baseTokenURI;

    // ============ Events ============

    /// @notice Emitted when market address is set
    event MarketSet(address indexed market);

    /// @notice Emitted when base URI is updated
    event BaseURIUpdated(string newBaseURI);

    // ============ Modifiers ============

    /// @notice Restricts function to market contract only
    modifier onlyMarket() {
        if (msg.sender != market) revert Errors.OnlyMarket();
        _;
    }

    // ============ Constructor ============

    /// @notice Deploy position NFT contract
    /// @param initialOwner Address to receive ownership
    constructor(address initialOwner) ERC721("Sigma Market Position", "SIGPOS") Ownable(initialOwner) {
        _nextTokenId = 1; // Start IDs at 1, not 0
    }

    // ============ Admin Functions ============

    /// @notice Set the market contract address
    /// @param _market Address of the market contract
    /// @dev Can only be called once by owner
    function setMarket(address _market) external onlyOwner {
        if (market != address(0)) revert Errors.Unauthorized();
        if (_market == address(0)) revert Errors.Unauthorized();

        market = _market;
        emit MarketSet(_market);
    }

    /// @notice Set the base URI for token metadata
    /// @param baseURI_ New base URI
    function setBaseURI(string calldata baseURI_) external onlyOwner {
        _baseTokenURI = baseURI_;
        emit BaseURIUpdated(baseURI_);
    }

    // ============ Minting ============

    /// @notice Mint a new position NFT
    /// @param to Address to receive the NFT
    /// @return tokenId The minted token ID
    /// @dev Only callable by the market contract
    function mint(address to) external onlyMarket returns (uint256 tokenId) {
        tokenId = _nextTokenId++;
        _safeMint(to, tokenId);
    }

    /// @notice Burn a position NFT
    /// @param tokenId Token ID to burn
    /// @dev Only callable by the market contract
    function burn(uint256 tokenId) external onlyMarket {
        _burn(tokenId);
    }

    // ============ View Functions ============

    /// @notice Get the current token count
    /// @return Total minted tokens (including burned)
    function currentTokenId() external view returns (uint256) {
        return _nextTokenId - 1;
    }

    /// @notice Check if a token exists
    /// @param tokenId Token ID to check
    /// @return True if token exists
    function exists(uint256 tokenId) external view returns (bool) {
        return _ownerOf(tokenId) != address(0);
    }

    // ============ Required Overrides ============

    /// @notice Base URI for computing tokenURI
    function _baseURI() internal view override returns (string memory) {
        return _baseTokenURI;
    }

    /// @notice Override required by Solidity
    function _update(address to, uint256 tokenId, address auth)
        internal
        override(ERC721, ERC721Enumerable)
        returns (address)
    {
        return super._update(to, tokenId, auth);
    }

    /// @notice Override required by Solidity
    function _increaseBalance(address account, uint128 value) internal override(ERC721, ERC721Enumerable) {
        super._increaseBalance(account, value);
    }

    /// @notice Override required by Solidity
    function supportsInterface(bytes4 interfaceId) public view override(ERC721, ERC721Enumerable) returns (bool) {
        return super.supportsInterface(interfaceId);
    }
}
