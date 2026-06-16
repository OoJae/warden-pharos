// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {Warden} from "../src/warden/Warden.sol";
import {MockERC20} from "./mocks/MockERC20.sol";
import {FeeOnTransferToken} from "./mocks/FeeOnTransferToken.sol";
import {ReentrantSpender} from "./mocks/ReentrantSpender.sol";

contract WardenTest is Test {
    Warden internal warden;
    MockERC20 internal usdc;

    address internal owner = makeAddr("owner"); // the principal / account holder
    address internal spender = makeAddr("spender"); // delegated agent
    address internal recipient = makeAddr("recipient");
    address internal other = makeAddr("other");

    address internal constant NATIVE = address(0);
    uint256 internal constant DAY = 1 days;
    uint256 internal constant CAP = 1_000_000; // per-window cap
    uint256 internal constant UNIT = 100_000;

    function setUp() public {
        warden = new Warden();
        usdc = new MockERC20("USD Coin", "USDC", 6);
        usdc.mint(owner, 100 * CAP);
        vm.deal(owner, 100 ether);
    }

    // ---- helpers ----

    function _fundErc20(uint256 amount) internal {
        vm.startPrank(owner);
        usdc.approve(address(warden), amount);
        warden.deposit(address(usdc), amount);
        vm.stopPrank();
    }

    function _configure(address token, uint256 cap, uint256 maxPerTx, bool allowlist) internal {
        vm.prank(owner);
        warden.setPolicy(token, DAY, cap, maxPerTx, allowlist);
        vm.prank(owner);
        warden.setSpender(spender, true);
    }

    // ---- deposits ----

    function test_DepositNative() public {
        vm.prank(owner);
        warden.depositNative{value: 1 ether}();
        assertEq(warden.balanceOf(owner, NATIVE), 1 ether);
    }

    function test_DepositErc20() public {
        _fundErc20(CAP);
        assertEq(warden.balanceOf(owner, address(usdc)), CAP);
        assertEq(usdc.balanceOf(address(warden)), CAP);
    }

    function test_Deposit_FeeOnTransfer_CreditsReceived() public {
        FeeOnTransferToken fee = new FeeOnTransferToken(100); // 1%
        fee.mint(owner, 10 * CAP);
        vm.startPrank(owner);
        fee.approve(address(warden), CAP);
        warden.deposit(address(fee), CAP);
        vm.stopPrank();
        uint256 expected = CAP - (CAP * 100) / 10_000;
        assertEq(warden.balanceOf(owner, address(fee)), expected);
    }

    function test_Deposit_Reverts_NativeToken() public {
        vm.prank(owner);
        vm.expectRevert(Warden.BadMsgValue.selector);
        warden.deposit(NATIVE, CAP);
    }

    function test_Deposit_Reverts_Zero() public {
        vm.prank(owner);
        vm.expectRevert(Warden.AmountZero.selector);
        warden.deposit(address(usdc), 0);
    }

    function test_DepositNative_Reverts_Zero() public {
        vm.prank(owner);
        vm.expectRevert(Warden.AmountZero.selector);
        warden.depositNative{value: 0}();
    }

    // ---- policy ----

    function test_SetPolicy_Stored() public {
        _configure(address(usdc), CAP, UNIT, true);
        Warden.Policy memory p = warden.getPolicy(owner, address(usdc));
        assertEq(p.period, DAY);
        assertEq(p.cap, CAP);
        assertEq(p.maxPerTx, UNIT);
        assertTrue(p.allowlistEnabled);
    }

    function test_SetPolicy_Reverts_PeriodZero() public {
        vm.prank(owner);
        vm.expectRevert(Warden.PeriodZero.selector);
        warden.setPolicy(address(usdc), 0, CAP, UNIT, false);
    }

    // ---- withdraw ----

    function test_Withdraw_Erc20() public {
        _fundErc20(CAP);
        uint256 before = usdc.balanceOf(other);
        vm.prank(owner);
        warden.withdraw(address(usdc), UNIT, other);
        assertEq(usdc.balanceOf(other) - before, UNIT);
        assertEq(warden.balanceOf(owner, address(usdc)), CAP - UNIT);
    }

    function test_Withdraw_Native() public {
        vm.prank(owner);
        warden.depositNative{value: 1 ether}();
        uint256 before = other.balance;
        vm.prank(owner);
        warden.withdraw(NATIVE, 0.4 ether, other);
        assertEq(other.balance - before, 0.4 ether);
    }

    function test_Withdraw_Reverts_Insufficient() public {
        _fundErc20(UNIT);
        vm.prank(owner);
        vm.expectRevert(Warden.InsufficientBalance.selector);
        warden.withdraw(address(usdc), UNIT + 1, other);
    }

    function test_Withdraw_Reverts_BadRecipient() public {
        _fundErc20(UNIT);
        vm.prank(owner);
        vm.expectRevert(Warden.BadRecipient.selector);
        warden.withdraw(address(usdc), UNIT, address(0));
    }

    function test_Withdraw_WorksWhilePaused() public {
        _fundErc20(CAP);
        vm.prank(owner);
        warden.setPaused(true);
        vm.prank(owner);
        warden.withdraw(address(usdc), UNIT, other); // not blocked by pause
        assertEq(warden.balanceOf(owner, address(usdc)), CAP - UNIT);
    }

    // ---- requestSpend happy ----

    function test_RequestSpend_BySpender_Erc20() public {
        _fundErc20(CAP);
        _configure(address(usdc), CAP, UNIT, false);
        vm.prank(spender);
        warden.requestSpend(owner, address(usdc), recipient, UNIT);
        assertEq(usdc.balanceOf(recipient), UNIT);
        assertEq(warden.balanceOf(owner, address(usdc)), CAP - UNIT);
        assertEq(warden.remainingAllowance(owner, address(usdc)), CAP - UNIT);
    }

    function test_RequestSpend_ByOwner() public {
        _fundErc20(CAP);
        vm.prank(owner);
        warden.setPolicy(address(usdc), DAY, CAP, UNIT, false);
        vm.prank(owner); // owner spends without being an explicit spender
        warden.requestSpend(owner, address(usdc), recipient, UNIT);
        assertEq(usdc.balanceOf(recipient), UNIT);
    }

    function test_RequestSpend_Native() public {
        vm.prank(owner);
        warden.depositNative{value: 1 ether}();
        vm.prank(owner);
        warden.setPolicy(NATIVE, DAY, 1 ether, 0, false);
        vm.prank(owner);
        warden.setSpender(spender, true);
        uint256 before = recipient.balance;
        vm.prank(spender);
        warden.requestSpend(owner, NATIVE, recipient, 0.5 ether);
        assertEq(recipient.balance - before, 0.5 ether);
    }

    // ---- requestSpend reverts ----

    function test_RequestSpend_Reverts_NotSpender() public {
        _fundErc20(CAP);
        _configure(address(usdc), CAP, UNIT, false);
        vm.prank(other);
        vm.expectRevert(Warden.NotSpender.selector);
        warden.requestSpend(owner, address(usdc), recipient, UNIT);
    }

    function test_RequestSpend_Reverts_NoPolicy() public {
        _fundErc20(CAP);
        vm.prank(owner);
        warden.setSpender(spender, true);
        vm.prank(spender);
        vm.expectRevert(Warden.NoPolicy.selector);
        warden.requestSpend(owner, address(usdc), recipient, UNIT);
    }

    function test_RequestSpend_Reverts_Paused() public {
        _fundErc20(CAP);
        _configure(address(usdc), CAP, UNIT, false);
        vm.prank(owner);
        warden.setPaused(true);
        vm.prank(spender);
        vm.expectRevert(Warden.AccountPaused.selector);
        warden.requestSpend(owner, address(usdc), recipient, UNIT);
    }

    function test_RequestSpend_Reverts_NotAllowlisted() public {
        _fundErc20(CAP);
        _configure(address(usdc), CAP, UNIT, true); // allowlist on
        vm.prank(spender);
        vm.expectRevert(Warden.NotAllowlisted.selector);
        warden.requestSpend(owner, address(usdc), recipient, UNIT);
    }

    function test_RequestSpend_Allowlisted_OK() public {
        _fundErc20(CAP);
        _configure(address(usdc), CAP, UNIT, true);
        vm.prank(owner);
        warden.setAllowlisted(recipient, true);
        vm.prank(spender);
        warden.requestSpend(owner, address(usdc), recipient, UNIT);
        assertEq(usdc.balanceOf(recipient), UNIT);
    }

    function test_RequestSpend_Reverts_ExceedsMaxPerTx() public {
        _fundErc20(CAP);
        _configure(address(usdc), CAP, UNIT, false);
        vm.prank(spender);
        vm.expectRevert(Warden.ExceedsMaxPerTx.selector);
        warden.requestSpend(owner, address(usdc), recipient, UNIT + 1);
    }

    function test_RequestSpend_Reverts_ExceedsCap_Cumulative() public {
        _fundErc20(2 * CAP);
        _configure(address(usdc), CAP, 0, false); // no per-tx limit, cap = CAP
        vm.prank(spender);
        warden.requestSpend(owner, address(usdc), recipient, 600_000);
        vm.prank(spender);
        vm.expectRevert(Warden.ExceedsCap.selector);
        warden.requestSpend(owner, address(usdc), recipient, 500_000); // 1,100,000 > cap
    }

    function test_RequestSpend_CapResetsNextWindow() public {
        _fundErc20(3 * CAP);
        _configure(address(usdc), CAP, 0, false);
        vm.prank(spender);
        warden.requestSpend(owner, address(usdc), recipient, CAP); // fills the window
        vm.prank(spender);
        vm.expectRevert(Warden.ExceedsCap.selector);
        warden.requestSpend(owner, address(usdc), recipient, 1);
        vm.warp(block.timestamp + DAY); // next window
        vm.prank(spender);
        warden.requestSpend(owner, address(usdc), recipient, CAP);
        assertEq(usdc.balanceOf(recipient), 2 * CAP);
    }

    function test_RequestSpend_Reverts_InsufficientBalance() public {
        _fundErc20(UNIT); // fund less than cap
        _configure(address(usdc), CAP, 0, false);
        vm.prank(spender);
        vm.expectRevert(Warden.InsufficientBalance.selector);
        warden.requestSpend(owner, address(usdc), recipient, UNIT + 1);
    }

    function test_RequestSpend_Reverts_BadRecipient() public {
        _fundErc20(CAP);
        _configure(address(usdc), CAP, UNIT, false);
        vm.prank(spender);
        vm.expectRevert(Warden.BadRecipient.selector);
        warden.requestSpend(owner, address(usdc), address(0), UNIT);
    }

    function test_RequestSpend_Reverts_AmountZero() public {
        _fundErc20(CAP);
        _configure(address(usdc), CAP, UNIT, false);
        vm.prank(spender);
        vm.expectRevert(Warden.AmountZero.selector);
        warden.requestSpend(owner, address(usdc), recipient, 0);
    }

    function test_Unpause_RestoresSpending() public {
        _fundErc20(CAP);
        _configure(address(usdc), CAP, UNIT, false);
        vm.prank(owner);
        warden.setPaused(true);
        vm.prank(owner);
        warden.setPaused(false);
        vm.prank(spender);
        warden.requestSpend(owner, address(usdc), recipient, UNIT);
        assertEq(usdc.balanceOf(recipient), UNIT);
    }

    // ---- reentrancy ----

    function test_Reentrancy_NativeSpend_Blocked() public {
        ReentrantSpender evil = new ReentrantSpender(warden);
        vm.prank(owner);
        warden.depositNative{value: 1 ether}();
        vm.prank(owner);
        warden.setPolicy(NATIVE, DAY, 1 ether, 0, false);
        vm.prank(owner);
        warden.setSpender(address(evil), true);
        evil.arm(owner, NATIVE, 0.3 ether);
        vm.expectRevert(); // ReentrancyGuardReentrantCall bubbles → NativeTransferFailed
        evil.attack();
        // funds untouched
        assertEq(warden.balanceOf(owner, NATIVE), 1 ether);
        assertEq(address(warden).balance, 1 ether);
    }

    // ---- views / isolation ----

    function test_RemainingAllowance_NoPolicy_Zero() public view {
        assertEq(warden.remainingAllowance(owner, address(usdc)), 0);
    }

    function test_AccountsAreIsolated() public {
        // `other` cannot spend `owner`'s funds even with their own policy/spender set
        _fundErc20(CAP);
        _configure(address(usdc), CAP, UNIT, false);
        vm.prank(other);
        warden.setSpender(other, true); // other authorizes itself for ITS OWN account
        vm.prank(other);
        vm.expectRevert(Warden.NotSpender.selector);
        warden.requestSpend(owner, address(usdc), other, UNIT); // cannot touch owner's account
    }
}
