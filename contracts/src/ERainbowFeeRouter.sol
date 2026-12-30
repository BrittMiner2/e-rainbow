// SPDX-License-Identifier: GPL-3.0-or-later
pragma solidity ^0.8.26;

import {IERC20} from "./Interfaces.sol";
import {ERainbowGrowthVault} from "./ERainbowGrowthVault.sol";
import {ERainbowSpecRewards} from "./ERainbowSpecRewards.sol";

/// @title ERainbowFeeRouter
/// @notice Opt-in fee router for E Rainbow. Fee policy (Aerick, 2026-12-30):
/// - SMALL fees ONLY on unstable-asset trades: swaps and buys where at least
///   one side is a non-stable asset. NEVER on stable-to-stable swaps, plain
///   transfers, receives, or holds. Ineligible trades quote 0 and revert.
/// - Default 0.15% of trade notional, hard cap 0.25%, split 40% operations
///   (treasury, keeps protocol running) / 60% user's own locked growth
///   position. Default wallet behaviour remains 0%; strictly opt-in, fee
///   shown before signing, user approves exactly the discounted fee.
/// - Treasury-funded discounts: when the treasury is healthy, governance
///   tiers discount the user's fee up to 50%; the treasury subsidy pool
///   tops the fee back up so ops/growth accounting stays whole. Discounts
///   are capped per epoch, drawn only from a pre-funded pool, and every
///   subsidy is event-logged (transparent accounting, no silent minting).
/// - Speculation-token rewards accrue on qualifying in-app buys via
///   ERainbowSpecRewards (capped, vested, no promised value).
/// Non-custodial DeFi: user signs every transaction, contracts hold only
/// the routed fee/vault position/reward escrow. Mainnet gated: audit +
/// multisig + timelock + counsel (securities/money-transmission/state).
contract ERainbowFeeRouter {
    enum TradeKind { Swap, Buy, StableTransfer, Receive, Hold }

    ERainbowGrowthVault public immutable vault;
    ERainbowSpecRewards public rewards; // optional; zero = rewards off
    address public owner;
    address public treasury;
    bool public paused;

    uint256 public feeBps = 15;
    uint256 public opsShareBps = 4000;
    uint256 public constant MAX_FEE_BPS = 25;
    uint256 public constant MAX_OPS_SHARE_BPS = 5000;
    uint256 public constant MAX_DISCOUNT_BPS = 5000; // user fee at most halved

    mapping(address => bool) public stableToken;     // governance registry
    // Treasury discount: tier by treasury health is set by governance from
    // published treasury balance; discountBps applies while pool + epoch
    // cap allow, otherwise it scales down to what the pool can fund.
    uint256 public discountBps;
    uint256 public discountEpochCap;                  // per token, per epoch
    uint256 public epochLength = 30 days;
    uint256 public epochStart;
    mapping(address => uint256) public subsidyPool;   // token => pre-funded
    mapping(uint256 => mapping(address => uint256)) public epochSubsidyUsed;
    mapping(address => uint256) public totalSubsidyPaid; // token => lifetime
    uint256 public totalFeesRouted;
    uint256 public totalOpsPaid;
    uint256 public totalGrowthRouted;

    uint256 private _guard = 1;

    event FeeRouted(address indexed user, address indexed token, TradeKind kind,
        uint256 notional, uint256 userFee, uint256 subsidy, uint256 opsAmount,
        uint256 growthAmount, uint256 indexed positionId, uint256 rewardAccrued);
    event FeeSet(uint256 feeBps, uint256 opsShareBps);
    event DiscountSet(uint256 discountBps, uint256 epochCap);
    event SubsidyFunded(address indexed token, uint256 amount);
    event StableTokenSet(address indexed token, bool stable);
    event RewardsSet(address indexed rewards);
    event Paused(bool paused);
    event TreasurySet(address indexed treasury);
    event OwnershipTransferred(address indexed from, address indexed to);

    error NotOwner(); error Paused_(); error ZeroAddress(); error ZeroAmount();
    error FeeTooHigh(); error OpsShareTooHigh(); error DiscountTooHigh();
    error FeeNotApplicable(); error TransferFailed(); error Reentrant();

    modifier onlyOwner() { if (msg.sender != owner) revert NotOwner(); _; }
    modifier nonReentrant() { if (_guard != 1) revert Reentrant(); _guard = 2; _; _guard = 1; }

    constructor(address vault_, address treasury_) {
        if (vault_ == address(0) || treasury_ == address(0)) revert ZeroAddress();
        vault = ERainbowGrowthVault(vault_);
        treasury = treasury_;
        owner = msg.sender;
        epochStart = block.timestamp;
    }

    // ------------------------------------------------------------- governance
    function setPaused(bool p) external onlyOwner { paused = p; emit Paused(p); }
    function setTreasury(address t) external onlyOwner {
        if (t == address(0)) revert ZeroAddress();
        treasury = t; emit TreasurySet(t);
    }
    function setFee(uint256 feeBps_, uint256 opsShareBps_) external onlyOwner {
        if (feeBps_ > MAX_FEE_BPS) revert FeeTooHigh();
        if (opsShareBps_ > MAX_OPS_SHARE_BPS) revert OpsShareTooHigh();
        feeBps = feeBps_; opsShareBps = opsShareBps_; emit FeeSet(feeBps_, opsShareBps_);
    }
    function setStableToken(address token, bool stable) external onlyOwner {
        if (token == address(0)) revert ZeroAddress();
        stableToken[token] = stable; emit StableTokenSet(token, stable);
    }
    function setRewards(address r) external onlyOwner { rewards = ERainbowSpecRewards(r); emit RewardsSet(r); }
    /// @notice Discount tier: governance sets from published treasury health
    /// (e.g. treasury > 12mo runway => 25%, > 24mo => 50%). Hard cap 50%.
    function setDiscount(uint256 discountBps_, uint256 epochCap_) external onlyOwner {
        if (discountBps_ > MAX_DISCOUNT_BPS) revert DiscountTooHigh();
        discountBps = discountBps_; discountEpochCap = epochCap_;
        emit DiscountSet(discountBps_, epochCap_);
    }
    /// @notice Treasury pre-funds the subsidy pool in a fee token. Discounts
    /// can never exceed this pool; accounting is public via events/views.
    function fundSubsidy(address token, uint256 amount) external nonReentrant {
        if (token == address(0)) revert ZeroAddress();
        if (amount == 0) revert ZeroAmount();
        _safeTransferFrom(token, msg.sender, address(this), amount);
        subsidyPool[token] += amount;
        emit SubsidyFunded(token, amount);
    }
    function transferOwnership(address to) external onlyOwner {
        if (to == address(0)) revert ZeroAddress();
        emit OwnershipTransferred(owner, to); owner = to;
    }

    // ------------------------------------------------------------- eligibility + quote
    /// @notice Fee applies ONLY to swaps/buys touching an unstable asset.
    function feeApplies(TradeKind kind, address tokenIn, address tokenOut) public view returns (bool) {
        if (kind != TradeKind.Swap && kind != TradeKind.Buy) return false;
        if (stableToken[tokenIn] && stableToken[tokenOut]) return false;
        return true;
    }
    function currentEpoch() public view returns (uint256) {
        return (block.timestamp - epochStart) / epochLength;
    }
    /// @notice Full quote for wallet display: gross fee, treasury subsidy
    /// (discount), what the user actually pays, ops/growth split of gross.
    function quoteFee(TradeKind kind, address tokenIn, address tokenOut, uint256 notional)
        external view returns (uint256 grossFee, uint256 subsidy, uint256 userFee, uint256 ops, uint256 growth)
    {
        if (!feeApplies(kind, tokenIn, tokenOut)) return (0, 0, 0, 0, 0);
        grossFee = (notional * feeBps) / 10_000;
        subsidy = _subsidyFor(tokenIn, grossFee);
        userFee = grossFee - subsidy;
        ops = (grossFee * opsShareBps) / 10_000;
        growth = grossFee - ops;
    }
    function _subsidyFor(address token, uint256 grossFee) internal view returns (uint256 subsidy) {
        subsidy = (grossFee * discountBps) / 10_000;
        uint256 epoch = currentEpoch();
        uint256 capRoom = discountEpochCap > epochSubsidyUsed[epoch][token]
            ? discountEpochCap - epochSubsidyUsed[epoch][token] : 0;
        if (subsidy > capRoom) subsidy = capRoom;
        if (subsidy > subsidyPool[token]) subsidy = subsidyPool[token];
    }

    // ------------------------------------------------------------- routing
    /// @notice Route the opt-in fee for a qualifying swap/buy. User approves
    /// exactly userFee (gross minus treasury discount) of tokenIn; subsidy is
    /// drawn from the pre-funded pool so ops+growth receive the gross fee.
    function routeFee(
        TradeKind kind,
        address tokenIn,
        address tokenOut,
        uint256 notional,
        address dexRouter,
        address adapter,
        uint256 lockSeconds,
        uint256 minGrowthOut,
        uint256 deadline
    ) external nonReentrant returns (uint256 positionId) {
        if (paused) revert Paused_();
        if (tokenIn == address(0) || tokenOut == address(0)) revert ZeroAddress();
        if (notional == 0) revert ZeroAmount();
        if (!feeApplies(kind, tokenIn, tokenOut)) revert FeeNotApplicable();

        uint256 grossFee = (notional * feeBps) / 10_000;
        if (grossFee == 0) revert ZeroAmount();
        uint256 subsidy = _subsidyFor(tokenIn, grossFee);
        uint256 userFee = grossFee - subsidy;
        uint256 opsAmount = (grossFee * opsShareBps) / 10_000;
        uint256 growthAmount = grossFee - opsAmount;
        if (growthAmount == 0) revert ZeroAmount();

        if (userFee > 0) _safeTransferFrom(tokenIn, msg.sender, address(this), userFee);
        if (subsidy > 0) {
            subsidyPool[tokenIn] -= subsidy;
            epochSubsidyUsed[currentEpoch()][tokenIn] += subsidy;
            totalSubsidyPaid[tokenIn] += subsidy;
        }
        if (opsAmount > 0) _safeTransfer(tokenIn, treasury, opsAmount);

        _safeApprove(tokenIn, address(vault), growthAmount);
        positionId = vault.depositFor(msg.sender, tokenIn, growthAmount,
            dexRouter, adapter, lockSeconds, minGrowthOut, deadline);
        _safeApprove(tokenIn, address(vault), 0);

        uint256 rewardAccrued = 0;
        if (address(rewards) != address(0)) {
            rewardAccrued = rewards.accrue(msg.sender, notional);
        }
        totalFeesRouted += grossFee;
        totalOpsPaid += opsAmount;
        totalGrowthRouted += growthAmount;
        emit FeeRouted(msg.sender, tokenIn, kind, notional, userFee, subsidy,
            opsAmount, growthAmount, positionId, rewardAccrued);
    }

    // ------------------------------------------------------------- safe ERC20
    function _safeTransfer(address token, address to, uint256 amount) internal {
        (bool ok, bytes memory data) = token.call(
            abi.encodeWithSelector(IERC20.transfer.selector, to, amount));
        if (!ok || (data.length > 0 && !abi.decode(data, (bool)))) revert TransferFailed();
    }
    function _safeTransferFrom(address token, address from, address to, uint256 amount) internal {
        (bool ok, bytes memory data) = token.call(
            abi.encodeWithSelector(IERC20.transferFrom.selector, from, to, amount));
        if (!ok || (data.length > 0 && !abi.decode(data, (bool)))) revert TransferFailed();
    }
    function _safeApprove(address token, address spender, uint256 amount) internal {
        (bool ok, bytes memory data) = token.call(
            abi.encodeWithSelector(IERC20.approve.selector, spender, amount));
        if (!ok || (data.length > 0 && !abi.decode(data, (bool)))) revert TransferFailed();
    }
}
