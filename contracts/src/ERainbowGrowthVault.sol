// SPDX-License-Identifier: GPL-3.0-or-later
pragma solidity ^0.8.26;

import {IERC20, IDEXRouter, IStakingAdapter} from "./Interfaces.sol";

/// @title ERainbowGrowthVault
/// @notice Opt-in growth vault for E Rainbow. A user's small swap fee (routed
/// by ERainbowFeeRouter) is swapped into a staking token and staked through an
/// allowlisted adapter for a user-chosen lock period. After the period the
/// user claims whatever the position is worth: principal plus rewards, or
/// less than principal if the token fell. Growth is NEVER guaranteed.
///
/// Design rules (Aerick, 2026-12-30):
/// - Opt-in only. Nothing is taken without the user's signed transaction.
/// - The user always gets their position back after the period, grown or not.
/// - Early exit exists but carries a disclosed penalty to treasury.
/// - Allowlisted DEX routers and staking adapters only; no arbitrary calls.
/// - Pausable by governance; pause blocks new deposits, never claims.
/// - Mainnet is gated: audit + multisig + timelock before any real funds.
///   This contract is testnet-ready and unaudited.
contract ERainbowGrowthVault {
    // ------------------------------------------------------------- types
    struct Position {
        address owner;
        address adapter;
        uint256 shares;        // staking-adapter shares held for this position
        uint256 principalIn;   // growth-token amount staked (for reporting)
        uint64 unlockAt;
        bool claimed;
    }

    // ------------------------------------------------------------- state
    address public owner;            // governance; mainnet = multisig + timelock
    address public treasury;         // receives early-exit penalties
    bool public paused;              // blocks deposits only, never claims
    uint256 public earlyExitPenaltyBps = 500; // 5.00%, disclosed in UI
    uint256 public nextPositionId = 1;

    mapping(address => bool) public dexAllowlist;
    mapping(address => bool) public adapterAllowlist;
    mapping(uint256 => bool) public lockPeriodAllowlist; // seconds => allowed
    mapping(uint256 => Position) public positions;
    mapping(address => uint256[]) public positionsOf;

    uint256 private _guard = 1;

    // ------------------------------------------------------------- events
    event Deposited(uint256 indexed positionId, address indexed user, address indexed adapter,
        address tokenIn, uint256 amountIn, uint256 growthTokenStaked, uint256 shares, uint64 unlockAt);
    event Claimed(uint256 indexed positionId, address indexed user, uint256 amountOut, bool early, uint256 penalty);
    event Paused(bool paused);
    event DexAllowlisted(address indexed router, bool allowed);
    event AdapterAllowlisted(address indexed adapter, bool allowed);
    event LockPeriodAllowlisted(uint256 seconds_, bool allowed);
    event TreasurySet(address indexed treasury);
    event EarlyExitPenaltySet(uint256 bps);
    event OwnershipTransferred(address indexed from, address indexed to);

    // ------------------------------------------------------------- errors
    error NotOwner();
    error Paused_();
    error ZeroAddress();
    error ZeroAmount();
    error RouterNotAllowlisted();
    error AdapterNotAllowlisted();
    error LockPeriodNotAllowed();
    error DeadlinePassed();
    error NotPositionOwner();
    error AlreadyClaimed();
    error PenaltyTooHigh();
    error TransferFailed();
    error Reentrant();

    modifier onlyOwner() { if (msg.sender != owner) revert NotOwner(); _; }
    modifier nonReentrant() {
        if (_guard != 1) revert Reentrant();
        _guard = 2; _; _guard = 1;
    }

    constructor(address treasury_) {
        if (treasury_ == address(0)) revert ZeroAddress();
        owner = msg.sender;
        treasury = treasury_;
        // User lock choices: 30 / 90 / 180 / 365 days.
        lockPeriodAllowlist[30 days] = true;
        lockPeriodAllowlist[90 days] = true;
        lockPeriodAllowlist[180 days] = true;
        lockPeriodAllowlist[365 days] = true;
    }

    // ------------------------------------------------------------- governance
    function setPaused(bool p) external onlyOwner { paused = p; emit Paused(p); }
    function setDexAllowlist(address r, bool a) external onlyOwner {
        if (r == address(0)) revert ZeroAddress();
        dexAllowlist[r] = a; emit DexAllowlisted(r, a);
    }
    function setAdapterAllowlist(address a_, bool a) external onlyOwner {
        if (a_ == address(0)) revert ZeroAddress();
        adapterAllowlist[a_] = a; emit AdapterAllowlisted(a_, a);
    }
    function setLockPeriod(uint256 s, bool a) external onlyOwner {
        lockPeriodAllowlist[s] = a; emit LockPeriodAllowlisted(s, a);
    }
    function setTreasury(address t) external onlyOwner {
        if (t == address(0)) revert ZeroAddress();
        treasury = t; emit TreasurySet(t);
    }
    /// @notice Penalty is capped at 10% so governance can never trap users.
    function setEarlyExitPenaltyBps(uint256 bps) external onlyOwner {
        if (bps > 1000) revert PenaltyTooHigh();
        earlyExitPenaltyBps = bps; emit EarlyExitPenaltySet(bps);
    }
    function transferOwnership(address to) external onlyOwner {
        if (to == address(0)) revert ZeroAddress();
        emit OwnershipTransferred(owner, to);
        owner = to;
    }

    // ------------------------------------------------------------- deposit
    /// @notice Swap `amountIn` of `tokenIn` into the adapter's growth token
    /// via an allowlisted DEX router, stake it, and record a locked position
    /// for `user`. Caller (the fee router) must have approved this vault.
    /// If tokenIn already is the growth token, pass router = address(0).
    function depositFor(
        address user,
        address tokenIn,
        uint256 amountIn,
        address router,
        address adapter,
        uint256 lockSeconds,
        uint256 minGrowthOut,
        uint256 deadline
    ) external nonReentrant returns (uint256 positionId) {
        if (paused) revert Paused_();
        if (user == address(0) || tokenIn == address(0)) revert ZeroAddress();
        if (amountIn == 0) revert ZeroAmount();
        if (!adapterAllowlist[adapter]) revert AdapterNotAllowlisted();
        if (!lockPeriodAllowlist[lockSeconds]) revert LockPeriodNotAllowed();
        if (block.timestamp > deadline) revert DeadlinePassed();

        address growthToken = IStakingAdapter(adapter).asset();
        _safeTransferFrom(tokenIn, msg.sender, address(this), amountIn);

        uint256 growthAmount;
        if (tokenIn == growthToken) {
            growthAmount = amountIn;
        } else {
            if (!dexAllowlist[router]) revert RouterNotAllowlisted();
            _safeApprove(tokenIn, router, amountIn);
            address[] memory path = new address[](2);
            path[0] = tokenIn; path[1] = growthToken;
            uint256[] memory amounts = IDEXRouter(router).swapExactTokensForTokens(
                amountIn, minGrowthOut, path, address(this), deadline);
            growthAmount = amounts[amounts.length - 1];
            _safeApprove(tokenIn, router, 0);
        }
        if (growthAmount < minGrowthOut) revert ZeroAmount(); // slippage guard

        _safeTransfer(growthToken, adapter, growthAmount);
        uint256 shares = IStakingAdapter(adapter).stake(growthAmount);
        if (shares == 0) revert ZeroAmount();

        positionId = nextPositionId++;
        uint64 unlockAt = uint64(block.timestamp + lockSeconds);
        positions[positionId] = Position(user, adapter, shares, growthAmount, unlockAt, false);
        positionsOf[user].push(positionId);
        emit Deposited(positionId, user, adapter, tokenIn, amountIn, growthAmount, shares, unlockAt);
    }

    // ------------------------------------------------------------- claim
    /// @notice Claim a position. After unlock: full value, no penalty.
    /// Before unlock: early exit, disclosed penalty to treasury.
    /// Pause never blocks claims; users can always exit.
    function claim(uint256 positionId) external nonReentrant returns (uint256 amountOut) {
        Position storage p = positions[positionId];
        if (p.owner != msg.sender) revert NotPositionOwner();
        if (p.claimed) revert AlreadyClaimed();
        p.claimed = true;

        bool early = block.timestamp < p.unlockAt;
        uint256 gross = IStakingAdapter(p.adapter).unstake(p.shares, address(this));
        address growthToken = IStakingAdapter(p.adapter).asset();

        uint256 penalty = early ? (gross * earlyExitPenaltyBps) / 10_000 : 0;
        amountOut = gross - penalty;
        if (penalty > 0) _safeTransfer(growthToken, treasury, penalty);
        if (amountOut > 0) _safeTransfer(growthToken, msg.sender, amountOut);
        emit Claimed(positionId, msg.sender, amountOut, early, penalty);
    }

    // ------------------------------------------------------------- views
    function positionValue(uint256 positionId) external view returns (uint256) {
        Position storage p = positions[positionId];
        if (p.claimed || p.shares == 0) return 0;
        return IStakingAdapter(p.adapter).valueOf(p.shares);
    }
    function userPositionCount(address user) external view returns (uint256) {
        return positionsOf[user].length;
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
