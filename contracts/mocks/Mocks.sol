// SPDX-License-Identifier: GPL-3.0-or-later
pragma solidity ^0.8.26;

import {IERC20} from "../src/Interfaces.sol";

/// @notice Test-only mocks. Never deploy to mainnet.
contract MockERC20 is IERC20 {
    string public name; string public symbol;
    uint8 public immutable decimals = 18;
    uint256 public totalSupply;
    mapping(address => uint256) public balanceOf;
    mapping(address => mapping(address => uint256)) public allowance;
    constructor(string memory n, string memory s) { name = n; symbol = s; }
    function mint(address to, uint256 amount) external {
        totalSupply += amount; balanceOf[to] += amount;
    }
    function transfer(address to, uint256 amount) external returns (bool) {
        require(balanceOf[msg.sender] >= amount, "bal");
        balanceOf[msg.sender] -= amount; balanceOf[to] += amount; return true;
    }
    function approve(address spender, uint256 amount) external returns (bool) {
        allowance[msg.sender][spender] = amount; return true;
    }
    function transferFrom(address from, address to, uint256 amount) external returns (bool) {
        require(balanceOf[from] >= amount, "bal");
        require(allowance[from][msg.sender] >= amount, "allow");
        allowance[from][msg.sender] -= amount;
        balanceOf[from] -= amount; balanceOf[to] += amount; return true;
    }
}

/// @notice Fixed-rate mock DEX: 1 tokenIn = rateBps/10000 growth tokens.
contract MockDEXRouter {
    uint256 public rateBps = 20_000; // 2.0x for test arithmetic
    function setRateBps(uint256 r) external { rateBps = r; }
    function swapExactTokensForTokens(uint256 amountIn, uint256 amountOutMin,
        address[] calldata path, address to, uint256 deadline)
        external returns (uint256[] memory amounts) {
        require(block.timestamp <= deadline, "deadline");
        uint256 out = (amountIn * rateBps) / 10_000;
        require(out >= amountOutMin, "slippage");
        require(IERC20(path[0]).transferFrom(msg.sender, address(this), amountIn), "in");
        require(IERC20(path[1]).transfer(to, out), "out");
        amounts = new uint256[](2); amounts[0] = amountIn; amounts[1] = out;
    }
}

/// @notice Mock staking: shares 1:1 at stake; yieldBps simulates rewards
/// (positive) or loss (set below 10000) applied at unstake/valueOf.
contract MockStakingAdapter {
    address public immutable asset;
    uint256 public yieldBps = 11_000; // +10% simulated
    uint256 public totalShares;
    constructor(address asset_) { asset = asset_; }
    function setYieldBps(uint256 y) external { yieldBps = y; }
    function stake(uint256 amount) external returns (uint256 shares) {
        shares = amount; totalShares += shares;
    }
    function valueOf(uint256 shares) public view returns (uint256) {
        return (shares * yieldBps) / 10_000;
    }
    function unstake(uint256 shares, address to) external returns (uint256 amountOut) {
        amountOut = valueOf(shares);
        totalShares -= shares;
        require(IERC20(asset).transfer(to, amountOut), "pay");
    }
}
