# Warden — Operation Instructions

> **Network configuration:** RPC + chain id (`688689`) from [`../assets/networks.json`](../assets/networks.json);
> always pass `--rpc-url $RPC`. **Private key:** pass explicitly via `--private-key $PRIVATE_KEY`; never
> hardcode/commit it. **Contract address:** `Warden` lives in
> [`../assets/warden/deployment.json`](../assets/warden/deployment.json) (referred to as `$WARDEN`).
> **Tokens:** native PHRS = `0x0000000000000000000000000000000000000000`; ERC20 addresses & decimals in
> [`../assets/tokens.json`](../assets/tokens.json) (USDC = 6 decimals → `1 USDC = 1000000`).

**Roles:** the **account holder** (a principal) owns a treasury keyed by their own address; a **spender**
is an address the holder authorizes to spend within policy. Owner-only ops use `msg.sender` as the account.

**Custom errors** (decoded by `cast`): `NotSpender`, `NoPolicy`, `AccountPaused`, `NotAllowlisted`,
`ExceedsMaxPerTx`, `ExceedsCap`, `AmountZero`, `PeriodZero`, `InsufficientBalance`, `BadRecipient`,
`BadMsgValue`, `NativeTransferFailed`.

---

## Set Policy

### Overview
Set/update the spending policy for one of your tokens: a rolling per-period `cap`, a `maxPerTx` limit, and
whether recipients must be allowlisted. Resets the current window's usage.

### Command Template
```bash
# period in seconds (e.g. 86400 = 1 day). maxPerTx = 0 means no per-tx limit.
cast send $WARDEN "setPolicy(address,uint256,uint256,uint256,bool)" \
  <token|0x0> <period> <cap> <maxPerTx> <allowlistEnabled true|false> \
  --private-key $PRIVATE_KEY --rpc-url $RPC
```

### Parameters
| Parameter | Type | Required | Description |
|---|---|---|---|
| token | address | Yes | ERC20 token, or `0x0` for native PHRS. |
| period | uint256 | Yes | Rolling window length in seconds. Must be > 0. |
| cap | uint256 | Yes | Max total spend per window (base units). Use a huge value for "unlimited". |
| maxPerTx | uint256 | Yes | Max single spend; `0` = no per-tx limit. |
| allowlistEnabled | bool | Yes | If true, delegated spends must target an allowlisted recipient. |

### Error Handling
| Error | Cause | Action |
|---|---|---|
| `PeriodZero` | period is 0 | Pass a positive window length in seconds. |

> **Agent Guidelines:**
> 1. Complete the Write Operation Pre-checks in [`../SKILL.md`](../SKILL.md).
> 2. Set the policy **before** authorizing spenders; `requestSpend` reverts `NoPolicy` if none exists.
> 3. Pick `cap`/`maxPerTx` in the token's base units (USDC = 6 decimals).

---

## Deposit

### Overview
Fund your treasury. Native PHRS via `depositNative` (send value); ERC20 via `deposit` (approve first).
ERC20 deposits are fee-on-transfer safe (the actual received amount is credited).

### Command Template
```bash
# Native PHRS:
cast send $WARDEN "depositNative()" --value <amount> --private-key $PRIVATE_KEY --rpc-url $RPC

# ERC20 (approve, then deposit):
cast send <token> "approve(address,uint256)" $WARDEN <amount> --private-key $PRIVATE_KEY --rpc-url $RPC
cast send $WARDEN "deposit(address,uint256)" <token> <amount> --private-key $PRIVATE_KEY --rpc-url $RPC
```

### Error Handling
| Error | Cause | Action |
|---|---|---|
| `AmountZero` | amount is 0 (or fee token delivered 0) | Send a positive amount. |
| `BadMsgValue` | called `deposit` with token = `0x0` | Use `depositNative` for native PHRS. |

> **Agent Guidelines:**
> 1. For ERC20, always `approve` the Warden for ≥ amount before `deposit`.
> 2. Your balance is tracked per token: see `balanceOf(account, token)` in Query State.

---

## Set Spender

### Overview
Authorize (or revoke) an address to spend from **your** account within policy.

### Command Template
```bash
cast send $WARDEN "setSpender(address,bool)" <spender> <true|false> --private-key $PRIVATE_KEY --rpc-url $RPC
```

> **Agent Guidelines:**
> 1. The account is always `msg.sender`; you can only manage spenders for your own treasury.
> 2. The account holder can always spend without being an explicit spender.

---

## Set Allowlisted

### Overview
Add/remove a recipient on your allowlist (only enforced when the token's policy has `allowlistEnabled`).

### Command Template
```bash
cast send $WARDEN "setAllowlisted(address,bool)" <recipient> <true|false> --private-key $PRIVATE_KEY --rpc-url $RPC
```

> **Agent Guidelines:**
> 1. Allowlist the vetted seller addresses before enabling `allowlistEnabled` in the policy.

---

## Request Spend

### Overview
Spend from an account's treasury, subject to its policy. Callable by the account holder or any authorized
spender. Enforces: not paused, recipient allowlisted (if enabled), `amount ≤ maxPerTx`, rolling-window cap,
and sufficient balance.

### Command Template
```bash
cast send $WARDEN "requestSpend(address,address,address,uint256)" \
  <account> <token|0x0> <to> <amount> --private-key $PRIVATE_KEY --rpc-url $RPC
```

### Parameters
| Parameter | Type | Required | Description |
|---|---|---|---|
| account | address | Yes | The treasury account to spend from. |
| token | address | Yes | ERC20 token, or `0x0` for native PHRS. |
| to | address | Yes | Recipient (non-zero). |
| amount | uint256 | Yes | Amount in base units. |

### Error Handling
| Error | Cause | Action |
|---|---|---|
| `NotSpender` | caller is not the holder or an authorized spender | Have the holder `setSpender`. |
| `NoPolicy` | no policy for this (account, token) | Holder must `setPolicy` first. |
| `AccountPaused` | account is paused | Holder must `setPaused(false)`. |
| `NotAllowlisted` | allowlist on and `to` not listed | Holder must `setAllowlisted(to, true)`. |
| `ExceedsMaxPerTx` | amount > maxPerTx | Reduce the amount or raise the limit. |
| `ExceedsCap` | window spend + amount > cap | Wait for the next window or raise the cap. |
| `InsufficientBalance` | vault balance < amount | Deposit more funds. |

> **Agent Guidelines:**
> 1. Check `remainingAllowance(account, token)` before spending.
> 2. The cap is per rolling window (`period`); usage resets when the window advances.

---

## Pause

### Overview
Emergency-pause (or resume) all delegated spending for your account. Withdrawals are unaffected.

### Command Template
```bash
cast send $WARDEN "setPaused(bool)" <true|false> --private-key $PRIVATE_KEY --rpc-url $RPC
```

> **Agent Guidelines:**
> 1. Use `true` to instantly freeze a misbehaving agent; `false` to resume.

---

## Withdraw

### Overview
Reclaim your own funds from the treasury to any address. Always available to the account holder, even while paused.

### Command Template
```bash
cast send $WARDEN "withdraw(address,uint256,address)" <token|0x0> <amount> <to> \
  --private-key $PRIVATE_KEY --rpc-url $RPC
```

### Error Handling
| Error | Cause | Action |
|---|---|---|
| `InsufficientBalance` | balance < amount | Withdraw at most your balance. |
| `BadRecipient` | `to` is `0x0` | Use a valid recipient. |

---

## Query State

### Overview
Read policy, remaining allowance, and balances (read-only; no key/gas).

### Command Template
```bash
# Remaining spendable in the current window:
cast call $WARDEN "remainingAllowance(address,address)(uint256)" <account> <token|0x0> --rpc-url $RPC

# Vault balance:
cast call $WARDEN "balanceOf(address,address)(uint256)" <account> <token|0x0> --rpc-url $RPC

# Full policy tuple (period, cap, maxPerTx, lastEpoch, spentInEpoch, allowlistEnabled):
cast call $WARDEN "getPolicy(address,address)((uint256,uint256,uint256,uint256,uint256,bool))" \
  <account> <token|0x0> --rpc-url $RPC
```

> **Agent Guidelines:**
> 1. `remainingAllowance` returns 0 if no policy is set.
> 2. Use these views to decide whether a spend will pass before sending it.
