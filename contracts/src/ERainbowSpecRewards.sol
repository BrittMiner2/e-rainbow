// SPDX-License-Identifier: GPL-3.0-or-later
pragma solidity ^0.8.26;

import {IERC20} from "./Interfaces.sol";

/// @title ERainbowSpecRewards
/// @notice Speculation-token rewards for buys made through E Rainbow.
/// Rewards are a marketing/engagement allocation, NEVER a promise of value:
/// the reward token may be worth zero. Design rules (Aerick, 2026-12-30):
/// - Accrues only on real in-app buys/swaps of unstable assets where the
///   opt-in fee was actually routed (called only by ERainbowFeeRouter).
/// - Anti-wash / anti-Sybil caps on-chain: per-user epoch cap, global epoch
///   cap, cooldown between rewarded buys, minimum buy size. Wash trading to
///   farm rewards costs more in fees/slippage than the capped reward.
/// - Vesting: 30-day cliff, then linear over 90 days. Unvested rewards are
///   not transferable and cannot be claimed early.
/// - Funded by a pre-funded escrow allocation; accrual stops (never mints)
///   when the allocation or epoch cap is exhausted.
/// - Pausable accrual by governance; pause never blocks vested claims.
/// Mainnet gated: audit + multisig + timelock + counsel review (securities /
/// money-transmission / state law) before any real allocation. Unaudited.
contract ERainbowSpecRewards {
    address public owner;        // governance; mainnet = multisig + timelock
    address public router;       // only caller allowed to accrue
    IERC20 public immutable rewardToken;
    bool public accrualPaused;

    uint256 public rewardBps = 50;            // 0.50% of buy notional, in reward-token units*
    uint256 public constant MAX_REWARD_BPS = 200; // hard cap 2.00%
    uint256 public epochLength = 30 days;
    uint256 public epochStart;
    uint256 public perUserEpochCap = 1_000 ether;   // reward units per user/epoch
    uint256 public globalEpochCap = 1_000_000 ether;
    uint256 public cooldown = 1 hours;        // min time between rewarded buys
    uint256 public minBuyAmount = 10 ether;   // dust buys earn nothing
    uint64 public cliffSeconds = 30 days;
    uint64 public vestSeconds = 90 days;      // linear after cliff

    struct Grant { uint256 amount; uint256 claimed; uint64 start; }
    mapping(address => Grant[]) public grantsOf;
    mapping(address => uint256) public lastRewardAt;
    mapping(uint256 => uint256) public epochAccrued;              // epoch => total
    mapping(uint256 => mapping(address => uint256)) public epochUserAccrued;
    uint256 public totalAccrued;
    uint256 public totalClaimed;

    uint256 private _guard = 1;

    event Accrued(address indexed user, uint256 amount, uint256 indexed epoch, uint256 grantIndex);
    event Claimed(address indexed user, uint256 amount);
    event RouterSet(address indexed router);
    event AccrualPaused(bool paused);
    event ParamsSet(uint256 rewardBps, uint256 perUserEpochCap, uint256 globalEpochCap);
    event OwnershipTransferred(address indexed from, address indexed to);

    error NotOwner(); error NotRouter(); error ZeroAddress(); error ZeroAmount();
    error AccrualPaused_(); error RewardTooHigh(); error TransferFailed(); error Reentrant();

    modifier onlyOwner() { if (msg.sender != owner) revert NotOwner(); _; }
    modifier nonReentrant() { if (_guard != 1) revert Reentrant(); _guard = 2; _; _guard = 1; }

    constructor(address rewardToken_) {
        if (rewardToken_ == address(0)) revert ZeroAddress();
        rewardToken = IERC20(rewardToken_);
        owner = msg.sender;
        epochStart = block.timestamp;
    }

    // ------------------------------------------------------------- governance
    function setRouter(address r) external onlyOwner {
        if (r == address(0)) revert ZeroAddress();
        router = r; emit RouterSet(r);
    }
    function setAccrualPaused(bool p) external onlyOwner { accrualPaused = p; emit AccrualPaused(p); }
    function setParams(uint256 rewardBps_, uint256 perUserCap_, uint256 globalCap_) external onlyOwner {
        if (rewardBps_ > MAX_REWARD_BPS) revert RewardTooHigh();
        rewardBps = rewardBps_; perUserEpochCap = perUserCap_; globalEpochCap = globalCap_;
        emit ParamsSet(rewardBps_, perUserCap_, globalCap_);
    }
    function transferOwnership(address to) external onlyOwner {
        if (to == address(0)) revert ZeroAddress();
        emit OwnershipTransferred(owner, to); owner = to;
    }

    function currentEpoch() public view returns (uint256) {
        return (block.timestamp - epochStart) / epochLength;
    }
    /// @notice Escrow available to back future accruals. Accrual never mints.
    function escrowAvailable() public view returns (uint256) {
        uint256 bal = rewardToken.balanceOf(address(this));
        uint256 owed = totalAccrued - totalClaimed;
        return bal > owed ? bal - owed : 0;
    }

    // ------------------------------------------------------------- accrual
    /// @notice Called by the fee router after a qualifying in-app buy/swap.
    /// `buyAmount` is the trade notional in fee-token units; reward units are
    /// buyAmount * rewardBps / 10000, then capped. Returns amount accrued
    /// (0 when any anti-wash cap binds; the trade itself never reverts).
    /// *Unit equivalence is a governance-set emission parameter, not a price
    /// promise; UI must label rewards speculative with no guaranteed value.
    function accrue(address user, uint256 buyAmount) external returns (uint256 amount) {
        if (msg.sender != router) revert NotRouter();
        if (accrualPaused || user == address(0) || buyAmount < minBuyAmount) return 0;
        if (block.timestamp < lastRewardAt[user] + cooldown) return 0;

        amount = (buyAmount * rewardBps) / 10_000;
        uint256 epoch = currentEpoch();
        uint256 userRoom = perUserEpochCap > epochUserAccrued[epoch][user]
            ? perUserEpochCap - epochUserAccrued[epoch][user] : 0;
        uint256 globalRoom = globalEpochCap > epochAccrued[epoch]
            ? globalEpochCap - epochAccrued[epoch] : 0;
        uint256 escrow = escrowAvailable();
        if (amount > userRoom) amount = userRoom;
        if (amount > globalRoom) amount = globalRoom;
        if (amount > escrow) amount = escrow;
        if (amount == 0) return 0;

        lastRewardAt[user] = block.timestamp;
        epochAccrued[epoch] += amount;
        epochUserAccrued[epoch][user] += amount;
        totalAccrued += amount;
        grantsOf[user].push(Grant(amount, 0, uint64(block.timestamp)));
        emit Accrued(user, amount, epoch, grantsOf[user].length - 1);
    }

    // ------------------------------------------------------------- vesting/claim
    function vestedOf(address user) public view returns (uint256 vested) {
        Grant[] storage gs = grantsOf[user];
        for (uint256 i = 0; i < gs.length; i++) {
            Grant storage g = gs[i];
            uint256 t = block.timestamp;
            if (t < uint256(g.start) + cliffSeconds) continue;
            uint256 elapsed = t - uint256(g.start) - cliffSeconds;
            uint256 unlocked = elapsed >= vestSeconds
                ? g.amount
                : (g.amount * elapsed) / vestSeconds;
            if (unlocked > g.claimed) vested += unlocked - g.claimed;
        }
    }
    function grantCount(address user) external view returns (uint256) { return grantsOf[user].length; }

    /// @notice Claim vested rewards. Pause never blocks claims.
    function claim() external nonReentrant returns (uint256 amount) {
        Grant[] storage gs = grantsOf[msg.sender];
        for (uint256 i = 0; i < gs.length; i++) {
            Grant storage g = gs[i];
            uint256 t = block.timestamp;
            if (t < uint256(g.start) + cliffSeconds) continue;
            uint256 elapsed = t - uint256(g.start) - cliffSeconds;
            uint256 unlocked = elapsed >= vestSeconds ? g.amount : (g.amount * elapsed) / vestSeconds;
            if (unlocked > g.claimed) { amount += unlocked - g.claimed; g.claimed = unlocked; }
        }
        if (amount == 0) revert ZeroAmount();
        totalClaimed += amount;
        (bool ok, bytes memory data) = address(rewardToken).call(
            abi.encodeWithSelector(IERC20.transfer.selector, msg.sender, amount));
        if (!ok || (data.length > 0 && !abi.decode(data, (bool)))) revert TransferFailed();
        emit Claimed(msg.sender, amount);
    }
}
