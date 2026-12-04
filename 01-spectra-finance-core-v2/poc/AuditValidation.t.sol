// SPDX-License-Identifier: BUSL-1.1
pragma solidity 0.8.20;

import "forge-std/Test.sol";
import "script/00_deployAccessManager.s.sol";
import "script/01_deployRegistry.s.sol";
import "script/02_deployPrincipalTokenInstance.s.sol";
import "script/03_deployYTInstance.s.sol";
import "script/04_deployPrincipalTokenBeacon.s.sol";
import "script/05_deployYTBeacon.s.sol";
import "script/06_deployFactory.s.sol";
import "script/07_deployPrincipalToken.s.sol";
import "src/mocks/MockERC20.sol";
import "src/mocks/MockIBT2.sol";
import "src/libraries/Roles.sol";
import "src/libraries/PrincipalTokenUtil.sol";
import "src/proxy/AMBeacon.sol";
import "src/interfaces/IPrincipalToken.sol";
import "openzeppelin-contracts/interfaces/IERC3156FlashBorrower.sol";
import "openzeppelin-contracts-upgradeable/utils/PausableUpgradeable.sol";
import "openzeppelin-contracts/access/manager/IAccessManaged.sol";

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
            // Reenter PrincipalToken while flashLoan is in-flight
            IERC20(token).approve(msg.sender, 1e18);
            IPrincipalToken(msg.sender).depositIBT(1e18, address(this));
            reenteredDeposit = true;
        }
        IERC20(token).approve(msg.sender, amount + fee);
        return ON_FLASH_LOAN;
    }
}

interface ICallbackReceiver {
    function onAssetReceived(address token, uint256 amount) external;
}

contract CallbackUnderlying is MockERC20 {
    bool public triggerCallback;

    function setTriggerCallback(bool _trigger) external {
        triggerCallback = _trigger;
    }

    function transfer(address to, uint256 value) public override returns (bool) {
        bool ok = super.transfer(to, value);
        if (triggerCallback && to.code.length > 0) {
            ICallbackReceiver(to).onAssetReceived(address(this), value);
        }
        return ok;
    }
}

contract WithdrawReentrantAttacker is ICallbackReceiver {
    IPrincipalToken public pt;
    address public ibt;
    bool public sawUnburnedSharesInCallback;
    uint256 public sharesSeenInCallback;
    bool public tryDoubleRedeem;

    constructor(IPrincipalToken _pt, address _ibt) {
        pt = _pt;
        ibt = _ibt;
    }

    function setTryDoubleRedeem(bool _try) external {
        tryDoubleRedeem = _try;
    }

    function onAssetReceived(address, uint256) external override {
        sharesSeenInCallback = pt.balanceOf(address(this));
        if (sharesSeenInCallback > 0) {
            sawUnburnedSharesInCallback = true;
        }
        if (tryDoubleRedeem && sharesSeenInCallback > 0) {
            // Because withdraw() exited nonReentrant before ibt.withdraw() and hasn't burned shares yet,
            // calling redeem() inside the callback succeeds right here (though outer _burn will revert if balance < shares).
            pt.redeem(sharesSeenInCallback, address(this), address(this));
        }
    }
}

contract AuditValidationTest is Test {
    AccessManager public accessManager;
    Registry public registry;
    Factory public factory;
    PrincipalToken public pt;
    YieldToken public yt;
    CallbackUnderlying public underlying;
    MockIBT2 public ibt;

    address public scriptAdmin = 0x1804c8AB1F12E6bbf3894d4083f33e07309d1f38;
    address public feeCollector = address(0xFEE);
    address public alice = address(0xA11CE);
    address public bob = address(0xB0B);

    uint256 public constant DURATION = 100_000;

    event YieldClaimed(address indexed owner, address indexed receiver, uint256 indexed yieldInIBT);

    function setUp() public {
        AccessManagerDeploymentScript amScript = new AccessManagerDeploymentScript();
        accessManager = AccessManager(amScript.deployForTest(scriptAdmin));

        vm.startPrank(scriptAdmin);
        accessManager.grantRole(Roles.PAUSER_ROLE, scriptAdmin, 0);
        accessManager.grantRole(Roles.REGISTRY_ROLE, scriptAdmin, 0);
        accessManager.grantRole(Roles.FEE_SETTER_ROLE, scriptAdmin, 0);
        vm.stopPrank();

        RegistryScript regScript = new RegistryScript();
        registry = Registry(regScript.deployForTest(0, 0, 0, feeCollector, address(accessManager)));

        underlying = new CallbackUnderlying();
        underlying.initialize("MOCK UNDERLYING", "MUDL");
        ibt = new MockIBT2();
        ibt.initialize("MOCK IBT", "MIBT", IERC20Metadata(address(underlying)));

        // Seed 1e18 in IBT
        underlying.mint(address(this), 1e18);
        underlying.approve(address(ibt), 1e18);
        ibt.deposit(1e18, address(this));

        PrincipalTokenInstanceScript ptInst = new PrincipalTokenInstanceScript();
        YTInstanceScript ytInst = new YTInstanceScript();
        PrincipalToken ptImpl = PrincipalToken(ptInst.deployForTest(address(registry)));
        YieldToken ytImpl = YieldToken(ytInst.deployForTest());

        PrincipalTokenBeaconScript ptBeacon = new PrincipalTokenBeaconScript();
        YTBeaconScript ytBeacon = new YTBeaconScript();
        ptBeacon.deployForTest(address(ptImpl), address(registry), address(accessManager));
        ytBeacon.deployForTest(address(ytImpl), address(registry), address(accessManager));

        FactoryScript facScript = new FactoryScript();
        factory = Factory(facScript.deployForTest(address(registry), address(accessManager)));

        vm.startPrank(scriptAdmin);
        accessManager.grantRole(Roles.ADMIN_ROLE, address(factory), 0);
        accessManager.grantRole(Roles.REGISTRY_ROLE, address(factory), 0);
        vm.stopPrank();

        PrincipalTokenScript ptScript = new PrincipalTokenScript();
        pt = PrincipalToken(ptScript.deployForTest(address(factory), address(ibt), DURATION));
        yt = YieldToken(pt.getYT());
    }

    function _depositAs(address user, uint256 assets) internal returns (uint256 shares) {
        underlying.mint(user, assets);
        vm.startPrank(user);
        underlying.approve(address(pt), assets);
        shares = pt.deposit(assets, user);
        vm.stopPrank();
    }

    // 1. EIP-5095: redeem & withdraw ignore allowance even after expiry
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

    // 2. EIP-5095: maxWithdraw reverts while paused; maxRedeem and maxDeposit remain > 0 while paused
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

    // 3. flashLoan bypasses pause and lacks nonReentrant
    function test_FlashLoanBypassesPauseAndAllowsReentrancy() public {
        _depositAs(alice, 100e18);
        ReentrantFlashBorrower borrower = new ReentrantFlashBorrower();

        // Reenter PrincipalToken.depositIBT from inside onFlashLoan while unpaused
        // Borrower needs 1e18 extra IBT to repay both flashLoan and keep 1e18 deposited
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

    // 4. YieldToken balanceOf returns 0 after maturity while transfer still succeeds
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

    // 5. YieldClaimed event logs msg.sender as receiver instead of _receiver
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

    // 6. previewDeposit is caller-dependent when feeReduction is configured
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

    // 7. PrincipalTokenUtil._computeYield overflows on ibtOfPTInRay * (_oldIBTRate - _ibtRate)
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

    // 8. Permissionless updateYield dust-rounding griefing on tiny rate ticks
    function test_UpdateYieldDustRoundingGriefing() public {
        // Alice deposits small balance (100 wei)
        _depositAs(alice, 100);
        uint256 initialIbtBal = underlying.balanceOf(address(ibt));

        // Suppose IBT gains tiny yield multiple times such that each tick's yield for 100 wei rounds to 0
        // Bob calls updateYield(alice) on every small tick, advancing ibtRateOfUser[alice]
        for (uint256 i = 0; i < 10; i++) {
            // Increase IBT totalAssets by ~1% (enough to increase ibtRate slightly, < 1 wei yield for 100 wei)
            uint256 extra = underlying.balanceOf(address(ibt)) / 100;
            underlying.mint(address(ibt), extra);
            uint256 y = pt.updateYield(alice);
            assertEq(y, 0);
        }
        // Notice IBT rate increased >10% overall, yet Alice got 0 yield because each update rounded down to 0
        assertGt(pt.getIBTRate(), 1.1e27);
        assertEq(pt.getCurrentYieldOfUserInIBT(alice), 0);
        assertGt(underlying.balanceOf(address(ibt)), initialIbtBal);
    }

    // 9. YieldToken.burn breaks PT/YT total supply parity invariant before expiry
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

    // 10. AMBeacon accepts zero initialAuthority, permanently locking upgrades
    function test_AMBeaconZeroAuthorityLocksBeacon() public {
        AMBeacon brokenBeacon = new AMBeacon(address(pt), address(0));
        assertEq(brokenBeacon.authority(), address(0));

        vm.expectRevert(abi.encodeWithSelector(IAccessManaged.AccessManagedUnauthorized.selector, address(this)));
        brokenBeacon.upgradeTo(address(yt));

        vm.expectRevert(abi.encodeWithSelector(IAccessManaged.AccessManagedUnauthorized.selector, address(this)));
        brokenBeacon.setAuthority(address(accessManager));
    }

    // 11. withdraw() executes external asset transfer before burning shares and outside nonReentrant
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

        // Case B: attempting to double-withdraw/redeem all remaining 60e18 inside callback causes outer _burn to revert
        attacker.setTryDoubleRedeem(true);
        vm.prank(address(attacker));
        vm.expectRevert();
        pt.withdraw(30e18, address(attacker), address(attacker));
    }
}
