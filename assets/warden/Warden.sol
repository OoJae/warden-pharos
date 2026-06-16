// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";

/// @title  Warden — programmable treasury spend-guardrail for AI agents on Pharos.
/// @author Aegis suite (Pharos Skill-to-Agent Dual Cascade Hackathon, Phase 1)
/// @notice A multi-tenant vault that lets a principal delegate a *bounded* budget to an agent. The
///         principal (the account holder) deposits native PHRS or ERC20 funds and sets a spending policy
///         — a per-period cap, a max-per-transaction limit, an optional recipient allowlist, and a pause
///         switch. A delegated spender (e.g. an autonomous agent) can then move funds only within that
///         policy, while the principal can always reclaim their own funds. One deployed contract serves
///         every account (each `account` address is its own isolated treasury).
/// @dev    Security: ReentrancyGuard on every fund-moving function, SafeERC20, strict Checks-Effects-
///         Interactions (balances and epoch usage are written before any transfer), and bounded inputs.
///         There is no global admin: no one can move, freeze, or drain another account's funds. Native
///         (token == address(0)) and ERC20 paths are handled explicitly and are mutually exclusive.
contract Warden is ReentrancyGuard {
    using SafeERC20 for IERC20;

    /// @notice Per-(account, token) spending policy.
    /// @dev    `maxPerTx == 0` means no per-transaction limit. The per-period ceiling is `cap`; set it to
    ///         `type(uint256).max` for an unlimited cap. `period` must be > 0 (it is the rolling window in
    ///         seconds). `lastEpoch`/`spentInEpoch` track usage within the current window.
    struct Policy {
        uint256 period; // rolling window length in seconds (0 = no policy set)
        uint256 cap; // max total spend per window
        uint256 maxPerTx; // max single spend (0 = unlimited per tx)
        uint256 lastEpoch; // last window index that recorded spend
        uint256 spentInEpoch; // amount spent in `lastEpoch`
        bool allowlistEnabled; // if true, recipients must be allowlisted
    }

    /// @notice account => token => spending policy.
    mapping(address => mapping(address => Policy)) public policies;
    /// @notice account => token => balance held in the vault.
    mapping(address => mapping(address => uint256)) public balanceOf;
    /// @notice account => paused flag (blocks all delegated spends for that account).
    mapping(address => bool) public paused;
    /// @notice account => spender => authorized to call `requestSpend` for that account.
    mapping(address => mapping(address => bool)) public isSpender;
    /// @notice account => recipient => allowlisted (consulted only when policy.allowlistEnabled).
    mapping(address => mapping(address => bool)) public allowlisted;

    // ---------------------------------------------------------------------
    // Events
    // ---------------------------------------------------------------------

    event PolicySet(
        address indexed account,
        address indexed token,
        uint256 period,
        uint256 cap,
        uint256 maxPerTx,
        bool allowlistEnabled
    );
    event SpenderSet(address indexed account, address indexed spender, bool allowed);
    event AllowlistSet(address indexed account, address indexed recipient, bool allowed);
    event Deposited(address indexed account, address indexed token, uint256 amount);
    event Withdrawn(address indexed account, address indexed token, address indexed to, uint256 amount);
    event Spent(address indexed account, address indexed token, address indexed to, uint256 amount, address spender);
    event PauseSet(address indexed account, bool paused);

    // ---------------------------------------------------------------------
    // Errors
    // ---------------------------------------------------------------------

    /// @notice Caller is not an authorized spender (nor the account holder).
    error NotSpender();
    /// @notice No spending policy is configured for this (account, token).
    error NoPolicy();
    /// @notice The account is paused.
    error AccountPaused();
    /// @notice Recipient is not on the account's allowlist.
    error NotAllowlisted();
    /// @notice Amount exceeds the per-transaction limit.
    error ExceedsMaxPerTx();
    /// @notice Amount would exceed the per-period cap.
    error ExceedsCap();
    /// @notice Amount is zero.
    error AmountZero();
    /// @notice Period is zero (invalid window).
    error PeriodZero();
    /// @notice Vault balance is insufficient for this operation.
    error InsufficientBalance();
    /// @notice Recipient address is zero.
    error BadRecipient();
    /// @notice Native value sent does not match the declared amount, or was sent with an ERC20 op.
    error BadMsgValue();
    /// @notice A native PHRS transfer failed.
    error NativeTransferFailed();

    // ---------------------------------------------------------------------
    // Owner (account holder) configuration — msg.sender is the account
    // ---------------------------------------------------------------------

    /// @notice Set or update the spending policy for one of your tokens (native = address(0)).
    /// @dev    Resets the current window usage. `period` must be > 0.
    /// @param  token            ERC20 token, or address(0) for native PHRS.
    /// @param  period           Rolling window length in seconds.
    /// @param  cap              Max total spend per window (use type(uint256).max for unlimited).
    /// @param  maxPerTx         Max single spend (0 = no per-tx limit).
    /// @param  allowlistEnabled If true, delegated spends must target an allowlisted recipient.
    function setPolicy(address token, uint256 period, uint256 cap, uint256 maxPerTx, bool allowlistEnabled) external {
        if (period == 0) revert PeriodZero();
        Policy storage p = policies[msg.sender][token];
        p.period = period;
        p.cap = cap;
        p.maxPerTx = maxPerTx;
        p.allowlistEnabled = allowlistEnabled;
        p.lastEpoch = block.timestamp / period;
        p.spentInEpoch = 0;
        emit PolicySet(msg.sender, token, period, cap, maxPerTx, allowlistEnabled);
    }

    /// @notice Authorize or revoke a spender for your account.
    function setSpender(address spender, bool allowed) external {
        isSpender[msg.sender][spender] = allowed;
        emit SpenderSet(msg.sender, spender, allowed);
    }

    /// @notice Add or remove a recipient from your allowlist.
    function setAllowlisted(address recipient, bool allowed) external {
        allowlisted[msg.sender][recipient] = allowed;
        emit AllowlistSet(msg.sender, recipient, allowed);
    }

    /// @notice Pause or unpause all delegated spends for your account. Withdrawals still work.
    function setPaused(bool paused_) external {
        paused[msg.sender] = paused_;
        emit PauseSet(msg.sender, paused_);
    }

    // ---------------------------------------------------------------------
    // Funding
    // ---------------------------------------------------------------------

    /// @notice Deposit native PHRS into your vault balance.
    function depositNative() external payable {
        if (msg.value == 0) revert AmountZero();
        balanceOf[msg.sender][address(0)] += msg.value;
        emit Deposited(msg.sender, address(0), msg.value);
    }

    /// @notice Deposit an ERC20 into your vault balance (fee-on-transfer safe: credits the actual amount received).
    /// @param  token  ERC20 token address (non-zero).
    /// @param  amount Amount to pull from msg.sender (must have approved this contract).
    function deposit(address token, uint256 amount) external nonReentrant {
        if (token == address(0)) revert BadMsgValue();
        if (amount == 0) revert AmountZero();
        uint256 balBefore = IERC20(token).balanceOf(address(this));
        IERC20(token).safeTransferFrom(msg.sender, address(this), amount);
        uint256 received = IERC20(token).balanceOf(address(this)) - balBefore;
        if (received == 0) revert AmountZero();
        balanceOf[msg.sender][token] += received;
        emit Deposited(msg.sender, token, received);
    }

    /// @notice Withdraw your own funds from the vault to any address. Always available to the account holder.
    /// @param  token  ERC20 token, or address(0) for native PHRS.
    /// @param  amount Amount to withdraw.
    /// @param  to     Recipient of the withdrawal.
    function withdraw(address token, uint256 amount, address to) external nonReentrant {
        if (to == address(0)) revert BadRecipient();
        if (amount == 0) revert AmountZero();
        uint256 bal = balanceOf[msg.sender][token];
        if (bal < amount) revert InsufficientBalance();
        balanceOf[msg.sender][token] = bal - amount; // effect before interaction
        _payout(token, to, amount);
        emit Withdrawn(msg.sender, token, to, amount);
    }

    // ---------------------------------------------------------------------
    // Delegated spend (the guardrail)
    // ---------------------------------------------------------------------

    /// @notice Spend from an account's vault, subject to its policy. Callable by the account holder or any
    ///         spender they have authorized.
    /// @dev    Enforces: not paused, recipient allowlisted (if enabled), amount <= maxPerTx, rolling-window
    ///         cap, and sufficient balance. Effects (balance debit + window usage) are written before the
    ///         transfer. Reentrancy-guarded.
    /// @param  account The treasury account to spend from.
    /// @param  token   ERC20 token, or address(0) for native PHRS.
    /// @param  to      Recipient of the spend.
    /// @param  amount  Amount to spend.
    function requestSpend(address account, address token, address to, uint256 amount) external nonReentrant {
        if (msg.sender != account && !isSpender[account][msg.sender]) revert NotSpender();
        if (to == address(0)) revert BadRecipient();
        if (amount == 0) revert AmountZero();
        if (paused[account]) revert AccountPaused();

        Policy storage p = policies[account][token];
        if (p.period == 0) revert NoPolicy();
        if (p.allowlistEnabled && !allowlisted[account][to]) revert NotAllowlisted();
        if (p.maxPerTx != 0 && amount > p.maxPerTx) revert ExceedsMaxPerTx();

        uint256 epoch = block.timestamp / p.period;
        uint256 spent = epoch == p.lastEpoch ? p.spentInEpoch : 0;
        if (spent + amount > p.cap) revert ExceedsCap();

        uint256 bal = balanceOf[account][token];
        if (bal < amount) revert InsufficientBalance();

        // effects
        p.lastEpoch = epoch;
        p.spentInEpoch = spent + amount;
        balanceOf[account][token] = bal - amount;

        // interaction
        _payout(token, to, amount);
        emit Spent(account, token, to, amount, msg.sender);
    }

    // ---------------------------------------------------------------------
    // Views
    // ---------------------------------------------------------------------

    /// @notice Read the policy for an (account, token).
    function getPolicy(address account, address token) external view returns (Policy memory) {
        return policies[account][token];
    }

    /// @notice Remaining spendable amount in the current window for an (account, token).
    /// @dev    Returns 0 if no policy is set; otherwise `cap - spentThisWindow` (accounting for window roll-over).
    function remainingAllowance(address account, address token) external view returns (uint256) {
        Policy storage p = policies[account][token];
        if (p.period == 0) return 0;
        uint256 epoch = block.timestamp / p.period;
        uint256 spent = epoch == p.lastEpoch ? p.spentInEpoch : 0;
        return spent >= p.cap ? 0 : p.cap - spent;
    }

    // ---------------------------------------------------------------------
    // Internal
    // ---------------------------------------------------------------------

    /// @dev Pay `amount` of `token` to `to`, handling native PHRS and ERC20.
    function _payout(address token, address to, uint256 amount) internal {
        if (token == address(0)) {
            (bool ok,) = payable(to).call{value: amount}("");
            if (!ok) revert NativeTransferFailed();
        } else {
            IERC20(token).safeTransfer(to, amount);
        }
    }
}
