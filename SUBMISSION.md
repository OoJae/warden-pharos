# Warden — Pre-Submission Checklist & Security Self-Review

Phase 1, Pharos "Skill-to-Agent Dual Cascade Hackathon". Part of the Aegis agent-payments suite.
Status: **31/31 tests green, deployed + verified on Atlantic, packaged as Pharos Skill Engine + Warden.**

## 1. Definition-of-done checklist

| Item | Status |
|---|---|
| `Warden.sol` — clean, commented, secure | ✅ `src/warden/Warden.sol`, full NatSpec, custom errors |
| Full Foundry test suite | ✅ 31 tests, `forge test` green |
| Coverage | ✅ 100% lines & functions on `Warden.sol` |
| Deploy script | ✅ `script/DeployWarden.s.sol` |
| Deployed + **verified** on Atlantic | ✅ `0x609EA2D4c4bf0B94dC6697e7455f0942Bcc1D866` |
| Packaging — Pharos Skill Engine + Warden | ✅ engine base + Warden in unified `SKILL.md` Capability Index |
| `references/warden.md` — every function to template | ✅ setPolicy, deposit, setSpender, setAllowlisted, requestSpend, pause, withdraw, query-state |
| `assets/warden/` — source, ABI, deployment.json | ✅ source sha-matched to `src/` |
| README — pitch, diagram, addresses, usage, security | ✅ + live on-chain demo trail |
| Live demo trail (within-cap spend + over-cap revert) | ✅ Real Atlantic txs |
| LICENSE (MIT) + `.gitignore` (excludes `.env`/keys) | ✅ |
| **2-minute demo video** | ⏳ TODO |
| **CertiK Skill Scanner** | ⏳ TODO (submit repo URL); local pre-scan clean (§3) |
| **DoraHacks BUIDL submission** | ⏳ TODO (copy in §4) |

## 2. Contract security self-review

| Control | Verdict |
|---|---|
| ReentrancyGuard on every fund-moving fn (deposit, withdraw, requestSpend) | ✅ |
| SafeERC20 for token transfers | ✅ |
| Checks-Effects-Interactions (balance + window usage before payout) | ✅ |
| No owner/admin that can move others' funds | ✅ Each account isolated; no global admin |
| Bounded inputs (non-zero recipient/amount, period > 0) | ✅ |
| Native + ERC20 handled explicitly, mutually exclusive | ✅ |
| Fee-on-transfer handled (credits actual received) | ✅ Tested |
| Reentrancy actually blocked | ✅ Native re-entrant spender test |
| Policy enforcement (cap / maxPerTx / allowlist / pause) | ✅ All paths tested, incl. live `ExceedsCap` |
| Account isolation (one account can't spend another's funds) | ✅ Tested |

**Intentional design notes (not vulnerabilities):**
- The account holder can always `withdraw` their own funds (even while paused) and can raise/lower their own
  caps — the guardrail constrains the *delegated spender*, not the principal. This is the intended trust model.
- `maxPerTx == 0` deliberately means "no per-tx limit" (still bounded by the per-period `cap`).
- Native payout uses `call` and reverts if a *contract* recipient rejects PHRS — standard escrow/vault
  tradeoff, fine for EOA recipients on testnet.
- `block.timestamp`-based rolling windows: validator drift is seconds vs. minute/hour+ windows — safe.

## 3. Skill-package scanner-cleanliness (CertiK criteria)

| Check | Verdict |
|---|---|
| No secret reads/exfiltration | ✅ Key only as `--private-key $PRIVATE_KEY`; "never commit" warnings |
| No unauthorized network access | ✅ Only Pharos endpoints + canonical tool installers (`foundry.paradigm.xyz`, `astral.sh`/uv) shipped by the engine |
| No shell execution / filesystem abuse | ✅ Only documented Foundry commands |
| No hidden/obfuscated scripts in `assets/` | ✅ JSON config, ABIs, verbatim `.sol` (sha-matched) |
| `.env` / keys never committed | ✅ `.gitignore` excludes `.env`, `*.key`, keystores |

## 4. DoraHacks BUIDL submission text

- **Name:** Warden — Agent Treasury Spend-Guardrail
- **Vision (<256 chars):** Handing an agent your key (or an unbounded approval) risks draining everything.
  Warden gives an agent a budget, not your wallet: deposit funds and set on-chain per-period caps,
  max-per-tx, and allowlists — bounded autonomous spending on Pharos.
- **Is this an AI Agent?** No (it's a Skill; the agent is Phase 2).
- **Repo:** https://github.com/OoJae/warden-pharos (public)
- **Deployed + verified:** Warden `0x609EA2D4c4bf0B94dC6697e7455f0942Bcc1D866` (Atlantic, chain 688689)
- **Capabilities:** setPolicy, deposit/depositNative, setSpender, setAllowlisted, requestSpend, setPaused,
  withdraw, remainingAllowance/balanceOf/getPolicy
- **Why it wins:** the missing spending control-plane for agents — security-forward (a scored axis), highly
  reusable (multi-tenant, one address serves all), composes with the Aegis escrow Skill, 31 tests / 100%
  coverage, deployed+verified with a live on-chain guardrail demo.
- **Tags:** Blockchain · AI · Web3 · Agent · Onchain · AgentSkill · MCP

## 5. Verify before submitting
- [x] RPC `https://atlantic.dplabs-internal.com` working (deploy + txs succeeded).
- [ ] Run CertiK Skill Scanner on the repo URL; attach result.
- [ ] Record 2-min demo; add link.
- [ ] Fill DoraHacks BUIDL form.
