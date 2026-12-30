// SPDX-License-Identifier: GPL-3.0-or-later
pragma solidity ^0.8.26;

/// @title E Rainbow protocol interfaces
/// @notice Minimal, dependency-free interfaces. No OpenZeppelin import so the
/// overlay stays self-contained and auditable line by line.

interface IERC20 {
    function transfer(address to, uint256 amount) external returns (bool);
    function transferFrom(address from, address to, uint256 amount) external returns (bool);
    function approve(address spender, uint256 amount) external returns (bool);
    function balanceOf(address account) external view returns (uint256);
    function allowance(address owner, address spender) external view returns (uint256);
    function decimals() external view returns (uint8);
}

/// @notice Uniswap-V2-style router surface. Only allowlisted routers may be used.
interface IDEXRouter {
    function swapExactTokensForTokens(
        uint256 amountIn,
        uint256 amountOutMin,
        address[] calldata path,
        address to,
        uint256 deadline
    ) external returns (uint256[] memory amounts);
}

/// @notice Staking adapter surface. One adapter wraps one staking venue
/// (e.g. a liquid-staking token, a vault, a gauge). Adapters are allowlisted
/// by governance; the vault never calls an arbitrary address.
interface IStakingAdapter {
    /// @notice Token the adapter stakes (the growth token).
    function asset() external view returns (address);
    /// @notice Stake `amount` of asset already transferred to the adapter.
    /// @return shares Shares credited to the vault for this stake.
    function stake(uint256 amount) external returns (uint256 shares);
    /// @notice Unstake `shares`, sending asset (principal +/- rewards/losses)
    /// to `to`. Returns asset amount actually sent.
    function unstake(uint256 shares, address to) external returns (uint256 amountOut);
    /// @notice Current asset value of `shares` (may be below principal).
    function valueOf(uint256 shares) external view returns (uint256);
}
