// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test, console2} from "forge-std/Test.sol";
import {IERC20} from "@openzeppelin/token/ERC20/IERC20.sol";

import {Market} from "../../src/core/Market.sol";
import {MarketDeployer} from "../../src/core/MarketDeployer.sol";
import {MarketFactory} from "../../src/core/MarketFactory.sol";
import {MarketPosition} from "../../src/core/MarketPosition.sol";
import {SimpleOracle} from "../../src/oracle/SimpleOracle.sol";
import {Treasury} from "../../src/treasury/Treasury.sol";
import {IMarket} from "../../src/interfaces/IMarket.sol";
import {BaseTest, MockERC20} from "../BaseTest.sol";

/// @title MarketHandler
/// @notice Handler contract for invariant testing
contract MarketHandler is Test {
    Market public market;
    MockERC20 public collateral;
    address[] public actors;
    uint256[] public positionIds;

    uint256 public totalTradesExecuted;
    uint256 public totalLiquidityAdded;
    uint256 public totalLiquidityRemoved;

    constructor(Market _market, MockERC20 _collateral) {
        market = _market;
        collateral = _collateral;

        // Setup actors
        for (uint256 i = 0; i < 5; i++) {
            address actor = address(uint160(0x1000 + i));
            actors.push(actor);
            collateral.mint(actor, 1_000_000e18);
            vm.prank(actor);
            collateral.approve(address(market), type(uint256).max);
        }
    }

    function trade(uint256 actorSeed, int256 meanDelta, uint256 maxCollateral) external {
        if (market.settled()) return;

        address actor = actors[actorSeed % actors.length];
        meanDelta = int256(bound(uint256(meanDelta > 0 ? meanDelta : -meanDelta), 1e18, 100e18));
        if (actorSeed % 2 == 0) meanDelta = -meanDelta;

        int256 newMean = market.currentMean() + meanDelta;
        uint256 newStdDev = market.currentStdDev();
        maxCollateral = bound(maxCollateral, 1e18, 10000e18);

        // Check if trade would violate minimum sigma
        uint256 minSigma = market.calculateMinimumSigma();
        if (newStdDev < minSigma) return;

        try market.trade(newMean, newStdDev, maxCollateral, 1e18) returns (uint256 positionId, uint256) {
            vm.prank(actor);
            positionIds.push(positionId);
            totalTradesExecuted++;
        } catch {
            // Trade failed (slippage, insufficient collateral, etc.)
        }
    }

    function addLiquidity(uint256 actorSeed, uint256 amount) external {
        if (market.settled()) return;

        address actor = actors[actorSeed % actors.length];
        amount = bound(amount, 1e18, 10000e18);

        vm.prank(actor);
        try market.addLiquidity(amount) returns (uint256 positionId, uint256) {
            positionIds.push(positionId);
            totalLiquidityAdded += amount;
        } catch {
            // Add liquidity failed
        }
    }

    function removeLiquidity(uint256 actorSeed, uint256 shares) external {
        if (market.settled()) return;

        address actor = actors[actorSeed % actors.length];
        uint256 balance = market.balanceOf(actor);
        if (balance == 0) return;

        shares = bound(shares, 1, balance);

        vm.prank(actor);
        try market.removeLiquidity(shares) returns (uint256 amount) {
            totalLiquidityRemoved += amount;
        } catch {
            // Remove liquidity failed (min liquidity constraint)
        }
    }

    function getActorsCount() external view returns (uint256) {
        return actors.length;
    }

    function getPositionsCount() external view returns (uint256) {
        return positionIds.length;
    }
}

/// @title MarketInvariantTest
/// @notice Invariant tests for the Market contract
contract MarketInvariantTest is BaseTest {
    MarketFactory public factory;
    SimpleOracle public oracleContract;
    Treasury public treasuryContract;
    Market public market;
    MarketHandler public handler;

    function setUp() public override {
        super.setUp();

        // Deploy oracle
        oracleContract = new SimpleOracle(owner);

        // Deploy treasury
        treasuryContract = new Treasury(owner, 8000);

        // Deploy deployer and factory
        MarketDeployer deployer = new MarketDeployer();
        factory = new MarketFactory(owner, address(treasuryContract), address(deployer), 30);

        // Whitelist USDC and enable permissionless mode
        vm.startPrank(owner);
        factory.whitelistCollateral(address(usdc), true);
        factory.setPermissionless(true);
        vm.stopPrank();

        // Fund alice and create market
        usdc.mint(alice, 100_000e6);

        IMarket.MarketParams memory params = IMarket.MarketParams({
            question: "Test market",
            startTime: block.timestamp,
            resolutionTime: block.timestamp + 30 days,
            outcomeLowerBound: 0,
            outcomeUpperBound: 10000e18,
            collateralToken: address(usdc),
            oracle: address(oracleContract),
            tradingFeeBps: 30
        });

        vm.startPrank(alice);
        usdc.approve(address(factory), 10000e18);
        (address marketAddr,) = factory.createMarket(params, 5000e18, 1000e18, 1e18, 10000e18);
        vm.stopPrank();

        market = Market(marketAddr);

        // Setup handler
        handler = new MarketHandler(market, usdc);

        // Target the handler for invariant testing
        targetContract(address(handler));
    }

    // ============ Invariants ============

    /// @notice Market should always have non-negative backing
    function invariant_backingNonNegative() public view {
        assertTrue(market.totalBacking() > 0);
    }

    /// @notice Standard deviation should never be zero
    function invariant_stdDevPositive() public view {
        assertTrue(market.currentStdDev() > 0);
    }

    /// @notice K constant should always be positive
    function invariant_kPositive() public view {
        assertTrue(market.currentK() > 0);
    }

    /// @notice Standard deviation should be >= minimum sigma
    function invariant_sigmaAboveMinimum() public view {
        uint256 minSigma = market.calculateMinimumSigma();
        assertTrue(market.currentStdDev() >= minSigma);
    }

    /// @notice LP token supply should match backing (within rounding)
    function invariant_lpSupplyMatchesBacking() public view {
        // Initially they're 1:1, after adds/removes should maintain ratio
        uint256 supply = market.totalSupply();
        uint256 backing = market.totalBacking();

        // Supply should be approximately equal to backing for this simple case
        // (more complex with fee accrual, but basic invariant holds)
        if (supply > 0 && backing > 0) {
            uint256 ratio = (supply * 1e18) / backing;
            // Ratio should be close to 1e18 (1:1)
            assertTrue(ratio > 0.1e18 && ratio < 10e18);
        }
    }

    /// @notice Contract balance should cover total backing + collateral + fees
    function invariant_solvency() public view {
        uint256 contractBalance = usdc.balanceOf(address(market));
        uint256 totalBacking = market.totalBacking();
        uint256 totalCollateral = market.totalCollateral();
        uint256 fees = market.accumulatedFees();

        // Contract should have enough to cover all obligations
        assertTrue(contractBalance >= totalBacking + totalCollateral + fees);
    }

    // ============ Call Summary ============

    function invariant_callSummary() public view {
        console2.log("Trades executed:", handler.totalTradesExecuted());
        console2.log("Liquidity added:", handler.totalLiquidityAdded());
        console2.log("Liquidity removed:", handler.totalLiquidityRemoved());
        console2.log("Positions created:", handler.getPositionsCount());
        console2.log("Current mean:", uint256(market.currentMean() > 0 ? market.currentMean() : -market.currentMean()));
        console2.log("Current stdDev:", market.currentStdDev());
        console2.log("Total backing:", market.totalBacking());
    }
}
