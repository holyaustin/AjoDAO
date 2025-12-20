// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Test} from "forge-std/Test.sol";
import {BaseSafeTarget} from "../src/BaseSafeFactory.sol";
import {BaseToken} from "../src/BaseToken.sol";

contract BaseSafeTargetTest is Test {
    BaseSafeTarget public pool;
    BaseToken public token;
    address public treasury;
    address public user1;
    address public user2;
    address public user3;

    event Contributed(address indexed user, uint256 amount);
    event TargetReached();
    event Withdrawal(address indexed user, uint256 amount);

    function setUp() public {
        treasury = address(0x100);
        user1 = address(0x1);
        user2 = address(0x2);
        user3 = address(0x3);
        
        token = new BaseToken("Base Safe Token", "BST");
        
        address[] memory members = new address[](3);
        members[0] = user1;
        members[1] = user2;
        members[2] = user3;
        
        pool = new BaseSafeTarget(
            address(token),
            members,
            1000e18, // targetAmount
            block.timestamp + 30 days, // deadline
            100, // treasuryFeeBps (1%)
            treasury
        );
    }

    function test_Deployment() public {
        assertEq(address(pool.token()), address(token));
        assertEq(pool.treasury(), treasury);
        assertEq(pool.totalMembers(), 3);
        assertEq(pool.targetAmount(), 1000e18);
        assertEq(pool.treasuryFeeBps(), 100);
        assertEq(pool.deadline(), block.timestamp + 30 days);
        assertFalse(pool.completed());
        assertEq(pool.totalContributed(), 0);
        assertEq(pool.members(0), user1);
        assertEq(pool.members(1), user2);
        assertEq(pool.members(2), user3);
    }

    function test_DeploymentWithZeroToken() public {
        address[] memory members = new address[](2);
        members[0] = user1;
        members[1] = user2;
        
        vm.expectRevert("token 0");
        new BaseSafeTarget(address(0), members, 1000e18, block.timestamp + 30 days, 100, treasury);
    }

    function test_DeploymentWithInsufficientMembers() public {
        address[] memory members = new address[](1);
        members[0] = user1;
        
        vm.expectRevert("need >=2 members");
        new BaseSafeTarget(address(token), members, 1000e18, block.timestamp + 30 days, 100, treasury);
    }

    function test_DeploymentWithZeroTarget() public {
        address[] memory members = new address[](2);
        members[0] = user1;
        members[1] = user2;
        
        vm.expectRevert("target 0");
        new BaseSafeTarget(address(token), members, 0, block.timestamp + 30 days, 100, treasury);
    }

    function test_DeploymentWithPastDeadline() public {
        address[] memory members = new address[](2);
        members[0] = user1;
        members[1] = user2;
        
        vm.expectRevert("deadline past");
        new BaseSafeTarget(address(token), members, 1000e18, block.timestamp - 1, 100, treasury);
    }

    function test_DeploymentWithZeroTreasury() public {
        address[] memory members = new address[](2);
        members[0] = user1;
        members[1] = user2;
        
        vm.expectRevert("treasury 0");
        new BaseSafeTarget(address(token), members, 1000e18, block.timestamp + 30 days, 100, address(0));
    }

    function test_Contribute() public {
        token.mint(user1, 1000e18);
        
        vm.startPrank(user1);
        token.approve(address(pool), 500e18);
        
        vm.expectEmit(true, false, false, true);
        emit Contributed(user1, 500e18);
        
        pool.contribute(500e18);
        vm.stopPrank();
        
        assertEq(pool.contributions(user1), 500e18);
        assertEq(pool.totalContributed(), 500e18);
        assertEq(token.balanceOf(address(pool)), 500e18);
    }

    function test_ContributeMultipleTimes() public {
        token.mint(user1, 1000e18);
        
        vm.startPrank(user1);
        token.approve(address(pool), 1000e18);
        
        pool.contribute(300e18);
        assertEq(pool.contributions(user1), 300e18);
        
        pool.contribute(200e18);
        assertEq(pool.contributions(user1), 500e18);
        assertEq(pool.totalContributed(), 500e18);
        
        vm.stopPrank();
    }

    function test_ContributeMultipleUsers() public {
        token.mint(user1, 1000e18);
        token.mint(user2, 1000e18);
        
        vm.startPrank(user1);
        token.approve(address(pool), 400e18);
        pool.contribute(400e18);
        vm.stopPrank();
        
        vm.startPrank(user2);
        token.approve(address(pool), 600e18);
        pool.contribute(600e18);
        vm.stopPrank();
        
        assertEq(pool.contributions(user1), 400e18);
        assertEq(pool.contributions(user2), 600e18);
        assertEq(pool.totalContributed(), 1000e18);
        assertTrue(pool.completed());
    }

    function test_ContributeReachTarget() public {
        token.mint(user1, 2000e18);
        
        vm.startPrank(user1);
        token.approve(address(pool), 1000e18);
        
        vm.expectEmit(false, false, false, false);
        emit TargetReached();
        
        pool.contribute(1000e18);
        vm.stopPrank();
        
        assertTrue(pool.completed());
        assertEq(pool.totalContributed(), 1000e18);
    }

    function test_ContributeExceedTarget() public {
        token.mint(user1, 2000e18);
        
        vm.startPrank(user1);
        token.approve(address(pool), 1500e18);
        pool.contribute(1500e18);
        vm.stopPrank();
        
        assertTrue(pool.completed());
        assertEq(pool.totalContributed(), 1500e18);
    }

    function test_ContributeZeroAmount() public {
        token.mint(user1, 1000e18);
        vm.startPrank(user1);
        token.approve(address(pool), 500e18);
        vm.expectRevert("amount 0");
        pool.contribute(0);
        vm.stopPrank();
    }

    function test_ContributeAfterDeadline() public {
        vm.warp(block.timestamp + 31 days);
        
        token.mint(user1, 1000e18);
        vm.startPrank(user1);
        token.approve(address(pool), 500e18);
        vm.expectRevert("deadline passed");
        pool.contribute(500e18);
        vm.stopPrank();
    }

    function test_WithdrawAfterTargetReached() public {
        token.mint(user1, 2000e18);
        token.mint(user2, 2000e18);
        
        // Contribute to reach target
        vm.startPrank(user1);
        token.approve(address(pool), 600e18);
        pool.contribute(600e18);
        vm.stopPrank();
        
        vm.startPrank(user2);
        token.approve(address(pool), 400e18);
        pool.contribute(400e18);
        vm.stopPrank();
        
        assertTrue(pool.completed());
        
        // Withdraw
        uint256 user1BalanceBefore = token.balanceOf(user1);
        
        vm.prank(user1);
        vm.expectEmit(true, false, false, false);
        emit Withdrawal(user1, 0);
        pool.withdraw();
        
        // Total: 1000e18, Treasury fee: 10e18 (1%), Net: 990e18
        // user1 contributed 600e18 (60%), should get: 594e18
        assertEq(token.balanceOf(user1), user1BalanceBefore + 594e18);
        assertEq(pool.contributions(user1), 0);
    }

    function test_WithdrawAfterDeadlineNotReached() public {
        token.mint(user1, 2000e18);
        token.mint(user2, 2000e18);
        
        // Contribute but don't reach target
        vm.startPrank(user1);
        token.approve(address(pool), 300e18);
        pool.contribute(300e18);
        vm.stopPrank();
        
        vm.startPrank(user2);
        token.approve(address(pool), 200e18);
        pool.contribute(200e18);
        vm.stopPrank();
        
        assertFalse(pool.completed());
        assertEq(pool.totalContributed(), 500e18);
        
        // Fast forward past deadline
        vm.warp(block.timestamp + 31 days);
        
        // Withdraw
        uint256 user1BalanceBefore = token.balanceOf(user1);
        
        vm.prank(user1);
        pool.withdraw();
        
        // Total: 500e18, Treasury fee: 5e18 (1%), Net: 495e18
        // user1 contributed 300e18 (60%), should get: 297e18
        assertEq(token.balanceOf(user1), user1BalanceBefore + 297e18);
        assertEq(pool.contributions(user1), 0);
    }

    function test_WithdrawTooEarly() public {
        token.mint(user1, 1000e18);
        
        vm.startPrank(user1);
        token.approve(address(pool), 500e18);
        pool.contribute(500e18);
        
        vm.expectRevert("not ready");
        pool.withdraw();
        vm.stopPrank();
    }

    function test_WithdrawNoContribution() public {
        // Reach target with other users
        token.mint(user1, 2000e18);
        
        vm.startPrank(user1);
        token.approve(address(pool), 1000e18);
        pool.contribute(1000e18);
        vm.stopPrank();
        
        // user2 tries to withdraw without contributing
        vm.prank(user2);
        vm.expectRevert("no contribution");
        pool.withdraw();
    }

    function test_WithdrawTwice() public {
        token.mint(user1, 2000e18);
        
        vm.startPrank(user1);
        token.approve(address(pool), 1000e18);
        pool.contribute(1000e18);
        vm.stopPrank();
        
        assertTrue(pool.completed());
        
        vm.startPrank(user1);
        pool.withdraw();
        
        vm.expectRevert("no contribution");
        pool.withdraw();
        vm.stopPrank();
    }

    function test_MultipleUsersWithdraw() public {
        token.mint(user1, 2000e18);
        token.mint(user2, 2000e18);
        token.mint(user3, 2000e18);
        
        // All contribute
        vm.startPrank(user1);
        token.approve(address(pool), 500e18);
        pool.contribute(500e18);
        vm.stopPrank();
        
        vm.startPrank(user2);
        token.approve(address(pool), 300e18);
        pool.contribute(300e18);
        vm.stopPrank();
        
        vm.startPrank(user3);
        token.approve(address(pool), 200e18);
        pool.contribute(200e18);
        vm.stopPrank();
        
        assertTrue(pool.completed());
        assertEq(pool.totalContributed(), 1000e18);
        
        // All withdraw
        uint256 user1BalanceBefore = token.balanceOf(user1);
        uint256 user2BalanceBefore = token.balanceOf(user2);
        uint256 user3BalanceBefore = token.balanceOf(user3);
        
        vm.prank(user1);
        pool.withdraw();
        
        vm.prank(user2);
        pool.withdraw();
        
        vm.prank(user3);
        pool.withdraw();
        
        // Total: 1000e18, Treasury fee: 10e18 (1%), Net: 990e18
        // user1: 500e18 (50%) = 495e18
        // user2: 300e18 (30%) = 297e18
        // user3: 200e18 (20%) = 198e18
        assertEq(token.balanceOf(user1), user1BalanceBefore + 495e18);
        assertEq(token.balanceOf(user2), user2BalanceBefore + 297e18);
        assertEq(token.balanceOf(user3), user3BalanceBefore + 198e18);
    }

    function test_ZeroTreasuryFee() public {
        // Create pool with 0% treasury fee
        address[] memory members = new address[](2);
        members[0] = user1;
        members[1] = user2;
        
        BaseSafeTarget zeroFeePool = new BaseSafeTarget(
            address(token),
            members,
            1000e18,
            block.timestamp + 30 days,
            0, // 0% treasury fee
            treasury
        );
        
        token.mint(user1, 2000e18);
        
        vm.startPrank(user1);
        token.approve(address(zeroFeePool), 1000e18);
        zeroFeePool.contribute(1000e18);
        vm.stopPrank();
        
        uint256 user1BalanceBefore = token.balanceOf(user1);
        uint256 treasuryBalanceBefore = token.balanceOf(treasury);
        
        vm.prank(user1);
        zeroFeePool.withdraw();
        
        // user1 gets full 1000e18, no treasury fee
        assertEq(token.balanceOf(user1), user1BalanceBefore + 1000e18);
        assertEq(token.balanceOf(treasury), treasuryBalanceBefore);
    }

    function test_ContributionTracking() public {
        token.mint(user1, 2000e18);
        
        vm.startPrank(user1);
        token.approve(address(pool), 1000e18);
        
        assertEq(pool.contributions(user1), 0);
        
        pool.contribute(300e18);
        assertEq(pool.contributions(user1), 300e18);
        
        pool.contribute(200e18);
        assertEq(pool.contributions(user1), 500e18);
        
        pool.contribute(100e18);
        assertEq(pool.contributions(user1), 600e18);
        
        vm.stopPrank();
        
        assertEq(pool.totalContributed(), 600e18);
    }

    function test_DeadlineTracking() public {
        uint256 expectedDeadline = block.timestamp + 30 days;
        assertEq(pool.deadline(), expectedDeadline);
        
        // Advance time but not past deadline
        vm.warp(block.timestamp + 15 days);
        
        // Should still be able to contribute
        token.mint(user1, 1000e18);
        vm.startPrank(user1);
        token.approve(address(pool), 100e18);
        pool.contribute(100e18);
        vm.stopPrank();
        
        assertEq(pool.contributions(user1), 100e18);
    }
}