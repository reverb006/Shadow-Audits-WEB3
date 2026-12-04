# Spectra Finance Core V2 — Security Audit Report

> **Audit Type:** Independent Blind Shadow Audit *(contest `bot-report.md`, `bot-report.json`, and `4naly3er-report.md` were excluded and left unread)*  
> **Target Platform & Contest:** Code4rena — [2024-02-spectra](https://github.com/code-423n4/2024-02-spectra) *(Feb 23 – Mar 1, 2024)*  
> **Audited Commit:** [`383202d0b84985122fe1ba53cfbbb68f18ba3986`](https://github.com/code-423n4/2024-02-spectra/tree/383202d0b84985122fe1ba53cfbbb68f18ba3986) *(Verified byte-for-byte identical across all `src/` contracts and `scope.txt` to upstream `main` at [`8bc1c1a`](https://github.com/code-423n4/2024-02-spectra/tree/8bc1c1a03994d8a2322739a210f4ffa95f6a91b4))*  
> **Auditor:** [`reverb006`](https://github.com/reverb006) | **Report Date:** December 4, 2026  
> **Executable PoC Suite:** [`./poc/AuditValidation.t.sol`](./poc/AuditValidation.t.sol) (`11 passed; 0 failed; 0 skipped`)

---

# Table of Contents
- [Table of Contents](#table-of-contents)
- [Protocol Summary](#protocol-summary)
- [Disclaimer](#disclaimer)
- [Risk Classification](#risk-classification)
- [Audit Details](#audit-details)
  - [Scope](#scope)
  - [Roles](#roles)
- [Executive Summary](#executive-summary)
  - [Issues found](#issues-found)
- [Findings](#findings)
- [High](#high)
- [Medium](#medium)
  - [\[M-01\] `PrincipalToken` redemption and withdrawal functions unconditionally revert for approved spenders, breaking EIP-5095 and third-party integrators](#m-01-principaltoken-redemption-and-withdrawal-functions-unconditionally-revert-for-approved-spenders-breaking-eip-5095-and-third-party-integrators)
  - [\[M-02\] `PrincipalToken::flashLoan` omits `whenNotPaused` and `nonReentrant`, bypassing emergency pause and allowing mid-loan reentrancy](#m-02-principaltokenflashloan-omits-whennotpaused-and-nonreentrant-bypassing-emergency-pause-and-allowing-mid-loan-reentrancy)
- [Low](#low)
  - [\[L-01\] `PrincipalToken::maxWithdraw` and `maxWithdrawIBT` revert when paused while `maxRedeem` and `maxDeposit` return non-zero values](#l-01-principaltokenmaxwithdraw-and-maxwithdrawibt-revert-when-paused-while-maxredeem-and-maxdeposit-return-non-zero-values)
  - [\[L-02\] `YieldToken::balanceOf` returns `0` at and after maturity while `totalSupply`, `transfer`, and `transferFrom` remain active](#l-02-yieldtokenbalanceof-returns-0-at-and-after-maturity-while-totalsupply-transfer-and-transferfrom-remain-active)
  - [\[L-03\] `PrincipalToken::_claimYield` emits `YieldClaimed` with `msg.sender` as the `receiver` instead of `_receiver`](#l-03-principaltoken_claimyield-emits-yieldclaimed-with-msgsender-as-the-receiver-instead-of-_receiver)
  - [\[L-04\] `PrincipalToken::previewDeposit` and `previewDepositIBT` depend on `msg.sender` via `getFeeReduction`, breaking caller-independent preview quotes](#l-04-principaltokenpreviewdeposit-and-previewdepositibt-depend-on-msgsender-via-getfeereduction-breaking-caller-independent-preview-quotes)
  - [\[L-05\] `AMBeacon` constructor does not validate `initialAuthority != address(0)`, permanently bricking beacon upgrades if misconfigured](#l-05-ambeacon-constructor-does-not-validate-initialauthority--address0-permanently-bricking-beacon-upgrades-if-misconfigured)
  - [\[L-06\] `PrincipalTokenUtil::_computeYield` multiplies `ibtOfPTInRay * (_oldIBTRate - _ibtRate)` before `1e27` division during negative yield, causing arithmetic overflow DoS at extreme scales](#l-06-principaltokenutil_computeyield-multiplies-ibtofptinray--_oldibtrate---_ibtrate-before-1e27-division-during-negative-yield-causing-arithmetic-overflow-dos-at-extreme-scales)
  - [\[L-07\] Permissionless `PrincipalToken::updateYield` enables dust-rounding griefing across tiny positive rate ticks on minimal deposits](#l-07-permissionless-principaltokenupdateyield-enables-dust-rounding-griefing-across-tiny-positive-rate-ticks-on-minimal-deposits)
  - [\[L-08\] Asymmetric or tiered withdrawal fees on external ERC-4626 IBTs can revert `PrincipalToken::withdraw(maxWithdraw(owner))`](#l-08-asymmetric-or-tiered-withdrawal-fees-on-external-erc-4626-ibts-can-revert-principaltokenwithdrawmaxwithdrawowner)
- [Informational](#informational)
  - [\[I-01\] `PrincipalToken::withdraw` performs external `ibt.withdraw` transfer before burning shares and outside `nonReentrant`](#i-01-principaltokenwithdraw-performs-external-ibtwithdraw-transfer-before-burning-shares-and-outside-nonreentrant)
  - [\[I-02\] `YieldToken::burn` and post-maturity redemptions break the documented `PT.totalSupply == YT.totalSupply` invariant](#i-02-yieldtokenburn-and-post-maturity-redemptions-break-the-documented-pttotalsupply--yttotalsupply-invariant)
  - [\[I-03\] `PrincipalTokenUtil::_computeYield` drops positive net yield below `SAFETY_BOUND` (`100` wei) after a negative IBT rate move](#i-03-principaltokenutil_computeyield-drops-positive-net-yield-below-safety_bound-100-wei-after-a-negative-ibt-rate-move)
  - [\[I-04\] `PrincipalToken::claimRewards` omits a `code.length > 0` check on `rewardsProxy` and `Factory::deployAll` omits rewards role wiring](#i-04-principaltokenclaimrewards-omits-a-codelength--0-check-on-rewardsproxy-and-factorydeployall-omits-rewards-role-wiring)
- [Gas](#gas)

---

# Protocol Summary

Spectra Finance Core V2 is an interest rate derivatives protocol that tokenizes any compliant, non-ERC-777 **ERC-4626 Interest Bearing Token (IBT)** (`6`–`18` decimals) into two fixed-maturity ERC-20 tokens:

1. **Principal Token (`PrincipalToken.sol`):** An EIP-5095 / EIP-2612 vault token representing the holder's right to redeem principal at or after `maturity()`. If the underlying IBT loses value (`ibtRate` drops), `ptRate` steps down monotonically (`ptRate * newIBTRate / oldIBTRate`) so total PT claims never exceed vault reserves. `PrincipalToken` custodies all pooled IBT shares, tracks yield accruals, collects tokenization/yield/flash-loan fees, and acts as an ERC-3156 flash lender over its idle IBT balance.
2. **Yield Token (`YieldToken.sol`):** An ERC-20 / EIP-2612 token minted `1:1` with PT on deposit that routes every transfer/burn through `PrincipalToken.beforeYtTransfer` / `updateYield` so holders can claim positive accrued yield (`claimYield` / `claimYieldInIBT`). Before maturity, redeeming/withdrawing PT requires burning an equal amount of YT; at or after maturity, only PT is burned while YT retains claimable pre-expiry yield.
3. **Proxy Infrastructure (`AMBeacon.sol`, `AMProxyAdmin.sol`, `AMTransparentUpgradeableProxy.sol`):** Modified OpenZeppelin v5.0.1 upgradeable proxies replacing `Ownable` with centralized `AccessManager` (`AccessManaged`) role governance.

---

# Disclaimer

An independent security review makes every effort to identify as many vulnerabilities and standards deviations in the scoped code as possible within a time-boxed review, but holds no responsibility for future behavior of the contracts or deployments. A security audit is not an endorsement of the underlying business, external IBT integrations, or economic design. This review was conducted independently as a blind shadow audit on [`code-423n4/2024-02-spectra`](https://github.com/code-423n4/2024-02-spectra) at commit `383202d` under the sponsor-documented trust assumptions in the upstream [`README.md`](https://github.com/code-423n4/2024-02-spectra/blob/383202d0b84985122fe1ba53cfbbb68f18ba3986/README.md#L26-L49) (compliant non-ERC-777 ERC-4626 IBTs and trusted `AccessManager` DAO roles), without running live Goerli fork suites (`GOERLI_RPC_URL` not configured).

---

# Risk Classification

|            |        | Impact |        |     |
| ---------- | ------ | ------ | ------ | --- |
|            |        | High   | Medium | Low |
|            | High   | H      | H/M    | M   |
| Likelihood | Medium | H/M    | M      | M/L |
|            | Low    | M      | M/L    | L   |

Severity follows standard [CodeHawks](https://docs.codehawks.com/hawks-auditors/how-to-evaluate-a-finding-severity) impact/likelihood matrix conventions, separating confirmed issues from conditional edge cases and informational observations.

---

# Audit Details

## Scope

In-scope files from upstream [`scope.txt`](https://github.com/code-423n4/2024-02-spectra/blob/383202d0b84985122fe1ba53cfbbb68f18ba3986/scope.txt) and SLoC counts from [`README.md`](https://github.com/code-423n4/2024-02-spectra/blob/383202d0b84985122fe1ba53cfbbb68f18ba3986/README.md#L85-L96) (`Solidity 0.8.20`, OpenZeppelin `5.0.1`):

| Contract | SLoC | Purpose | Upstream Source |
|---|---:|---|---|
| `src/proxy/AMBeacon.sol` | 24 | AccessManager-backed beacon for PT/YT `BeaconProxy` upgrades | [`AMBeacon.sol`](https://github.com/code-423n4/2024-02-spectra/blob/383202d0b84985122fe1ba53cfbbb68f18ba3986/src/proxy/AMBeacon.sol) |
| `src/proxy/AMProxyAdmin.sol` | 14 | AccessManager-backed admin for transparent proxies | [`AMProxyAdmin.sol`](https://github.com/code-423n4/2024-02-spectra/blob/383202d0b84985122fe1ba53cfbbb68f18ba3986/src/proxy/AMProxyAdmin.sol) |
| `src/proxy/AMTransparentUpgradeableProxy.sol` | 42 | Transparent proxy isolating `AMProxyAdmin` calls | [`AMTransparentUpgradeableProxy.sol`](https://github.com/code-423n4/2024-02-spectra/blob/383202d0b84985122fe1ba53cfbbb68f18ba3986/src/proxy/AMTransparentUpgradeableProxy.sol) |
| `src/tokens/PrincipalToken.sol` | 649 | Core PT/EIP-5095 vault, yield tracker, and ERC-3156 flash lender | [`PrincipalToken.sol`](https://github.com/code-423n4/2024-02-spectra/blob/383202d0b84985122fe1ba53cfbbb68f18ba3986/src/tokens/PrincipalToken.sol) |
| `src/tokens/YieldToken.sol` | 73 | Yield-tracking ERC-20 / ERC-2612 companion token | [`YieldToken.sol`](https://github.com/code-423n4/2024-02-spectra/blob/383202d0b84985122fe1ba53cfbbb68f18ba3986/src/tokens/YieldToken.sol) |
| `src/libraries/PrincipalTokenUtil.sol` | 142 | Yield, decimal, and fee math library | [`PrincipalTokenUtil.sol`](https://github.com/code-423n4/2024-02-spectra/blob/383202d0b84985122fe1ba53cfbbb68f18ba3986/src/libraries/PrincipalTokenUtil.sol) |
| `src/libraries/RayMath.sol` | 32 | Fixed-point `1e27` Ray decimal conversion helpers | [`RayMath.sol`](https://github.com/code-423n4/2024-02-spectra/blob/383202d0b84985122fe1ba53cfbbb68f18ba3986/src/libraries/RayMath.sol) |
| **Total Scoped** | **976** | **7 Core Contracts** | |

Out-of-scope periphery (`Factory.sol`, `Registry.sol`, `Router.sol`, `Dispatcher.sol`, `RateOracle.sol`, interfaces, mocks, deployment scripts) was inspected for context and trust-boundary analysis.

## Roles

Roles defined via OpenZeppelin `AccessManager` in [`src/libraries/Roles.sol`](https://github.com/code-423n4/2024-02-spectra/blob/383202d0b84985122fe1ba53cfbbb68f18ba3986/src/libraries/Roles.sol#L5-L13):

| Role Constant | Role ID | Capabilities |
|---|---:|---|
| `ADMIN_ROLE` | `0` | Super admin on `AccessManager`; grants/revokes roles and manages unassigned restricted selectors |
| `UPGRADE_ROLE` | `1` | Upgrades `AMBeacon` (`upgradeTo`) and `AMProxyAdmin` (`upgradeAndCall`) implementations |
| `PAUSER_ROLE` | `2` | Calls `PrincipalToken::pause()` and `unPause()` |
| `FEE_SETTER_ROLE` | `3` | Configures tokenization, yield, and flash-loan fees and per-PT/user reductions in `Registry` |
| `REGISTRY_ROLE` | `4` | Registers deployed `PrincipalToken`s and beacons in `Registry` |
| `REWARDS_HARVESTER_ROLE` | `5` | Calls `PrincipalToken::claimRewards(bytes)` (`delegatecall` to configured `rewardsProxy`) |
| `REWARDS_PROXY_SETTER_ROLE` | `6` | Calls `PrincipalToken::setRewardsProxy(address)` |

---

# Executive Summary

All 7 scoped contracts were read line-by-line and validated against local unit/fuzz tests and 11 isolated Foundry PoCs in [`./poc/AuditValidation.t.sol`](./poc/AuditValidation.t.sol) (`11 passed; 0 failed; 0 skipped`). No critical direct fund-theft vulnerability was identified inside the 7 scoped contracts under the stated trust model (`compliant non-ERC-777 ERC-4626 IBT`, trusted DAO roles). However, we identified **2 Medium**, **8 Low** (including **3 conditional** items), and **4 Informational** findings covering EIP-5095/ERC-20 standards breaks, `flashLoan` pause/reentrancy omissions, event/preview defects, arithmetic/rounding edge cases, and CEI/invariant discrepancies.

## Issues found

| ID | Severity | Title | Verification |
|---|---|---|---|
| [`[M-01]`](#m-01-principaltoken-redemption-and-withdrawal-functions-unconditionally-revert-for-approved-spenders-breaking-eip-5095-and-third-party-integrators) | Medium | `PrincipalToken` redemption and withdrawal functions unconditionally revert for approved spenders (`_owner != msg.sender`), breaking EIP-5095 and third-party integrators | PoC Passed |
| [`[M-02]`](#m-02-principaltokenflashloan-omits-whennotpaused-and-nonreentrant-bypassing-emergency-pause-and-allowing-mid-loan-reentrancy) | Medium | `PrincipalToken::flashLoan` omits `whenNotPaused` and `nonReentrant`, bypassing emergency pause and allowing mid-loan reentrancy | PoC Passed |
| [`[L-01]`](#l-01-principaltokenmaxwithdraw-and-maxwithdrawibt-revert-when-paused-while-maxredeem-and-maxdeposit-return-non-zero-values) | Low | `PrincipalToken::maxWithdraw` and `maxWithdrawIBT` revert when paused while `maxRedeem` and `maxDeposit` return non-zero values | PoC Passed |
| [`[L-02]`](#l-02-yieldtokenbalanceof-returns-0-at-and-after-maturity-while-totalsupply-transfer-and-transferfrom-remain-active) | Low | `YieldToken::balanceOf` returns `0` at and after maturity while `totalSupply`, `transfer`, and `transferFrom` remain active | PoC Passed |
| [`[L-03]`](#l-03-principaltoken_claimyield-emits-yieldclaimed-with-msgsender-as-the-receiver-instead-of-_receiver) | Low | `PrincipalToken::_claimYield` emits `YieldClaimed` with `msg.sender` as the `receiver` instead of `_receiver` | PoC Passed |
| [`[L-04]`](#l-04-principaltokenpreviewdeposit-and-previewdepositibt-depend-on-msgsender-via-getfeereduction-breaking-caller-independent-preview-quotes) | Low | `PrincipalToken::previewDeposit` and `previewDepositIBT` depend on `msg.sender` via `getFeeReduction`, breaking caller-independent preview quotes | PoC Passed |
| [`[L-05]`](#l-05-ambeacon-constructor-does-not-validate-initialauthority--address0-permanently-bricking-beacon-upgrades-if-misconfigured) | Low | `AMBeacon` constructor does not validate `initialAuthority != address(0)`, permanently bricking beacon upgrades if misconfigured | PoC Passed |
| [`[L-06]`](#l-06-principaltokenutil_computeyield-multiplies-ibtofptinray--_oldibtrate---_ibtrate-before-1e27-division-during-negative-yield-causing-arithmetic-overflow-dos-at-extreme-scales) | Low *(Conditional)* | `PrincipalTokenUtil::_computeYield` multiplies `ibtOfPTInRay * (_oldIBTRate - _ibtRate)` before `1e27` division during negative yield, causing arithmetic overflow DoS at extreme scales | PoC Passed |
| [`[L-07]`](#l-07-permissionless-principaltokenupdateyield-enables-dust-rounding-griefing-across-tiny-positive-rate-ticks-on-minimal-deposits) | Low *(Conditional)* | Permissionless `PrincipalToken::updateYield` enables dust-rounding griefing across tiny positive rate ticks on minimal deposits | PoC Passed |
| [`[L-08]`](#l-08-asymmetric-or-tiered-withdrawal-fees-on-external-erc-4626-ibts-can-revert-principaltokenwithdrawmaxwithdrawowner) | Low *(Conditional)* | Asymmetric or tiered withdrawal fees on external ERC-4626 IBTs can revert `PrincipalToken::withdraw(maxWithdraw(owner))` | Source Trace |
| [`[I-01]`](#i-01-principaltokenwithdraw-performs-external-ibtwithdraw-transfer-before-burning-shares-and-outside-nonreentrant) | Informational | `PrincipalToken::withdraw` performs external `ibt.withdraw` transfer before burning shares and outside `nonReentrant` | PoC Passed |
| [`[I-02]`](#i-02-yieldtokenburn-and-post-maturity-redemptions-break-the-documented-pttotalsupply--yttotalsupply-invariant) | Informational | `YieldToken::burn` and post-maturity redemptions break the documented `PT.totalSupply == YT.totalSupply` invariant | PoC Passed |
| [`[I-03]`](#i-03-principaltokenutil_computeyield-drops-positive-net-yield-below-safety_bound-100-wei-after-a-negative-ibt-rate-move) | Informational | `PrincipalTokenUtil::_computeYield` drops positive net yield below `SAFETY_BOUND` (`100` wei) after a negative IBT rate move | Source Trace |
| [`[I-04]`](#i-04-principaltokenclaimrewards-omits-a-codelength--0-check-on-rewardsproxy-and-factorydeployall-omits-rewards-role-wiring) | Informational | `PrincipalToken::claimRewards` omits a `code.length > 0` check on `rewardsProxy` and `Factory::deployAll` omits rewards role wiring | Source Trace |

---

# Findings

# High

None. Under the protocol's stated assumptions (compliant non-ERC-777 ERC-4626 IBTs and trusted `AccessManager` DAO governance), no high-severity direct fund-drain vulnerability was found in the 7 in-scope contracts.

---

# Medium

### [M-01] `PrincipalToken` redemption and withdrawal functions unconditionally revert for approved spenders, breaking EIP-5095 and third-party integrators

**Description**
Both internal guards used by [`PrincipalToken::redeem`](https://github.com/code-423n4/2024-02-spectra/blob/383202d0b84985122fe1ba53cfbbb68f18ba3986/src/tokens/PrincipalToken.sol#L229-L250), [`redeemForIBT`](https://github.com/code-423n4/2024-02-spectra/blob/383202d0b84985122fe1ba53cfbbb68f18ba3986/src/tokens/PrincipalToken.sol#L253-L275), [`withdraw`](https://github.com/code-423n4/2024-02-spectra/blob/383202d0b84985122fe1ba53cfbbb68f18ba3986/src/tokens/PrincipalToken.sol#L278-L300), and [`withdrawIBT`](https://github.com/code-423n4/2024-02-spectra/blob/383202d0b84985122fe1ba53cfbbb68f18ba3986/src/tokens/PrincipalToken.sol#L303-L326) unconditionally reject any caller where `_owner != msg.sender`, ignoring ERC-20 `allowance(owner, msg.sender)`:

```solidity
// src/tokens/PrincipalToken.sol#L805-L808 (_beforeRedeem)
function _beforeRedeem(uint256 _shares, address _owner) internal nonReentrant whenNotPaused {
    if (_owner != msg.sender) {
        revert UnauthorizedCaller();
    }
```

```solidity
// src/tokens/PrincipalToken.sol#L828-L831 (_beforeWithdraw)
function _beforeWithdraw(uint256 _assets, address _owner) internal whenNotPaused nonReentrant {
    if (_owner != msg.sender) {
        revert UnauthorizedCaller();
    }
```

This rejection occurs both **before maturity** (when both PT and YT must be burned) and **at or after maturity** (when only PT is burned). Notably, [`README.md`](https://github.com/code-423n4/2024-02-spectra/blob/383202d0b84985122fe1ba53cfbbb68f18ba3986/README.md#L123-L125) and [`README.md`](https://github.com/code-423n4/2024-02-spectra/blob/383202d0b84985122fe1ba53cfbbb68f18ba3986/README.md#L152-L155) explicitly claim EIP-5095 compliance, where `redeem` and `withdraw` `MUST` support burning shares from `owner` when `msg.sender` has EIP-20 allowance. The existing property test [`PTPropertyCheck.t.sol`](https://github.com/code-423n4/2024-02-spectra/blob/383202d0b84985122fe1ba53cfbbb68f18ba3986/test/ERC5095/PTPropertyCheck.t.sol#L120-L144) missed this because it invokes `prop_withdraw_5095` and `prop_redeem_5095` strictly with `caller == owner`, bypassing the allowance check in [`ERC5095Checker.t.sol`](https://github.com/code-423n4/2024-02-spectra/blob/383202d0b84985122fe1ba53cfbbb68f18ba3986/test/ERC5095/ERC5095Checker.t.sol#L122-L128).

**Impact**
1. **EIP-5095 Non-Compliance:** Any delegated `redeem(shares, receiver, owner)` or `withdraw(assets, receiver, owner)` fails permanently, violating EIP-5095's normative `allowance` requirement.
2. **Broken Third-Party Integrations & Gas Overhead:** Meta-transaction relayers, aggregators, collateralized lending liquidators, and smart vaults holding user `approve()` or EIP-2612 `permit()` authorizations cannot settle PT positions directly via `redeem`/`withdraw`. Integrators are forced to work around the defect by first calling `transferFrom` to move PT (and YT before expiry) into their own contract (as Spectra's own `Router` does), adding extra external transfers and storage writes.

**Proof of Concepts**
Executed in [`./poc/AuditValidation.t.sol`](./poc/AuditValidation.t.sol#L168-L195) (`test_ERC5095_RedeemAndWithdrawIgnoreAllowanceEvenAfterExpiry` — `1 passed; 0 failed`):

```solidity
function test_ERC5095_RedeemAndWithdrawIgnoreAllowanceEvenAfterExpiry() public {
    uint256 shares = _depositAs(alice, 100e18);

    vm.startPrank(alice);
    pt.approve(bob, shares);
    yt.approve(bob, shares);
    vm.stopPrank();

    // Before expiry: reverts with UnauthorizedCaller
    vm.prank(bob);
    vm.expectRevert(IPrincipalToken.UnauthorizedCaller.selector);
    pt.redeem(shares, bob, alice);

    vm.prank(bob);
    vm.expectRevert(IPrincipalToken.UnauthorizedCaller.selector);
    pt.withdraw(50e18, bob, alice);

    // After expiry: YT is no longer needed, yet approved spender still cannot redeem/withdraw
    vm.warp(pt.maturity() + 1);

    vm.prank(bob);
    vm.expectRevert(IPrincipalToken.UnauthorizedCaller.selector);
    pt.redeem(shares, bob, alice);

    vm.prank(bob);
    vm.expectRevert(IPrincipalToken.UnauthorizedCaller.selector);
    pt.withdraw(50e18, bob, alice);
}
```

**Recommended mitigation**
Support ERC-20 `allowance` when `msg.sender != owner`:
- **At or after maturity:** Spend `shares` from `allowance(owner, msg.sender)` via `_spendAllowance(owner, msg.sender, shares)`.
- **Before maturity:** Either require and spend `shares` of allowance on both `PrincipalToken` and `YieldToken` (adding a PT-callable `burnFromWithoutUpdate` or verifying both allowances), or explicitly document in NatSpec and `README.md` that pre-maturity delegated exits require transferring PT/YT first while enabling full EIP-5095 allowance support post-maturity.

---

### [M-02] `PrincipalToken::flashLoan` omits `whenNotPaused` and `nonReentrant`, bypassing emergency pause and allowing mid-loan reentrancy

**Description**
Unlike `deposit`, `depositIBT`, `redeem`, `redeemForIBT`, `withdraw`, and `withdrawIBT`—all of which enforce `whenNotPaused` and `nonReentrant`—[`PrincipalToken::flashLoan`](https://github.com/code-423n4/2024-02-spectra/blob/383202d0b84985122fe1ba53cfbbb68f18ba3986/src/tokens/PrincipalToken.sol#L609-L631) and [`maxFlashLoan`](https://github.com/code-423n4/2024-02-spectra/blob/383202d0b84985122fe1ba53cfbbb68f18ba3986/src/tokens/PrincipalToken.sol#L583-L589) contain neither modifier:

```solidity
// src/tokens/PrincipalToken.sol#L609-L631
function flashLoan(
    IERC3156FlashBorrower _receiver,
    address _token,
    uint256 _amount,
    bytes calldata _data
) external override returns (bool) {
    if (_amount > maxFlashLoan(_token)) revert FlashLoanExceedsMaxAmount();

    uint256 fee = flashFee(_token, _amount);
    _updateFees(fee);

    // Initiate the flash loan by lending the requested IBT amount
    IERC20(ibt).safeTransfer(address(_receiver), _amount);

    // Execute the flash loan
    if (_receiver.onFlashLoan(msg.sender, _token, _amount, fee, _data) != ON_FLASH_LOAN)
        revert FlashLoanCallbackFailed();

    // Repay the debt + fee
    IERC20(ibt).safeTransferFrom(address(_receiver), address(this), _amount + fee);

    return true;
}
```

Additionally, `_updateFees(fee)` updates `unclaimedFeesInIBT` and `totalFeesInIBT` before the callback transfers IBT back to `PrincipalToken`.

**Impact**
1. **Emergency Pause Bypass:** If `PAUSER_ROLE` pauses `PrincipalToken` due to an anomaly in the underlying IBT vault or protocol accounting, depositors and PT holders are halted, yet anyone can still call `flashLoan` to extract 100% of `PrincipalToken`'s pooled IBT reserves mid-transaction (`maxFlashLoan(ibt) == IERC4626(ibt).balanceOf(address(pt))`).
2. **Unprotected Mid-Loan Reentrancy:** Because `nonReentrant` is absent on `flashLoan`, an arbitrary `IERC3156FlashBorrower` can reenter `PrincipalToken` (`depositIBT`, `updateYield`, `storeRatesAtExpiry`, `claimYield`, `redeem`, nested `flashLoan`) during `onFlashLoan` while 100% of `PrincipalToken`'s IBT reserves sit outside the contract. Should an integrated IBT allow flash-loan-size redemptions/interactions to shift its share conversion rate (`ibt.previewRedeem(ibtUnit)`), an attacker could transiently alter `ibtRate` / `ptRate` during `onFlashLoan` and lock or distort `updateYield` / `storeRatesAtExpiry` / `deposit` pricing before returning the IBT. *(Under standard non-manipulable, constant-rate ERC-4626 IBTs, final repayment via `safeTransferFrom` prevents direct unbacked IBT theft.)*

**Proof of Concepts**
Executed in [`./poc/AuditValidation.t.sol`](./poc/AuditValidation.t.sol#L219-L240) (`test_FlashLoanBypassesPauseAndAllowsReentrancy` — `1 passed; 0 failed`):

```solidity
contract ReentrantFlashBorrower is IERC3156FlashBorrower {
    bytes32 private constant ON_FLASH_LOAN = keccak256("ERC3156FlashBorrower.onFlashLoan");
    bool public reenteredDeposit;

    function onFlashLoan(
        address,
        address token,
        uint256 amount,
        uint256 fee,
        bytes calldata data
    ) external override returns (bytes32) {
        bool tryReenter = abi.decode(data, (bool));
        if (tryReenter && amount > 1e18) {
            IERC20(token).approve(msg.sender, 1e18);
            IPrincipalToken(msg.sender).depositIBT(1e18, address(this));
            reenteredDeposit = true;
        }
        IERC20(token).approve(msg.sender, amount + fee);
        return ON_FLASH_LOAN;
    }
}

function test_FlashLoanBypassesPauseAndAllowsReentrancy() public {
    _depositAs(alice, 100e18);
    ReentrantFlashBorrower borrower = new ReentrantFlashBorrower();

    underlying.mint(address(borrower), 1e18);
    vm.startPrank(address(borrower));
    underlying.approve(address(ibt), 1e18);
    ibt.deposit(1e18, address(borrower));
    vm.stopPrank();

    assertTrue(pt.flashLoan(borrower, address(ibt), 50e18, abi.encode(true)));
    assertTrue(borrower.reenteredDeposit());
    assertEq(pt.balanceOf(address(borrower)), 1e18);

    // Pause PrincipalToken and verify flashLoan still executes
    vm.prank(scriptAdmin);
    pt.pause();
    assertTrue(pt.paused());
    assertTrue(pt.flashLoan(borrower, address(ibt), 50e18, abi.encode(false)));
}
```

**Recommended mitigation**
Add `whenNotPaused` and `nonReentrant` to `PrincipalToken::flashLoan`, update `unclaimedFeesInIBT`/`totalFeesInIBT` only after repayment completes, and return `0` in `maxFlashLoan` when `paused()` is `true`:

```solidity
function maxFlashLoan(address _token) public view override returns (uint256) {
    if (_token != ibt || paused()) {
        return 0;
    }
    return IERC4626(ibt).balanceOf(address(this));
}

function flashLoan(
    IERC3156FlashBorrower _receiver,
    address _token,
    uint256 _amount,
    bytes calldata _data
) external override whenNotPaused nonReentrant returns (bool) {
    if (_amount > maxFlashLoan(_token)) revert FlashLoanExceedsMaxAmount();
    uint256 fee = flashFee(_token, _amount);

    IERC20(ibt).safeTransfer(address(_receiver), _amount);
    if (_receiver.onFlashLoan(msg.sender, _token, _amount, fee, _data) != ON_FLASH_LOAN)
        revert FlashLoanCallbackFailed();
    IERC20(ibt).safeTransferFrom(address(_receiver), address(this), _amount + fee);

    _updateFees(fee);
    return true;
}
```

---

# Low

### [L-01] `PrincipalToken::maxWithdraw` and `maxWithdrawIBT` revert when paused while `maxRedeem` and `maxDeposit` return non-zero values

**Description**
[`PrincipalToken::maxWithdraw`](https://github.com/code-423n4/2024-02-spectra/blob/383202d0b84985122fe1ba53cfbbb68f18ba3986/src/tokens/PrincipalToken.sol#L460-L462) and [`maxWithdrawIBT`](https://github.com/code-423n4/2024-02-spectra/blob/383202d0b84985122fe1ba53cfbbb68f18ba3986/src/tokens/PrincipalToken.sol#L466-L468) are decorated with `whenNotPaused`, whereas [`maxRedeem`](https://github.com/code-423n4/2024-02-spectra/blob/383202d0b84985122fe1ba53cfbbb68f18ba3986/src/tokens/PrincipalToken.sol#L483-L485) and [`maxDeposit`](https://github.com/code-423n4/2024-02-spectra/blob/383202d0b84985122fe1ba53cfbbb68f18ba3986/src/tokens/PrincipalToken.sol#L441-L443) omit pause/expiry checks:

```solidity
// src/tokens/PrincipalToken.sol#L441-L485
function maxDeposit(address) external pure override returns (uint256) {
    return type(uint256).max;
}
...
function maxWithdraw(address owner) public view override whenNotPaused returns (uint256) {
    return convertToUnderlying(_maxBurnable(owner));
}
...
function maxRedeem(address owner) public view override returns (uint256) {
    return _maxBurnable(owner);
}
```

**Impact**
Violates EIP-5095 `maxWithdraw` (`MUST NOT revert`, `MUST return 0` if withdrawal is disabled) and `maxRedeem` (`MUST return 0` if redemption is disabled), as well as standard vault expectations for `maxDeposit` when paused or expired. Aggregators, front-ends, and automated strategies querying `maxWithdraw(user)` while paused revert unexpectedly with `EnforcedPause()`, while callers reading `maxRedeem` or `maxDeposit` are misled into submitting reverting transactions. *(Note: `maxWithdraw` also reverts when `ibtRate == 0`, which the sponsor acknowledged in `README.md`.)*

**Proof of Concepts**
Executed in [`./poc/AuditValidation.t.sol`](./poc/AuditValidation.t.sol#L198-L216) (`test_ERC5095_MaxGettersInconsistentWhenPaused` — `1 passed; 0 failed`):

```solidity
function test_ERC5095_MaxGettersInconsistentWhenPaused() public {
    uint256 shares = _depositAs(alice, 100e18);

    vm.prank(scriptAdmin);
    pt.pause();

    // maxWithdraw reverts with EnforcedPause instead of returning 0
    vm.expectRevert(PausableUpgradeable.EnforcedPause.selector);
    pt.maxWithdraw(alice);

    // maxRedeem returns full balance even though redeem reverts
    assertEq(pt.maxRedeem(alice), shares);
    vm.prank(alice);
    vm.expectRevert(PausableUpgradeable.EnforcedPause.selector);
    pt.redeem(shares, alice, alice);

    // maxDeposit returns type(uint256).max even though deposit reverts
    assertEq(pt.maxDeposit(alice), type(uint256).max);
}
```

**Recommended mitigation**
Remove `whenNotPaused` from `maxWithdraw` and `maxWithdrawIBT`. Return `0` in `maxWithdraw`, `maxWithdrawIBT`, and `maxRedeem` whenever `paused()` is `true` (or `getIBTRate() == 0` / `getPTRate() == 0`), and return `0` in `maxDeposit` whenever `paused()` or `block.timestamp >= expiry`.

---

### [L-02] `YieldToken::balanceOf` returns `0` at and after maturity while `totalSupply`, `transfer`, and `transferFrom` remain active

**Description**
[`YieldToken::balanceOf`](https://github.com/code-423n4/2024-02-spectra/blob/383202d0b84985122fe1ba53cfbbb68f18ba3986/src/tokens/YieldToken.sol#L121-L130) overrides ERC-20 `balanceOf` to return `0` once `block.timestamp >= IPrincipalToken(pt).maturity()`, while [`transfer`](https://github.com/code-423n4/2024-02-spectra/blob/383202d0b84985122fe1ba53cfbbb68f18ba3986/src/tokens/YieldToken.sol#L71-L77), [`transferFrom`](https://github.com/code-423n4/2024-02-spectra/blob/383202d0b84985122fe1ba53cfbbb68f18ba3986/src/tokens/YieldToken.sol#L95-L102), and `totalSupply()` continue using the underlying OpenZeppelin balance mapping (exposed via `actualBalanceOf`):

```solidity
// src/tokens/YieldToken.sol#L121-L130
function balanceOf(
    address account
) public view override(IYieldToken, ERC20Upgradeable) returns (uint256) {
    return (block.timestamp < IPrincipalToken(pt).maturity()) ? super.balanceOf(account) : 0;
}

function actualBalanceOf(address account) public view override returns (uint256) {
    return super.balanceOf(account);
}
```

**Impact**
Breaks core ERC-20 accounting expectations at and after maturity: `sum(balanceOf) == 0 != totalSupply()`, and `yt.transfer` / `yt.transferFrom` succeed and emit `Transfer` events even though both sender and recipient continue to report `yt.balanceOf(...) == 0`. Any external integration checking balance deltas around ERC-20 transfers (`balAfter - balBefore == amount`), custody accounting, or UI wallets reading `balanceOf` will break after expiry. *(Internal yield math in `PrincipalTokenUtil::_computeYield` safely uses `actualBalanceOf`, preventing direct fund loss inside Spectra.)*

**Proof of Concepts**
Executed in [`./poc/AuditValidation.t.sol`](./poc/AuditValidation.t.sol#L243-L258) (`test_YieldToken_BalanceOfZeroAfterExpiryButTransferWorks` — `1 passed; 0 failed`):

```solidity
function test_YieldToken_BalanceOfZeroAfterExpiryButTransferWorks() public {
    uint256 shares = _depositAs(alice, 100e18);
    vm.warp(pt.maturity());

    assertEq(yt.balanceOf(alice), 0);
    assertEq(yt.actualBalanceOf(alice), shares);
    assertEq(yt.totalSupply(), shares);

    vm.prank(alice);
    bool ok = yt.transfer(bob, shares);
    assertTrue(ok);

    assertEq(yt.balanceOf(bob), 0);
    assertEq(yt.actualBalanceOf(bob), shares);
    assertEq(yt.actualBalanceOf(alice), 0);
}
```

**Recommended mitigation**
Keep `YieldToken::balanceOf` compliant with ERC-20 by returning `super.balanceOf(account)` unconditionally and exposing a separate UI getter (e.g., `activeBalanceOf`) if zero post-expiry display is desired; or, if YTs should appear zeroed/retired after maturity, also disallow post-expiry `transfer`/`transferFrom` (since claimable yield already snapshots into `yieldOfUserInIBT`).

---

### [L-03] `PrincipalToken::_claimYield` emits `YieldClaimed` with `msg.sender` as the `receiver` instead of `_receiver`

**Description**
Both [`PrincipalToken::claimYield`](https://github.com/code-423n4/2024-02-spectra/blob/383202d0b84985122fe1ba53cfbbb68f18ba3986/src/tokens/PrincipalToken.sol#L369-L374) and [`claimYieldInIBT`](https://github.com/code-423n4/2024-02-spectra/blob/383202d0b84985122fe1ba53cfbbb68f18ba3986/src/tokens/PrincipalToken.sol#L377-L382) accept an explicit `address _receiver` and transfer yield to `_receiver`, yet they call `_claimYield()` with no arguments, which emits `YieldClaimed` with `msg.sender` twice:

```solidity
// src/tokens/PrincipalToken.sol#L848-L859
function _claimYield() internal returns (uint256 yieldInIBT) {
    yieldInIBT = updateYield(msg.sender);
    if (yieldInIBT == 0) {
        return 0;
    } else {
        yieldOfUserInIBT[msg.sender] = 0;
        uint256 yieldFeeInIBT = PrincipalTokenUtil._computeYieldFee(yieldInIBT, registry);
        _updateFees(yieldFeeInIBT);
        yieldInIBT -= yieldFeeInIBT;
        emit YieldClaimed(msg.sender, msg.sender, yieldInIBT);
    }
}
```

**Impact**
Whenever a user claims yield to a separate destination address (`_receiver != msg.sender`), such as through a wrapper contract or hardware-wallet payout flow, off-chain subgraphs, analytics, and audit logs indexing `YieldClaimed(owner, receiver, yieldInIBT)` record `owner` as the `receiver` instead of the actual recipient.

**Proof of Concepts**
Executed in [`./poc/AuditValidation.t.sol`](./poc/AuditValidation.t.sol#L261-L276) (`test_YieldClaimedEventLogsWrongReceiver` — `1 passed; 0 failed`):

```solidity
function test_YieldClaimedEventLogsWrongReceiver() public {
    _depositAs(alice, 100e18);
    ibt.changeRate(50, true); // +50% yield -> 1.5 asset/IBT

    uint256 expectedYieldInIBT = pt.getCurrentYieldOfUserInIBT(alice);
    assertGt(expectedYieldInIBT, 0);

    // Expect event with (alice, alice, expectedYieldInIBT) even though receiver is bob!
    vm.expectEmit(true, true, true, true, address(pt));
    emit YieldClaimed(alice, alice, expectedYieldInIBT);

    vm.prank(alice);
    uint256 claimedAssets = pt.claimYield(bob);
    assertGt(claimedAssets, 0);
    assertEq(underlying.balanceOf(bob), claimedAssets);
}
```

**Recommended mitigation**
Pass `_receiver` into `_claimYield(address _receiver)` and emit `YieldClaimed(msg.sender, _receiver, yieldInIBT)`.

---

### [L-04] `PrincipalToken::previewDeposit` and `previewDepositIBT` depend on `msg.sender` via `getFeeReduction`, breaking caller-independent preview quotes

**Description**
[`PrincipalToken::_previewDepositIBT`](https://github.com/code-423n4/2024-02-spectra/blob/383202d0b84985122fe1ba53cfbbb68f18ba3986/src/tokens/PrincipalToken.sol#L641-L651) calls `PrincipalTokenUtil._computeTokenizationFee(_ibts, address(this), registry)`, which queries `IRegistry(_registry).getFeeReduction(_pt, msg.sender)`:

```solidity
// src/libraries/PrincipalTokenUtil.sol#L157-L170
function _computeTokenizationFee(
    uint256 _amount,
    address _pt,
    address _registry
) internal view returns (uint256) {
    return
        _amount
            .mulDiv(IRegistry(_registry).getTokenizationFee(), FEE_DIVISOR, Math.Rounding.Ceil)
            .mulDiv(
                FEE_DIVISOR - IRegistry(_registry).getFeeReduction(_pt, msg.sender),
                FEE_DIVISOR,
                Math.Rounding.Ceil
            );
}
```

**Impact**
1. **Caller-Dependent Vault Previews:** Violates ERC-4626's `previewDeposit` invariant that preview methods `MUST NOT` depend on `msg.sender` (when `tokenizationFee > 0` and fee reductions exist in `Registry`).
2. **Broken Cross-Caller `previewDeposit <= deposit` Invariant:** An aggregator, `Router`, or quoting contract with a configured `feeReduction` calling `pt.previewDeposit(assets)` receives a larger share quote than an ordinary user (or non-discounted contract) actually receives upon calling `pt.deposit(assets, ...)` directly, causing unexpected slippage failures (`minShares`) or accounting mismatches.

**Proof of Concepts**
Executed in [`./poc/AuditValidation.t.sol`](./poc/AuditValidation.t.sol#L279-L299) (`test_PreviewDepositCallerDependentWithFeeReduction` — `1 passed; 0 failed`):

```solidity
function test_PreviewDepositCallerDependentWithFeeReduction() public {
    vm.startPrank(scriptAdmin);
    registry.setTokenizationFee(1e16); // 1%
    registry.reduceFee(address(pt), alice, 1e18); // 100% reduction for alice
    vm.stopPrank();

    vm.prank(alice);
    uint256 alicePreview = pt.previewDeposit(100e18);

    underlying.mint(bob, 100e18);
    vm.startPrank(bob);
    underlying.approve(address(pt), 100e18);
    uint256 bobPreview = pt.previewDeposit(100e18);
    uint256 bobActual = pt.deposit(100e18, bob);
    vm.stopPrank();

    assertEq(alicePreview, 100e18);
    assertEq(bobPreview, 99e18);
    assertEq(bobActual, 99e18);
    assertLt(bobActual, alicePreview);
}
```

**Recommended mitigation**
Make `previewDeposit` and `previewDepositIBT` caller-independent (using the unreduced `tokenizationFee`, which ensures `previewDeposit(x) <= actualDeposit(x)` for all callers), and optionally expose a separate `previewDepositFor(uint256 assets, address caller)` helper for quoting discounted callers.

---

### [L-05] `AMBeacon` constructor does not validate `initialAuthority != address(0)`, permanently bricking beacon upgrades if misconfigured

**Description**
[`AMTransparentUpgradeableProxy`](https://github.com/code-423n4/2024-02-spectra/blob/383202d0b84985122fe1ba53cfbbb68f18ba3986/src/proxy/AMTransparentUpgradeableProxy.sol#L82-L85) explicitly reverts when `initialAuthority == address(0)`. By contrast, [`AMBeacon`](https://github.com/code-423n4/2024-02-spectra/blob/383202d0b84985122fe1ba53cfbbb68f18ba3986/src/proxy/AMBeacon.sol#L39-L41) forwards `initialAuthority` directly to OpenZeppelin's `AccessManaged(initialAuthority)` constructor, which does not check for zero:

```solidity
// src/proxy/AMBeacon.sol#L39-L41
constructor(address implementation_, address initialAuthority) AccessManaged(initialAuthority) {
    _setImplementation(implementation_);
}
```

**Impact**
If `AMBeacon` is deployed with `initialAuthority == address(0)`, deployment succeeds while both `upgradeTo` and `setAuthority` permanently revert with `AccessManagedUnauthorized`, irreversibly bricking upgrades for every `BeaconProxy` pointing to that beacon. *(Likelihood is low because protocol deployment scripts pass the deployed `AccessManager` address.)*

**Proof of Concepts**
Executed in [`./poc/AuditValidation.t.sol`](./poc/AuditValidation.t.sol#L362-L371) (`test_AMBeaconZeroAuthorityLocksBeacon` — `1 passed; 0 failed`):

```solidity
function test_AMBeaconZeroAuthorityLocksBeacon() public {
    AMBeacon brokenBeacon = new AMBeacon(address(pt), address(0));
    assertEq(brokenBeacon.authority(), address(0));

    vm.expectRevert(abi.encodeWithSelector(IAccessManaged.AccessManagedUnauthorized.selector, address(this)));
    brokenBeacon.upgradeTo(address(yt));

    vm.expectRevert(abi.encodeWithSelector(IAccessManaged.AccessManagedUnauthorized.selector, address(this)));
    brokenBeacon.setAuthority(address(accessManager));
}
```

**Recommended mitigation**
Add an explicit `if (initialAuthority == address(0)) revert InvalidAuthority(initialAuthority);` (and optionally check `initialAuthority.code.length == 0`) inside the `AMBeacon` (and `AMProxyAdmin`) constructor.

---

### [L-06] `PrincipalTokenUtil::_computeYield` multiplies `ibtOfPTInRay * (_oldIBTRate - _ibtRate)` before `1e27` division during negative yield, causing arithmetic overflow DoS at extreme scales

*(Conditional on very large user YT balances or extreme `ibtRate` scale.)*

**Description**
Inside [`PrincipalTokenUtil::_computeYield`](https://github.com/code-423n4/2024-02-spectra/blob/383202d0b84985122fe1ba53cfbbb68f18ba3986/src/libraries/PrincipalTokenUtil.sol#L72-L108), every other intermediate multiplication (`mulDiv`, `_convertToAssetsWithRate`) uses 512-bit-safe `Math.mulDiv`, except lines 104–107 in the negative-yield branch:

```solidity
// src/libraries/PrincipalTokenUtil.sol#L104-L107
uint256 expectedNegativeYieldInAssetRay = Math.ceilDiv(
    ibtOfPTInRay * (_oldIBTRate - _ibtRate),
    RayMath.RAY_UNIT
);
```

Because `ibtOfPTInRay` and `_oldIBTRate - _ibtRate` are both already scaled to `1e27` (`Ray`), native Solidity 256-bit multiplication overflows (`Panic(0x11)`) whenever `ibtOfPTInRay * (_oldIBTRate - _ibtRate) >= 2^256`, even though the quotient divided by `1e27` fits in `uint256`.

**Impact**
If triggered during a negative `ibtRate` move (`_ibtRate < _oldIBTRate` and `_oldPTRate > _ptRate`), `_computeYield` reverts with `Panic(0x11)`, permanently blocking `updateYield`, `redeem`, `withdraw`, `claimYield`, `yt.transfer`, and `deposit` (to that `ytReceiver`) for that user. On typical 18-decimal assets with normal `1e27`-order rates, `ibtOfPTInRay` only overflows for balances near `~1e61` wei (`~1e43` whole tokens for a `1e27` rate drop), so severity is Low (Conditional), though low-unit/high-exchange-rate IBTs lower the threshold.

**Proof of Concepts**
Executed in [`./poc/AuditValidation.t.sol`](./poc/AuditValidation.t.sol#L302-L318) (`test_ComputeYieldArithmeticOverflowInNegativeYield` — `1 passed; 0 failed`):

```solidity
function test_ComputeYieldArithmeticOverflowInNegativeYield() public {
    _depositAs(alice, 100e18);
    // Simulate extreme user YT balance + rate drop where ibtOfPTInRay * deltaIBT >= 2^256
    // 1e52 tokens in 18 decimals => userYTBalanceInRay = 1e61
    // oldIBTRate = 2e27, newIBTRate = 1e27 => product = 1e61 * 1e27 = 1e88 > type(uint256).max
    deal(address(yt), alice, 1e52);
    vm.expectRevert(stdError.arithmeticError);
    PrincipalTokenUtil._computeYield(
        alice,
        0,
        2e27,
        1e27,
        1e27,
        0.5e27,
        address(yt)
    );
}
```

**Recommended mitigation**
Replace the unchecked 256-bit intermediate product with 512-bit-safe `_convertToAssetsWithRate`:

```solidity
uint256 expectedNegativeYieldInAssetRay = _convertToAssetsWithRate(
    ibtOfPTInRay,
    _oldIBTRate - _ibtRate,
    RayMath.RAY_UNIT,
    Math.Rounding.Ceil
);
```

---

### [L-07] Permissionless `PrincipalToken::updateYield` enables dust-rounding griefing across tiny positive rate ticks on minimal deposits

*(Conditional on ultra-small positions or sub-1-wei per-tick rate granularity and negligible gas cost.)*

**Description**
[`PrincipalToken::updateYield(address _user)`](https://github.com/code-423n4/2024-02-spectra/blob/383202d0b84985122fe1ba53cfbbb68f18ba3986/src/tokens/PrincipalToken.sol#L340-L366) is completely permissionless: any address can update `_user`'s checkpointed rates (`ibtRateOfUser[_user]` and `ptRateOfUser[_user]`) and write [`_computeYield`](https://github.com/code-423n4/2024-02-spectra/blob/383202d0b84985122fe1ba53cfbbb68f18ba3986/src/libraries/PrincipalTokenUtil.sol#L55-L130) output to storage (`yieldOfUserInIBT[_user]`):

```solidity
// src/tokens/PrincipalToken.sol#L340-L366
function updateYield(address _user) public override returns (uint256 updatedUserYieldInIBT) {
    (uint256 _ptRate, uint256 _ibtRate) = _updatePTandIBTRates();

    uint256 _oldIBTRateUser = ibtRateOfUser[_user];
    if (_oldIBTRateUser != _ibtRate) {
        ibtRateOfUser[_user] = _ibtRate;
    }
    ...
    if (_oldIBTRateUser != 0) {
        updatedUserYieldInIBT = PrincipalTokenUtil._computeYield(
            ...
        );
        yieldOfUserInIBT[_user] = updatedUserYieldInIBT;
        emit YieldUpdated(_user, updatedUserYieldInIBT);
    }
}
```

Inside `_computeYield`, `newYieldInIBTRay.fromRay(ytDecimals)` floors each update down to integer IBT wei.

**Impact**
If `ibtRate` increases in small increments where a dust depositor's incremental yield per step is `< 1` IBT wei, a third party calling `updateYield(victim)` (or routine interactions/transfers touching the victim when tiny rate changes occur) advances `ibtRateOfUser[victim]` while adding `0` wei to `yieldOfUserInIBT[victim]`. Once `ibtRateOfUser[victim]` advances, the accumulated fractional remainder is lost permanently. Because each call loses at most `< 1` wei of IBT per transaction at the caller's gas expense, this is non-viable on realistic positions or standard L1/L2 gas fees, warranting Low (Conditional) severity.

**Proof of Concepts**
Executed in [`./poc/AuditValidation.t.sol`](./poc/AuditValidation.t.sol#L321-L339) (`test_UpdateYieldDustRoundingGriefing` — `1 passed; 0 failed`):

```solidity
function test_UpdateYieldDustRoundingGriefing() public {
    // Alice deposits small balance (100 wei)
    _depositAs(alice, 100);
    uint256 initialIbtBal = underlying.balanceOf(address(ibt));

    // Suppose IBT gains tiny yield multiple times such that each tick's yield for 100 wei rounds to 0
    // Bob calls updateYield(alice) on every small tick, advancing ibtRateOfUser[alice]
    for (uint256 i = 0; i < 10; i++) {
        uint256 extra = underlying.balanceOf(address(ibt)) / 100;
        underlying.mint(address(ibt), extra);
        uint256 y = pt.updateYield(alice);
        assertEq(y, 0);
    }
    // IBT rate increased >10% overall, yet Alice got 0 yield because each update rounded down to 0
    assertGt(pt.getIBTRate(), 1.1e27);
    assertEq(pt.getCurrentYieldOfUserInIBT(alice), 0);
    assertGt(underlying.balanceOf(address(ibt)), initialIbtBal);
}
```

**Recommended mitigation**
Track `yieldOfUserInIBTRay` in full `1e27` Ray precision in storage and convert `.fromRay(ytDecimals)` only at claim time, or avoid advancing `ibtRateOfUser[_user]` when computed integer yield is `0` while `_ibtRate > _oldIBTRateUser`.

---

### [L-08] Asymmetric or tiered withdrawal fees on external ERC-4626 IBTs can revert `PrincipalToken::withdraw(maxWithdraw(owner))`

*(Conditional on external ERC-4626 IBT exit-fee behavior.)*

**Description**
[`PrincipalToken::maxWithdraw(owner)`](https://github.com/code-423n4/2024-02-spectra/blob/383202d0b84985122fe1ba53cfbbb68f18ba3986/src/tokens/PrincipalToken.sol#L460-L462) quotes withdrawable underlying using `ibt.previewRedeem(_convertSharesToIBTs(_maxBurnable(owner), false))`. During [`PrincipalToken::withdraw`](https://github.com/code-423n4/2024-02-spectra/blob/383202d0b84985122fe1ba53cfbbb68f18ba3986/src/tokens/PrincipalToken.sol#L278-L287), however, `PrincipalToken` executes `ibts = IERC4626(ibt).withdraw(assets, receiver, address(this))` and passes the returned `ibts` into [`_withdrawShares`](https://github.com/code-423n4/2024-02-spectra/blob/383202d0b84985122fe1ba53cfbbb68f18ba3986/src/tokens/PrincipalToken.sol#L780-L798):

```solidity
// src/tokens/PrincipalToken.sol#L278-L287 & L791-L796
function withdraw(uint256 assets, address receiver, address owner) public override returns (uint256 shares) {
    _beforeWithdraw(assets, owner);
    (uint256 _ptRate, uint256 _ibtRate) = _getPTandIBTRates(false);
    uint256 ibts = IERC4626(ibt).withdraw(assets, receiver, address(this));
    shares = _withdrawShares(ibts, receiver, owner, _ptRate, _ibtRate);
}
```

If `ibt.withdraw(maxWithdraw(owner), ...)` burns even `1` IBT share more than `_convertSharesToIBTs(maxBurnable, false)` (for example due to an asymmetric `previewWithdraw`/`previewRedeem` spread or a tiered withdrawal fee on `ibt`), then `shares = ibts.mulDiv(_ibtRate, _ptRate, Math.Rounding.Ceil)` exceeds `_maxBurnable(owner)`, reverting inside `yt.burnWithoutUpdate` or `_burn` even though `_beforeWithdraw` passed `maxWithdraw(_owner) >= _assets`.

**Impact**
Users calling `withdraw(pt.maxWithdraw(user), user, user)` against an asymmetric-fee ERC-4626 IBT experience a revert instead of a clean full exit, forcing them to fall back to `redeem` / `redeemForIBT`. *(Standard linear/fee-free OpenZeppelin `ERC4626` vaults maintain `ceil(previewRedeem(B) * totalSupply / totalAssets) <= B` and do not hit this condition.)*

**Proof of Concepts**
*(Analytical Source Trace — no separate test executed in `AuditValidation.t.sol` for an asymmetric external ERC-4626 mock.)*
Tracing [`PrincipalToken.sol#L460-L462`](https://github.com/code-423n4/2024-02-spectra/blob/383202d0b84985122fe1ba53cfbbb68f18ba3986/src/tokens/PrincipalToken.sol#L460-L462), [`L493-L495`](https://github.com/code-423n4/2024-02-spectra/blob/383202d0b84985122fe1ba53cfbbb68f18ba3986/src/tokens/PrincipalToken.sol#L493-L495), [`L283-L286`](https://github.com/code-423n4/2024-02-spectra/blob/383202d0b84985122fe1ba53cfbbb68f18ba3986/src/tokens/PrincipalToken.sol#L283-L286), and [`L791-L796`](https://github.com/code-423n4/2024-02-spectra/blob/383202d0b84985122fe1ba53cfbbb68f18ba3986/src/tokens/PrincipalToken.sol#L791-L796):
1. Suppose `owner` holds `100e18` PT/YT (`maxBurnable = 100e18`), `ptRate == ibtRate == 1e27`, so `_convertSharesToIBTs(100e18, false) = 100e18` IBT.
2. Suppose `ibt` returns `previewRedeem(100e18) = 100e18`, so `maxWithdraw(owner) = 100e18`, allowing `_beforeWithdraw(100e18, owner)` to pass.
3. If `ibt.withdraw(100e18, receiver, pt)` burns `100e18 + 1` IBT shares (1 wei rounding/fee difference vs `previewRedeem`), line 791 computes `shares = 100e18 + 1`, exceeding `owner`'s `100e18` PT/YT balance and reverting in `_burn(owner, shares)`.

**Recommended mitigation**
Quote `maxWithdraw(owner)` conservatively or ensure whitelisted IBTs guarantee `previewWithdraw(previewRedeem(ibts)) <= ibts`; document that `redeem` / `redeemForIBT` is preferred for exact full exits on fee-bearing IBTs.

---

# Informational

### [I-01] `PrincipalToken::withdraw` performs external `ibt.withdraw` transfer before burning shares and outside `nonReentrant`

**Description**
`PrincipalToken` places the OpenZeppelin `nonReentrant` modifier on internal helpers [`_depositIBT`](https://github.com/code-423n4/2024-02-spectra/blob/383202d0b84985122fe1ba53cfbbb68f18ba3986/src/tokens/PrincipalToken.sol#L750-L754), [`_beforeRedeem`](https://github.com/code-423n4/2024-02-spectra/blob/383202d0b84985122fe1ba53cfbbb68f18ba3986/src/tokens/PrincipalToken.sol#L805), and [`_beforeWithdraw`](https://github.com/code-423n4/2024-02-spectra/blob/383202d0b84985122fe1ba53cfbbb68f18ba3986/src/tokens/PrincipalToken.sol#L828) rather than on the external state-changing entry points. Consequently:
1. In [`PrincipalToken::withdraw`](https://github.com/code-423n4/2024-02-spectra/blob/383202d0b84985122fe1ba53cfbbb68f18ba3986/src/tokens/PrincipalToken.sol#L278-L287) and [`redeem`](https://github.com/code-423n4/2024-02-spectra/blob/383202d0b84985122fe1ba53cfbbb68f18ba3986/src/tokens/PrincipalToken.sol#L229-L237), `_beforeWithdraw` / `_beforeRedeem` returns—and unlocks the `nonReentrant` guard—**before** `IERC4626(ibt).withdraw` / `redeem` transfers underlying tokens out to `receiver`.
2. In [`withdraw`](https://github.com/code-423n4/2024-02-spectra/blob/383202d0b84985122fe1ba53cfbbb68f18ba3986/src/tokens/PrincipalToken.sol#L285-L286), `IERC4626(ibt).withdraw(...)` is executed **before** `_withdrawShares(...)` burns `owner`'s PT and YT shares (and before `Redeem` is emitted). *(Note: [`README.md`](https://github.com/code-423n4/2024-02-spectra/blob/383202d0b84985122fe1ba53cfbbb68f18ba3986/README.md#L113) prohibits ERC-777 for IBTs, but does not state the same restriction for the underlying `_asset`, which is transferred directly to `receiver` inside `ibt.withdraw`.)*

**Impact**
During a recipient callback on `underlying` inside `withdraw()`, `nonReentrant` is unlocked and the user's PT/YT shares remain unburned (`pt.balanceOf(attacker) == initialShares`). Attempting to reenter and double-spend those shares via `pt.redeem()` causes the outer `_burn(_owner, shares)` in `_withdrawShares` to revert on insufficient balance, preventing direct balance theft; however, the pattern violates Checks-Effects-Interactions and leaves internal `nonReentrant` locks ineffective across external calls.

**Proof of Concepts**
Executed in [`./poc/AuditValidation.t.sol`](./poc/AuditValidation.t.sol#L374-L396) (`test_WithdrawCallsExternalBeforeBurnOutsideNonReentrant` — `1 passed; 0 failed`):

```solidity
function test_WithdrawCallsExternalBeforeBurnOutsideNonReentrant() public {
    WithdrawReentrantAttacker attacker = new WithdrawReentrantAttacker(pt, address(ibt));
    underlying.mint(address(attacker), 100e18);
    vm.startPrank(address(attacker));
    underlying.approve(address(pt), 100e18);
    pt.deposit(100e18, address(attacker));
    vm.stopPrank();

    underlying.setTriggerCallback(true);

    // Case A: observe unburned shares & unlocked nonReentrant during withdraw callback
    vm.prank(address(attacker));
    pt.withdraw(40e18, address(attacker), address(attacker));
    assertTrue(attacker.sawUnburnedSharesInCallback());
    assertEq(attacker.sharesSeenInCallback(), 100e18);
    assertEq(pt.balanceOf(address(attacker)), 60e18);

    // Case B: attempting to double-redeem all remaining 60e18 inside callback causes outer _burn to revert
    attacker.setTryDoubleRedeem(true);
    vm.prank(address(attacker));
    vm.expectRevert();
    pt.withdraw(30e18, address(attacker), address(attacker));
}
```

**Recommended mitigation**
Place `nonReentrant` directly on all public/external state-changing functions (`deposit`, `depositIBT`, `redeem`, `redeemForIBT`, `withdraw`, `withdrawIBT`, `claimYield`, `claimYieldInIBT`, `claimFees`, `flashLoan`), and quote/burn shares before executing external `ibt.withdraw` transfers where possible.

---

### [I-02] `YieldToken::burn` and post-maturity redemptions break the documented `PT.totalSupply == YT.totalSupply` invariant

**Description**
[`README.md`](https://github.com/code-423n4/2024-02-spectra/blob/383202d0b84985122fe1ba53cfbbb68f18ba3986/README.md#L142) states as a main protocol invariant: **"PT and its YT should have an equal supply at all times"**. However, two intentional protocol mechanisms break supply equality:
1. [`YieldToken::burn(uint256 amount)`](https://github.com/code-423n4/2024-02-spectra/blob/383202d0b84985122fe1ba53cfbbb68f18ba3986/src/tokens/YieldToken.sol#L58-L61) lets any YT holder burn their YT independently before expiry while keeping PT intact.
2. At or after maturity (`block.timestamp >= expiry`), [`PrincipalToken::_beforeRedeem`](https://github.com/code-423n4/2024-02-spectra/blob/383202d0b84985122fe1ba53cfbbb68f18ba3986/src/tokens/PrincipalToken.sol#L812-L820) and [`_withdrawShares`](https://github.com/code-423n4/2024-02-spectra/blob/383202d0b84985122fe1ba53cfbbb68f18ba3986/src/tokens/PrincipalToken.sol#L793-L796) burn only PT without burning YT.

**Impact**
Does **not** harm `PrincipalToken` vault solvency (burning YT before expiry merely forfeits future yield and blocks pre-expiry PT redemption of that amount while still allowing full PT redemption after expiry). However, off-chain monitors, indexers, or invariant suites asserting `pt.totalSupply() == yt.totalSupply()` will trigger false alarms.

**Proof of Concepts**
Executed in [`./poc/AuditValidation.t.sol`](./poc/AuditValidation.t.sol#L342-L359) (`test_YieldTokenBurnBreaksSupplyParityInvariant` — `1 passed; 0 failed`):

```solidity
function test_YieldTokenBurnBreaksSupplyParityInvariant() public {
    uint256 shares = _depositAs(alice, 100e18);
    assertEq(pt.totalSupply(), yt.totalSupply());

    vm.prank(alice);
    yt.burn(40e18);

    assertEq(pt.totalSupply(), shares);
    assertEq(yt.totalSupply(), shares - 40e18);
    assertEq(pt.maxRedeem(alice), shares - 40e18);

    // After expiry, Alice can still redeem all 100e18 PTs
    vm.warp(pt.maturity());
    assertEq(pt.maxRedeem(alice), shares);
    vm.prank(alice);
    uint256 redeemed = pt.redeem(shares, alice, alice);
    assertEq(redeemed, 100e18);
}
```

**Recommended mitigation**
Update the invariant documentation in `README.md` to state accurately that `PT` and `YT` are minted `1:1` on deposit (and burned `1:1` on pre-expiry exit), rather than maintaining equal `totalSupply` at all times.

---

### [I-03] `PrincipalTokenUtil::_computeYield` drops positive net yield below `SAFETY_BOUND` (`100` wei) after a negative IBT rate move

**Description**
In the negative-rate branch (`_oldPTRate > _ptRate` and `_ibtRate < _oldIBTRate`) of [`PrincipalTokenUtil::_computeYield`](https://github.com/code-423n4/2024-02-spectra/blob/383202d0b84985122fe1ba53cfbbb68f18ba3986/src/libraries/PrincipalTokenUtil.sol#L112-L116), if `yieldInAssetRay.fromRay(underlyingDecimals) < SAFETY_BOUND` (`100` wei), the entire net yield is zeroed:

```solidity
// src/libraries/PrincipalTokenUtil.sol#L18 & L112-L116
uint256 internal constant SAFETY_BOUND = 100;
...
yieldInAssetRay = yieldInAssetRay.fromRay(
    IERC4626(IPrincipalToken(IYieldToken(_yt).getPT()).underlying()).decimals()
) < SAFETY_BOUND
    ? 0
    : yieldInAssetRay;
```

**Impact**
Dust net positive yield under `100` underlying wei accrued across a period that ended in a lower `ibtRate` is intentionally sacrificed in favor of vault solvency.

**Proof of Concepts**
*(Analytical Source Trace — [`PrincipalTokenUtil.sol#L18`](https://github.com/code-423n4/2024-02-spectra/blob/383202d0b84985122fe1ba53cfbbb68f18ba3986/src/libraries/PrincipalTokenUtil.sol#L18), [`#L112-L116`](https://github.com/code-423n4/2024-02-spectra/blob/383202d0b84985122fe1ba53cfbbb68f18ba3986/src/libraries/PrincipalTokenUtil.sol#L112-L116).)*
Whenever `actualNegativeYieldInAssetRay - expectedNegativeYieldInAssetRay` converts to `< 100` underlying wei (e.g., `1`–`99` wei of net gain from rounding/mixed movement before a negative tick), line 114 sets `yieldInAssetRay = 0`.

**Recommended mitigation**
Document `SAFETY_BOUND` explicitly in technical reference docs as a deliberate `<= 99` wei dust safety buffer when recovering mixed/negative-rate differences.

---

### [I-04] `PrincipalToken::claimRewards` omits a `code.length > 0` check on `rewardsProxy` and `Factory::deployAll` omits rewards role wiring

**Description**
Two minor operational/hygiene gaps exist around the `delegatecall` rewards mechanism:
1. [`PrincipalToken::claimRewards`](https://github.com/code-423n4/2024-02-spectra/blob/383202d0b84985122fe1ba53cfbbb68f18ba3986/src/tokens/PrincipalToken.sol#L394-L403) verifies `rewardsProxy != address(0)` and `delegatecall`s it without checking `rewardsProxy.code.length > 0`; Solidity's `delegatecall` to an EOA with empty code returns `success == true`, making a misconfigured EOA `rewardsProxy` fail silently.
2. In out-of-scope [`Factory::deployPT`](https://github.com/code-423n4/2024-02-spectra/blob/383202d0b84985122fe1ba53cfbbb68f18ba3986/src/factory/Factory.sol#L82-L92), `AccessManager` configures `PAUSER_ROLE`, `REWARDS_HARVESTER_ROLE`, and `REWARDS_PROXY_SETTER_ROLE` on the new PT. By contrast, [`Factory::deployAll`](https://github.com/code-423n4/2024-02-spectra/blob/383202d0b84985122fe1ba53cfbbb68f18ba3986/src/factory/Factory.sol#L146) configures only `PAUSER_ROLE`, leaving `claimRewards` and `setRewardsProxy` restricted to `ADMIN_ROLE (0)` until manually configured.

**Impact**
No unauthorized access occurs because both selectors fail closed to `ADMIN_ROLE (0)` in OpenZeppelin `AccessManager`, and both setter/harvester roles belong to the trusted DAO. Operational deployments via `deployAll` must manually assign `REWARDS_HARVESTER_ROLE` and `REWARDS_PROXY_SETTER_ROLE` if rewards harvesting is needed, and setting an EOA as `rewardsProxy` would silently no-op.

**Proof of Concepts**
*(Analytical Source Trace — [`PrincipalToken.sol#L394-L403`](https://github.com/code-423n4/2024-02-spectra/blob/383202d0b84985122fe1ba53cfbbb68f18ba3986/src/tokens/PrincipalToken.sol#L394-L403), [`Factory.sol#L82-L92`](https://github.com/code-423n4/2024-02-spectra/blob/383202d0b84985122fe1ba53cfbbb68f18ba3986/src/factory/Factory.sol#L82-L92), [`Factory.sol#L146`](https://github.com/code-423n4/2024-02-spectra/blob/383202d0b84985122fe1ba53cfbbb68f18ba3986/src/factory/Factory.sol#L146).)*
In `claimRewards`: `rewardsProxy != address(0)` passes for any non-zero EOA, and `rewardsProxy.delegatecall(_data)` returns `(true, "")` at the EVM level without reverting `ClaimRewardsFailed()`.

**Recommended mitigation**
Check `if (_rewardsProxy != address(0) && _rewardsProxy.code.length == 0) revert ...` inside `setRewardsProxy` (and/or inside `claimRewards`), and mirror `deployPT`'s `REWARDS_HARVESTER_ROLE` / `REWARDS_PROXY_SETTER_ROLE` role setup inside `Factory::deployAll`.

---

# Gas

No standalone gas-optimization findings reported (this audit prioritized security, normal user flows, and specification compliance).
