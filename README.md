# Smart Contract Shadow Audits

Independent **blind shadow security audits** and executable **Foundry Proofs of Concept (PoCs)** on real DeFi protocols by [`reverb006`](https://github.com/reverb006).

> **Why Blind Shadow Audits?**  
> Each protocol is audited from the source code alone—before consulting automated bot reports, judge findings, or post-audit disclosures—to demonstrate genuine, reproducible bug-hunting methodology, specification compliance auditing, and Foundry PoC craftsmanship.

---

## Repository Structure

This repository intentionally stores **only audit reports, methodology summaries, and standalone Foundry PoC suites**—never duplicated target codebases. Every report pins exact file and line links directly to the original upstream contest repository and commit hash.

```text
Shadow-Audits-/
├── README.md                              # Portfolio overview, index table, and PoC instructions
├── .gitignore                             # Clean ignores for OS, editor, and Foundry artifacts
└── 01-spectra-finance-core-v2/            # Audit #01: Spectra Finance Core V2 (Code4rena)
    ├── README.md                          # Engagement scope, upstream commit verification & run steps
    ├── AUDIT_REPORT.md                    # Complete formatted report (pinned to upstream code & PoCs)
    └── poc/
        └── AuditValidation.t.sol          # Self-contained Foundry PoC suite (11/11 passing tests)
```

---

## Completed Shadow Audits

| # | Protocol | Contest / Source | Target Codebase & Audited Commit | Scoped SLoC | Findings (`H / M / L / I`) | Report & PoCs |
|---:|---|---|---|---:|---|---|
| `01` | **Spectra Finance Core V2** *(PT/YT Yield Stripping & ERC-4626/5095 Vaults)* | Code4rena *(Feb 2024)* | [`code-423n4/2024-02-spectra`](https://github.com/code-423n4/2024-02-spectra) @ [`383202d`](https://github.com/code-423n4/2024-02-spectra/tree/383202d0b84985122fe1ba53cfbbb68f18ba3986) | `976` *(7 files)* | `0H / 2M / 8L* / 4I` *(3 conditional)* | [Overview](./01-spectra-finance-core-v2/README.md) · [Audit Report](./01-spectra-finance-core-v2/AUDIT_REPORT.md) · [PoC Suite](./01-spectra-finance-core-v2/poc/AuditValidation.t.sol) |

---

## Audit Methodology

Every audit in this repository follows a structured, evidence-first workflow:

1. **Architecture & User-Flow Mapping:** Trace external entry points, asset custody, role permissions (`AccessManager` / governance), and normal-user/integrator call sequences.
2. **Specification & Standards Compliance:** Verify normative `MUST` / `MUST NOT` requirements across applicable EIPs/ERCs (e.g., ERC-20, ERC-2612, ERC-3156, ERC-4626, ERC-5095, ERC-1967, ERC-7201).
3. **Adversarial Deep Dive:** Analyze precision/rounding boundaries, negative-yield solvency, pause & reentrancy surfaces, proxy upgrade safety, and cross-contract callbacks.
4. **Foundry PoC Verification:** Validate every actionable finding and edge-case hypothesis locally with reproducible Foundry tests before publication, strictly separating confirmed issues from conditional edge cases.

---

## Reproducing PoCs

Each audit directory includes standalone Foundry tests designed to run inside a clean checkout of the linked upstream contest repository:

```bash
# Example: Audit #01 (Spectra Finance Core V2)
git clone https://github.com/code-423n4/2024-02-spectra.git
cd 2024-02-spectra
git checkout 383202d0b84985122fe1ba53cfbbb68f18ba3986
git submodule update --init --recursive

mkdir -p audit-tests
cp /path/to/Shadow-Audits-/01-spectra-finance-core-v2/poc/AuditValidation.t.sol audit-tests/

DEPLOYMENT_NETWORK=GOERLI FOUNDRY_TEST=audit-tests forge test --match-path audit-tests/AuditValidation.t.sol -vv
```
