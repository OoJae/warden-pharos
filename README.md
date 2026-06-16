# Warden — Agent Treasury Spend-Guardrail

> **Give an agent a budget, not your wallet.** Warden lets a principal deposit funds and delegate a
> *bounded* budget to an autonomous agent — per-period spend caps, max-per-tx, recipient allowlists, and an
> emergency pause — while always retaining the right to reclaim funds.

[![Tests](https://img.shields.io/badge/forge%20test-31%20passing-brightgreen)](#testing)
[![Coverage](https://img.shields.io/badge/coverage-100%25%20lines%20%2F%20funcs-brightgreen)](#testing)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)
[![Network](https://img.shields.io/badge/Pharos-Atlantic%20688689-7c3aed)](https://atlantic.pharosscan.xyz)

Pharos "Skill-to-Agent Dual Cascade Hackathon" · Phase 1 (Skill Hackathon). Part of the **Aegis** agent-payments suite.

---

## The problem

Autonomous agents need to spend on-chain — but handing an agent your private key (or an unbounded token
approval) means one bug or one prompt-injection can drain everything. Agents need a **spending control
plane**: a way to be given a budget with hard, on-chain limits. That primitive doesn't exist natively on
Pharos. **Warden is that primitive.**

## What it does

Warden is a **multi-tenant treasury vault**. A principal (the account holder) deposits native PHRS or ERC20
funds and sets a per-token **policy**; a delegated **spender** (the agent) can then move funds only within
that policy. The principal can always reclaim their own funds and can pause instantly.

- **Per-period cap** — e.g. "no more than 100 USDC/day" (rolling window).
- **Max-per-tx** — bound on any single spend.
- **Recipient allowlist** — optionally restrict spends to vetted addresses only.
- **Emergency pause** — freeze all delegated spending at once.
- **Owner withdraw** — the principal can always reclaim funds, even while paused.

There is **no global admin** — no one can move, freeze, or drain another account's funds. Each `account`
address is its own isolated treasury within one shared, gas-efficient contract.

## Architecture

```
   ┌────────────┐  setPolicy / deposit / setSpender / pause   ┌───────────────────────────┐
   │ Principal  │ ──────────────────────────────────────────▶ │         Warden.sol         │
   │ (human)    │ ◀──────────────────── withdraw ───────────── │  (multi-tenant treasury)   │
   └────────────┘                                              │                            │
                                                               │  per (account, token):     │
   ┌────────────┐   requestSpend(account, token, to, amt)      │   period · cap · maxPerTx  │
   │ Agent      │ ──────────────────────────────────────────▶ │   allowlist · paused        │
   │ (spender)  │         ✅ only if within policy             │   rolling-window usage     │
   └────────────┘                                              └─────────────┬──────────────┘
                                                                             │ pays `to`
                                                                             ▼  (native or ERC20)
                                                                   vetted recipient / seller
```

## Deployed + verified on Pharos Atlantic (chain 688689)

| Contract | Address | Explorer |
|---|---|---|
| Warden | `0x609EA2D4c4bf0B94dC6697e7455f0942Bcc1D866` | [verified ↗](https://atlantic.pharosscan.xyz/address/0x609EA2D4c4bf0B94dC6697e7455f0942Bcc1D866) |

### Live on-chain demo trail

The guardrail was exercised live on Atlantic — a within-cap spend succeeds, an over-cap spend reverts:

| Step | Tx |
|---|---|
| Deploy Warden | [`0x43961c…3f74`](https://atlantic.pharosscan.xyz/tx/0x43961cace4b54fef89e82f62b0a86832f9290babeb0d52f48f9263eb4a603f74) |
| setPolicy (cap 0.001 PHRS/hr, maxPerTx 0.0006) | [`0x3cbe89…4b89`](https://atlantic.pharosscan.xyz/tx/0x3cbe89f9f525c36bd043c5d49dcb1fcdfb42a825f740965024621fea35b84b89) |
| depositNative 0.001 PHRS | [`0xd763f1…d5f`](https://atlantic.pharosscan.xyz/tx/0xd763f1fbfa8ce9d20c5c308f821c58c1d3ddaf1b038c5abbffd4a6beb7305d5f) |
| requestSpend 0.0005 → recipient (within cap) ✅ | [`0x823e39…2bb0`](https://atlantic.pharosscan.xyz/tx/0x823e390940bfe1bed817b05f352718a45788ad3d7af60e860bac5e4c13cb2bb0) |
| withdraw remainder → owner | [`0x783129…5159`](https://atlantic.pharosscan.xyz/tx/0x783129e4c82892b8b1fc08b4e44f6716ff754b8036495cd0fca1a7813d705159) |

A second `requestSpend` of 0.0006 PHRS (which would exceed the 0.001 cap) **reverted `ExceedsCap`** —
the guardrail holding on-chain.

## Install (Pharos Skill Engine + Warden)

This repo is the **Pharos Skill Engine with the Warden skill integrated** (whole-folder package): the
unified [`SKILL.md`](SKILL.md) carries the engine's base capabilities plus Warden's policy/spend rows.

```bash
npx skills add <this-repo-url>
```

Base engine files (`references/{contract,query,transaction,script-gen}.md`, `assets/{airdrop,erc20,
templates}`, the `networks.json`/`tokens.json` schema) are from
[`PharosNetwork/pharos-skill-engine`](https://github.com/PharosNetwork/pharos-skill-engine) (MIT-0);
Warden adds `src/warden/`, `test/`, `script/`, `references/warden.md`, `assets/warden/`.

## 60-second usage

```bash
export RPC=https://atlantic.dplabs-internal.com
export PRIVATE_KEY=0xYOUR_FRESH_TESTNET_KEY            # never commit (see .env.example)
export WARDEN=0x609EA2D4c4bf0B94dC6697e7455f0942Bcc1D866
NATIVE=0x0000000000000000000000000000000000000000

# 1) Set a daily budget: max 100 USDC/day, max 25 USDC/tx, allowlist off (USDC = 6 decimals)
cast send $WARDEN "setPolicy(address,uint256,uint256,uint256,bool)" $USDC 86400 100000000 25000000 false \
  --private-key $PRIVATE_KEY --rpc-url $RPC

# 2) Fund the treasury (approve, then deposit)
cast send $USDC "approve(address,uint256)" $WARDEN 100000000 --private-key $PRIVATE_KEY --rpc-url $RPC
cast send $WARDEN "deposit(address,uint256)" $USDC 100000000 --private-key $PRIVATE_KEY --rpc-url $RPC

# 3) Authorize your agent, then it can spend within budget
cast send $WARDEN "setSpender(address,bool)" $AGENT true --private-key $PRIVATE_KEY --rpc-url $RPC
cast send $WARDEN "requestSpend(address,address,address,uint256)" $ME $USDC $SELLER 25000000 \
  --private-key $AGENT_KEY --rpc-url $RPC      # succeeds only if within policy
```

Full per-function specs: [`references/warden.md`](references/warden.md).

## Capability Index

| User Need | Capability | Spec |
|---|---|---|
| Set a spending policy (cap / max-per-tx / allowlist) | `setPolicy` | [↗](references/warden.md#set-policy) |
| Fund the treasury | `deposit` / `depositNative` | [↗](references/warden.md#deposit) |
| Delegate / revoke a spender | `setSpender` | [↗](references/warden.md#set-spender) |
| Allowlist a recipient | `setAllowlisted` | [↗](references/warden.md#set-allowlisted) |
| Spend within policy | `requestSpend` | [↗](references/warden.md#request-spend) |
| Emergency pause / unpause | `setPaused` | [↗](references/warden.md#pause) |
| Reclaim funds | `withdraw` | [↗](references/warden.md#withdraw) |
| Check remaining allowance / balance | `remainingAllowance` / `balanceOf` | [↗](references/warden.md#query-state) |

## Security

- **No admin, no backdoor.** No owner and no function can move, freeze, or drain another account's funds.
- **ReentrancyGuard** on every fund-moving function; **SafeERC20**; strict **Checks-Effects-Interactions**
  (balances + window usage written before any transfer).
- **Bounded inputs:** non-zero recipient/amount, positive period; native + ERC20 handled explicitly.
- **Fee-on-transfer safe:** deposits credit the actual amount received.
- **Account isolation:** each treasury is keyed by its holder; one account can never spend another's funds
  (covered by tests).
- **Custom errors** throughout — gas-efficient and cleanly decodable.

## Testing

```bash
forge test -vvv     # 31 tests, all green
forge coverage      # Warden.sol: 100% lines & functions
```

Covered: native + ERC20 deposits (fee-on-transfer), withdrawals, policy set/reset, delegated spend happy
paths (native + ERC20), every access-control and policy revert (NotSpender, NoPolicy, Paused, NotAllowlisted,
ExceedsMaxPerTx, ExceedsCap, InsufficientBalance), rolling-window cap reset, pause/unpause, account isolation,
and a reentrancy attempt (blocked).

## Composability & Phase 2

Warden is part of the **Aegis** agent-payments suite (escrow · reputation · spend-control · recurring). An
agent draws its budget via Warden (only to allowlisted sellers) and escrows payment through **Aegis** for
verified settlement. In Phase 2 these compose via Anvita Flow into a **Procurement Steward Agent** that
operates a real, bounded treasury — "never spend more than X/day, only to trusted counterparties, and only
on proven delivery."

## License

MIT — see [LICENSE](LICENSE). Base Pharos Skill Engine files are MIT-0.
