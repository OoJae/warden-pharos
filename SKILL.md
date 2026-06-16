---
name: pharos-skill-engine
description: >
  REQUIRED for any Pharos blockchain task. This skill contains the RPC endpoints, chain IDs, explorer URLs, and token addresses needed to run cast/forge commands on Pharos — without reading it you will use wrong network config. Invoke whenever the user mentions "pharos", "PHRS", "PROS", "atlantic-testnet", or wants to do anything on the Pharos network: check balances, query transactions, call contracts, send transfers, deploy or verify Solidity contracts, run batch airdrops, or generate Web3 scripts targeting Pharos Chain / Pharos Network. Also includes the Warden extension — a programmable treasury spend-guardrail for AI agents (deposit funds, set per-period spend caps / max-per-tx / recipient allowlists / pause, and delegate a bounded budget to an agent). Do not attempt Pharos on-chain operations without this skill.
version: 0.1.0
requires:
  anyBins:
  - cast
  - forge
---

# Pharos Chain Skills

Developer toolkit for the Pharos blockchain. Perform on-chain queries, send transactions, deploy and verify contracts via Foundry (`cast` / `forge`) CLI commands.

> **Extended with Warden** — a treasury spend-guardrail on top of the base engine: a principal deposits
> funds and delegates a *bounded* budget to an agent (per-period caps, max-per-tx, recipient allowlist,
> pause). See the [Warden Skill](#warden--agent-treasury-spend-guardrail) section and
> [`references/warden.md`](references/warden.md).

## Prerequisites

1. **Install Foundry** (MANDATORY — MUST be done before ANY other action):
   - The Agent MUST first run `which cast` to check if Foundry is installed.
   - If `cast` is NOT found, the Agent MUST immediately run the following installation commands. **Do NOT skip installation. Do NOT fall back to curl/JSON-RPC as a workaround. Do NOT proceed with any other task until Foundry is installed.**
     ```bash
     curl -L https://foundry.paradigm.xyz | bash
     ```
     Then run:
     ```bash
     source ~/.zshenv && foundryup
     ```
     Then verify with:
     ```bash
     cast --version
     ```
   - If installation fails, inform the user and STOP. Do not attempt alternative approaches.
2. **Configure Private Key**: Write operations (sending transactions, deploying contracts) require a private key, provided via one of the following:
   - Command argument: `--private-key <your_private_key>`
   - Environment variable: `$PRIVATE_KEY`

## Network Configuration

Network information is stored in `assets/networks.json`, containing both the Atlantic testnet and mainnet chains.

- **Default Network**: Atlantic testnet (`atlantic-testnet`). Used when the user does not specify a network.
- **Switching Networks**: When the user specifies `mainnet`, read the corresponding entry's `rpcUrl` from `assets/networks.json`.
- **Usage**: Read `assets/networks.json` and fill the target network's `rpcUrl` into each command's `--rpc-url` parameter. Contract verification also requires `chainId` and `explorerApiUrl`.

```bash
# Example: reading network configuration
RPC_URL=$(jq -r '.networks[] | select(.name=="atlantic-testnet") | .rpcUrl' assets/networks.json)
```

## Capability Index

Load the corresponding reference file based on user needs to get full command templates.

| User Need | Capability | Detailed Instructions |
|-----------|------------|----------------------|
| View wallet portfolio / asset overview | `cast balance` + `cast call` (batch query all known tokens) | → `references/query.md#address-portfolio-wallet-asset-overview` |
| Query address balance | `cast balance` / `cast call` | → `references/query.md#balance-query` |
| Query transaction status | `cast tx` / `cast receipt` | → `references/query.md#transaction-query` |
| Call contract read-only method | `cast call` | → `references/query.md#contract-read-only-call` |
| Send transaction (native transfer) | `cast send` | → `references/transaction.md#native-token-transfer` |
| Call contract write method | `cast send` | → `references/transaction.md#contract-write-call` |
| Estimate Gas | `cast estimate` | → `references/transaction.md#gas-estimation` |
| Deploy contract | `forge script` (auto-generate deploy script) | → `references/contract.md#deploy-contract-forge-script` |
| Verify contract | `forge verify-contract` | → `references/contract.md#verify-contract` |
| One-click ERC20 deploy | `forge script` + built-in ERC20 template | → `references/contract.md#erc20-one-click-deploy-built-in-template` |
| Batch transfer / Airdrop | `forge script` (auto-generate airdrop script, three-tier auto mode, hardened Distributor contract) | → `references/transaction.md#batch-transfer--airdrop` |
| Generate contract interaction scripts (read/write methods, JS/TS/Python) | Script_Generator (Agent auto-generates) | → `references/script-gen.md` |
| Set a spending policy (per-period cap / max-per-tx / allowlist) | `cast send setPolicy(...)` | → `references/warden.md#set-policy` |
| Fund an agent treasury / deposit budget | `cast send depositNative()` / `deposit(...)` | → `references/warden.md#deposit` |
| Delegate / revoke a spender (authorize an agent) | `cast send setSpender(...)` | → `references/warden.md#set-spender` |
| Allowlist a recipient | `cast send setAllowlisted(...)` | → `references/warden.md#set-allowlisted` |
| Spend within policy / pay from the treasury | `cast send requestSpend(...)` | → `references/warden.md#request-spend` |
| Emergency pause / unpause spending | `cast send setPaused(...)` | → `references/warden.md#pause` |
| Reclaim my funds from the treasury | `cast send withdraw(...)` | → `references/warden.md#withdraw` |
| Check remaining allowance / policy / balance | `cast call remainingAllowance(...)` | → `references/warden.md#query-state` |

## Warden — Agent Treasury Spend-Guardrail

**Give an agent a budget, not your wallet.** Warden is a multi-tenant vault: a principal deposits native
PHRS or ERC20 funds and sets a spending **policy** — a per-period cap, a max-per-transaction limit, an
optional recipient allowlist, and a pause switch. A delegated **spender** (an autonomous agent) can then
move funds only within that policy, while the principal can always reclaim their own funds. One deployed
contract serves every account; there is **no admin** that can touch anyone's funds.

Deployed + verified on Pharos Atlantic (`atlantic-testnet`, chain `688689`):

| Contract | Address |
|---|---|
| Warden | `0x609EA2D4c4bf0B94dC6697e7455f0942Bcc1D866` |

Address + ABI: [`assets/warden/`](assets/warden/). Per-function command specs:
[`references/warden.md`](references/warden.md).

### Warden usage examples

```text
# 1. Set a daily budget for an agent
On Pharos atlantic-testnet, set a Warden policy for my USDC: max {cap} per day, max {maxPerTx} per
transaction, only to allowlisted recipients.

# 2. Fund the treasury
Deposit {amount} USDC into my Warden treasury on Pharos atlantic-testnet.

# 3. Delegate an agent and let it pay within budget
Authorize agent {agent_addr} as a spender on my Warden account, then have it pay {amount} USDC to
{seller_addr} — it should succeed only if within my daily cap.

# 4. Emergency pause
Pause all delegated spending on my Warden account right now.

# 5. Check remaining budget
How much can my agent still spend from my Warden USDC budget this period on Pharos atlantic-testnet?
```

Warden composes with the **Aegis** escrow Skill: an agent draws its budget via `requestSpend` (only to
vetted, allowlisted sellers) and then escrows the payment through Aegis for verified settlement —
"never spend more than X/day, only to trusted counterparties, and only on proven delivery."

## General Error Handling

| Error Scenario | CLI Error Signature | Handling |
|---------------|--------------------|---------| 
| Invalid address format | `invalid address` | Prompt to check address format (0x + 40 hex characters) |
| Transaction hash not found | `transaction not found` | Prompt that transaction was not found, suggest checking the hash |
| No contract code at address | Empty return value | Prompt that target address has no contract code |
| Call revert | `execution reverted` | Extract and display revert reason |
| Private key not configured | Command missing `--private-key` | Prompt user to configure private key (argument or environment variable) |
| Insufficient balance | `insufficient funds` | Prompt insufficient balance, show current balance |
| Nonce conflict | `nonce too low` | Suggest waiting or manually specifying nonce |
| Missing network config | `assets/networks.json` unreadable | Prompt that config file is missing or has invalid format |
| Unsupported network | Network name not in config list | Prompt that only `atlantic-testnet` and `mainnet` are supported |

Warden revert reasons are custom errors (e.g. `ExceedsCap`, `NotSpender`, `AccountPaused`) documented in
[`references/warden.md`](references/warden.md).

## Security Reminders

- **Private Key Protection**: Never expose private keys in logs, chat history, or version control. Store the private key in the `$PRIVATE_KEY` environment variable and reference it explicitly in commands via `--private-key $PRIVATE_KEY`. Note: `forge` / `cast` do not automatically read environment variables; they must be explicitly passed as command arguments.
- **Network Confirmation**: Before executing write operations, the Agent must clearly inform the user of the target network (testnet or mainnet). Mainnet operations require a prominent warning and user re-confirmation to prevent accidental operations.

## Write Operation Pre-checks (Required for All Write Operations)

For all operations requiring a private key, the Agent must automatically complete the following before execution:

### 1. Private Key Check

```bash
[ -n "$PRIVATE_KEY" ] && echo "PRIVATE_KEY is set" || echo "PRIVATE_KEY is not set"
```

- If **not set**: Prompt the user to configure via `export PRIVATE_KEY=<your_private_key>`, do not proceed.
- If **set**: Continue.

### 2. Derive Public Address and Confirm with User

```bash
cast wallet address --private-key $PRIVATE_KEY
```

### 3. Network Confirmation (Must Clearly Inform User)

Read the target network from `assets/networks.json`; default is `atlantic-testnet`. For `mainnet`, prominently warn and require re-confirmation.

### 4. Automatic Balance Check

After confirming account and network, query the balance before proceeding.
