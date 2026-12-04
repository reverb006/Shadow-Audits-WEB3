# 01 — Spectra Finance Core V2 (Shadow Audit)

> **Methodology:** Independent **Blind Shadow Audit** (`bot-report.md`, `bot-report.json`, and `4naly3er-report.md` in the upstream contest repo were excluded and unread throughout review and PoC validation).

## Target Information

| Field | Details |
|---|---|
| **Protocol** | Spectra Finance Core V2 (`apwine-corev2`) |
| **Original Audit / Platform** | Code4rena — [2024-02-spectra](https://github.com/code-423n4/2024-02-spectra) *(Feb 23 – Mar 1, 2024)* |
| **Upstream Codebase Repo** | https://github.com/code-423n4/2024-02-spectra |
| **Audited Commit** | [`383202d0b84985122fe1ba53cfbbb68f18ba3986`](https://github.com/code-423n4/2024-02-spectra/tree/383202d0b84985122fe1ba53cfbbb68f18ba3986) *(Verified identical across all `src/` files and `scope.txt` to upstream `main` [`8bc1c1a`](https://github.com/code-423n4/2024-02-spectra/tree/8bc1c1a03994d8a2322739a210f4ffa95f6a91b4))* |
| **Scope** | 7 core Solidity contracts (`976` SLoC, Solidity `0.8.20`, OpenZeppelin `5.0.1`) |
| **Findings Summary** | `0 High` \| `2 Medium` \| `8 Low` *(3 Conditional)* \| `4 Informational` |
| **PoC Suite** | [`./poc/AuditValidation.t.sol`](./poc/AuditValidation.t.sol) (`11 passed; 0 failed; 0 skipped`) |

---

## Deliverables in This Folder

- [`./AUDIT_REPORT.md`](./AUDIT_REPORT.md) — Full formatted security audit report with code walkthroughs, impacts, executable PoC snippets, and recommended mitigations (all source links pinned to upstream commit `383202d`).
- [`./poc/AuditValidation.t.sol`](./poc/AuditValidation.t.sol) — Isolated Foundry PoC test suite covering the validated vulnerabilities, edge cases, and invariant checks.

---

## Findings Highlights

| ID | Severity | Summary | Location |
|---|---|---|---|
| [`[M-01]`](./AUDIT_REPORT.md#m-01-principaltoken-redemption-and-withdrawal-functions-unconditionally-revert-for-approved-spenders-breaking-eip-5095-and-third-party-integrators) | Medium | `redeem`, `withdraw`, `redeemForIBT`, and `withdrawIBT` revert whenever `_owner != msg.sender`, ignoring ERC-20 `allowance` | [`PrincipalToken.sol`](https://github.com/code-423n4/2024-02-spectra/blob/383202d0b84985122fe1ba53cfbbb68f18ba3986/src/tokens/PrincipalToken.sol#L805-L831) |
| [`[M-02]`](./AUDIT_REPORT.md#m-02-principaltokenflashloan-omits-whennotpaused-and-nonreentrant-bypassing-emergency-pause-and-allowing-mid-loan-reentrancy) | Medium | `flashLoan` omits `whenNotPaused` and `nonReentrant`, letting callers flash-borrow 100% of pooled IBTs while paused and reenter mid-callback | [`PrincipalToken.sol`](https://github.com/code-423n4/2024-02-spectra/blob/383202d0b84985122fe1ba53cfbbb68f18ba3986/src/tokens/PrincipalToken.sol#L609-L631) |
| [`[L-01]`](./AUDIT_REPORT.md#l-01-principaltokenmaxwithdraw-and-maxwithdrawibt-revert-when-paused-while-maxredeem-and-maxdeposit-return-non-zero-values) | Low | `maxWithdraw`/`maxWithdrawIBT` revert under `whenNotPaused` instead of returning `0`, while `maxRedeem` and `maxDeposit` return non-zero values | [`PrincipalToken.sol`](https://github.com/code-423n4/2024-02-spectra/blob/383202d0b84985122fe1ba53cfbbb68f18ba3986/src/tokens/PrincipalToken.sol#L441-L485) |
| [`[L-02]`](./AUDIT_REPORT.md#l-02-yieldtokenbalanceof-returns-0-at-and-after-maturity-while-totalsupply-transfer-and-transferfrom-remain-active) | Low | `YieldToken::balanceOf` returns `0` at/after maturity while `totalSupply()`, `transfer()`, and `transferFrom()` remain active | [`YieldToken.sol`](https://github.com/code-423n4/2024-02-spectra/blob/383202d0b84985122fe1ba53cfbbb68f18ba3986/src/tokens/YieldToken.sol#L121-L130) |
| [`[L-03]`](./AUDIT_REPORT.md#l-03-principaltoken_claimyield-emits-yieldclaimed-with-msgsender-as-the-receiver-instead-of-_receiver) | Low | `_claimYield` hardcodes `msg.sender` as the `receiver` field in `YieldClaimed` | [`PrincipalToken.sol`](https://github.com/code-423n4/2024-02-spectra/blob/383202d0b84985122fe1ba53cfbbb68f18ba3986/src/tokens/PrincipalToken.sol#L848-L859) |
| [`[L-04]`](./AUDIT_REPORT.md#l-04-principaltokenpreviewdeposit-and-previewdepositibt-depend-on-msgsender-via-getfeereduction-breaking-caller-independent-preview-quotes) | Low | `previewDeposit`/`previewDepositIBT` vary with `msg.sender` via `getFeeReduction` | [`PrincipalTokenUtil.sol`](https://github.com/code-423n4/2024-02-spectra/blob/383202d0b84985122fe1ba53cfbbb68f18ba3986/src/libraries/PrincipalTokenUtil.sol#L157-L170) |
| [`[L-05]`](./AUDIT_REPORT.md#l-05-ambeacon-constructor-does-not-validate-initialauthority--address0-permanently-bricking-beacon-upgrades-if-misconfigured) | Low | `AMBeacon` constructor lacks `initialAuthority != address(0)` check | [`AMBeacon.sol`](https://github.com/code-423n4/2024-02-spectra/blob/383202d0b84985122fe1ba53cfbbb68f18ba3986/src/proxy/AMBeacon.sol#L39-L41) |
| `[L-06]` – `[L-08]` | Low *(Conditional)* | Negative-yield 256-bit pre-division multiplication overflow, dust `updateYield` rounding griefing, and tiered IBT withdrawal-fee reverts | [`AUDIT_REPORT.md`](./AUDIT_REPORT.md#l-06-principaltokenutil_computeyield-multiplies-ibtofptinray--_oldibtrate---_ibtrate-before-1e27-division-during-negative-yield-causing-arithmetic-overflow-dos-at-extreme-scales) |
| `[I-01]` – `[I-04]` | Informational | `withdraw` CEI/outside-`nonReentrant` ordering, PT/YT parity invariant doc mismatch, `SAFETY_BOUND` dust loss, and `claimRewards` / `Factory::deployAll` hygiene | [`AUDIT_REPORT.md`](./AUDIT_REPORT.md#informational) |

---

## Reproducing PoCs Against the Upstream Codebase

Since the Spectra codebase is **not** duplicated inside this portfolio repository, you can reproduce all 11 Foundry PoCs directly against the official Code4rena repository:

```bash
# 1. Clone the official Code4rena contest repository at the audited commit
git clone https://github.com/code-423n4/2024-02-spectra.git
cd 2024-02-spectra
git checkout 383202d0b84985122fe1ba53cfbbb68f18ba3986
git submodule update --init --recursive

# 2. Copy the PoC suite from this repository into an isolated test directory
mkdir -p audit-tests
cp /path/to/Shadow-Audits-/01-spectra-finance-core-v2/poc/AuditValidation.t.sol audit-tests/

# 3. Execute all 11 Foundry PoCs locally (no live RPC key needed)
DEPLOYMENT_NETWORK=GOERLI FOUNDRY_TEST=audit-tests forge test --match-path audit-tests/AuditValidation.t.sol -vv
```

Expected output:

```text
Suite result: ok. 11 passed; 0 failed; 0 skipped
```
