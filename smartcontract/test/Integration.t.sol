// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Test} from "forge-std/Test.sol";
import {BaseSafeFactory} from "../src/BaseSafeFactory.sol";
import {BaseSafeRotational} from "../src/BaseSafeFactory.sol";
import {BaseSafeTarget} from "../src/BaseSafeFactory.sol";
import {BaseSafeFlexible} from "../src/BaseSafeFactory.sol";
import {BaseToken} from "../src/BaseToken.sol";

contract IntegrationTest is Test {
    BaseSafeFactory public factory;
    BaseToken public token;
    address public treasury;
    address public user1;
    address public user2;
    address public user3;

    event RotationalPoolCreated(address indexed poolAddress, address indexed creator);
    event TargetPoolCreated(address indexed poolAddress, address indexed creator);
    event FlexiblePoolCreated(address indexed poolAddress, address indexed creator);

    function setUp() public {
        treasury = address(0x100);
        user1 = address(0x1);
        user2 = address(0x2);
        user3 = address(0x3);
        
        token = new BaseToken("Base Safe Token", "BST");
        factory = new BaseSafeFactory(address(token), treasury);
    }

    function test_FactoryCreatesRotationalPool() public {
        address[] memory members = new address[](2);
        members[0] = user1;
        members[1] = user2;
        
        vm.prank(user1);
        address poolAddress = factory.createRotationalPool(
            members,
            100e18,
            7 days,
            100, // treasuryFeeBps
            50   // relayerFeeBps
        );
        
        BaseSafeRotational pool = BaseSafeRotational(poolAddress);
        assertEq(address(pool.token()), address(token));
        assertEq(pool.totalMembers(), 2);
        assertEq(pool.depositAmount(), 100e18);
        assertEq(pool.roundDuration(), 7 days);
        assertEq(pool.treasuryFeeBps(), 100);
        assertEq(pool.relayerFeeBps(), 50);
    }

    function test_FactoryCreatesTargetPool() public {
        address[] memory members = new address[](2);
        members[0] = user1;
        members[1] = user2;
        
        vm.prank(user1);
        address poolAddress = factory.createTargetPool(
            members,
            1000e18,
            block.timestamp + 30 days,
            100 // treasuryFeeBps
        );
        
        BaseSafeTarget pool = BaseSafeTarget(poolAddress);
        assertEq(address(pool.token()), address(token));
        assertEq(pool.totalMembers(), 2);
        assertEq(pool.targetAmount(), 1000e18);
        assertEq(pool.treasuryFeeBps(), 100);
    }

    function test_FactoryCreatesFlexiblePool() public {
        address[] memory members = new address[](2);
        members[0] = user1;
        members[1] = user2;
        
        vm.prank(user1);
        address poolAddress = factory.createFlexiblePool(
            members,
            10e18,  // minimumDeposit
            50      // withdrawalFeeBps
        );
        
        BaseSafeFlexible pool = BaseSafeFlexible(poolAddress);
        assertEq(address(pool.token()), address(token));
        assertEq(pool.minimumDeposit(), 10e18);
        assertEq(pool.withdrawalFeeBps(), 50);
    }

    function test_EndToEndRotationalFlow() public {
        // Create pool via factory
        address[] memory members = new address[](2);
        members[0] = user1;
        members[1] = user2;
        
        vm.prank(user1);
        address poolAddress = factory.createRotationalPool(
            members,
            100e18,
            1 days, // short duration for testing
            100,    // treasuryFeeBps
            50      // relayerFeeBps
        );
        
        BaseSafeRotational pool = BaseSafeRotational(poolAddress);
        
        // Mint tokens and deposit
        token.mint(user1, 1000e18);
        token.mint(user2, 1000e18);
        
        vm.startPrank(user1);
        token.approve(poolAddress, 100e18);
        pool.deposit();
        vm.stopPrank();
        
        vm.startPrank(user2);
        token.approve(poolAddress, 100e18);
        pool.deposit();
        vm.stopPrank();
        
        assertTrue(pool.hasDeposited(user1));
        assertTrue(pool.hasDeposited(user2));
        assertEq(token.balanceOf(poolAddress), 200e18);
        
        // Trigger payout
        vm.warp(block.timestamp + 1 days);
        
        uint256 user1BalanceBefore = token.balanceOf(user1);
        pool.triggerPayout();
        
        // Verify user1 received payout (200e18 - 1.5% fees = 197e18)
        assertEq(token.balanceOf(user1), user1BalanceBefore + 197e18);
        assertEq(pool.currentRound(), 1);
        assertTrue(pool.active());
    }

    function test_EndToEndTargetFlow() public {
        // Create pool via factory
        address[] memory members = new address[](2);
        members[0] = user1;
        members[1] = user2;
        
        vm.prank(user1);
        address poolAddress = factory.createTargetPool(
            members,
            1000e18,
            block.timestamp + 30 days,
            100 // treasuryFeeBps
        );
        
        BaseSafeTarget pool = BaseSafeTarget(poolAddress);
        
        // Contribute to reach target
        token.mint(user1, 2000e18);
        vm.startPrank(user1);
        token.approve(poolAddress, 1000e18);
        pool.contribute(1000e18);
        vm.stopPrank();
        
        assertTrue(pool.completed());
        assertEq(pool.totalContributed(), 1000e18);
        
        // Withdraw (1000e18 - 1% fee = 990e18)
        uint256 balanceBefore = token.balanceOf(user1);
        vm.prank(user1);
        pool.withdraw();
        assertEq(token.balanceOf(user1), balanceBefore + 990e18);
        assertEq(pool.contributions(user1), 0);
    }

    function test_EndToEndFlexibleFlow() public {
        // Create pool via factory
        address[] memory members = new address[](2);
        members[0] = user1;
        members[1] = user2;
        
        vm.prank(user1);
        address poolAddress = factory.createFlexiblePool(
            members,
            10e18,  // minimumDeposit
            50      // withdrawalFeeBps (0.5%)
        );
        
        BaseSafeFlexible pool = BaseSafeFlexible(poolAddress);
        
        // Deposit
        token.mint(user1, 1000e18);
        vm.startPrank(user1);
        token.approve(poolAddress, 100e18);
        pool.deposit(100e18);
        vm.stopPrank();
        
        assertEq(pool.balances(user1), 100e18);
        assertEq(pool.totalBalance(), 100e18);
        
        // Withdraw (100e18 - 0.5% fee = 99.5e18)
        uint256 balanceBefore = token.balanceOf(user1);
        vm.prank(user1);
        pool.withdraw(100e18);
        
        assertEq(token.balanceOf(user1), balanceBefore + 99.5e18);
        assertEq(pool.balances(user1), 0);
    }

    function test_MultiplePoolsFromFactory() public {
        address[] memory members = new address[](2);
        members[0] = user1;
        members[1] = user2;
        
        vm.prank(user1);
        address pool1 = factory.createRotationalPool(members, 100e18, 7 days, 100, 50);
        
        vm.prank(user2);
        address pool2 = factory.createTargetPool(members, 1000e18, block.timestamp + 30 days, 100);
        
        vm.prank(user1);
        address pool3 = factory.createFlexiblePool(members, 10e18, 50);
        
        assertEq(factory.allRotational().length, 1);
        assertEq(factory.allTarget().length, 1);
        assertEq(factory.allFlexible().length, 1);
        
        assertEq(factory.allRotational()[0], pool1);
        assertEq(factory.allTarget()[0], pool2);
        assertEq(factory.allFlexible()[0], pool3);
        
        assertTrue(pool1 != pool2);
        assertTrue(pool2 != pool3);
        assertTrue(pool1 != pool3);
    }

    function test_FactoryTracksPools() public {
        address[] memory members = new address[](3);
        members[0] = user1;
        members[1] = user2;
        members[2] = user3;
        
        // Create multiple pools of each type
        vm.startPrank(user1);
        factory.createRotationalPool(members, 100e18, 7 days, 100, 50);
        factory.createRotationalPool(members, 200e18, 14 days, 100, 50);
        factory.createTargetPool(members, 1000e18, block.timestamp + 30 days, 100);
        factory.createFlexiblePool(members, 10e18, 50);
        vm.stopPrank();
        
        assertEq(factory.allRotational().length, 2);
        assertEq(factory.allTarget().length, 1);
        assertEq(factory.allFlexible().length, 1);
    }

    function test_CompleteRotationalCycle() public {
        address[] memory members = new address[](3);
        members[0] = user1;
        members[1] = user2;
        members[2] = user3;
        
        vm.prank(user1);
        address poolAddress = factory.createRotationalPool(
            members,
            100e18,
            1 days,
            100,
            50
        );
        
        BaseSafeRotational pool = BaseSafeRotational(poolAddress);
        
        // Mint tokens
        token.mint(user1, 1000e18);
        token.mint(user2, 1000e18);
        token.mint(user3, 1000e18);
        
        // Complete all 3 rounds
        uint256 currentTime = block.timestamp;
        
        for (uint i = 0; i < 3; i++) {
            // All members deposit
            vm.startPrank(user1);
            token.approve(poolAddress, 100e18);
            pool.deposit();
            vm.stopPrank();
            
            vm.startPrank(user2);
            token.approve(poolAddress, 100e18);
            pool.deposit();
            vm.stopPrank();
            
            vm.startPrank(user3);
            token.approve(poolAddress, 100e18);
            pool.deposit();
            vm.stopPrank();
            
            // Trigger payout
            currentTime += 1 days;
            vm.warp(currentTime);
            pool.triggerPayout();
            
            assertEq(pool.currentRound(), i + 1);
        }
        
        // Pool should be inactive after all rounds
        assertFalse(pool.active());
        assertEq(pool.currentRound(), 3);
    }

    function test_MultiUserTargetContributions() public {
        address[] memory members = new address[](3);
        members[0] = user1;
        members[1] = user2;
        members[2] = user3;
        
        vm.prank(user1);
        address poolAddress = factory.createTargetPool(
            members,
            1000e18,
            block.timestamp + 30 days,
            100
        );
        
        BaseSafeTarget pool = BaseSafeTarget(poolAddress);
        
        // Mint and contribute
        token.mint(user1, 2000e18);
        token.mint(user2, 2000e18);
        token.mint(user3, 2000e18);
        
        vm.startPrank(user1);
        token.approve(poolAddress, 500e18);
        pool.contribute(500e18);
        vm.stopPrank();
        
        vm.startPrank(user2);
        token.approve(poolAddress, 300e18);
        pool.contribute(300e18);
        vm.stopPrank();
        
        vm.startPrank(user3);
        token.approve(poolAddress, 200e18);
        pool.contribute(200e18);
        vm.stopPrank();
        
        assertTrue(pool.completed());
        assertEq(pool.totalContributed(), 1000e18);
        
        // All withdraw
        uint256 user1Before = token.balanceOf(user1);
        uint256 user2Before = token.balanceOf(user2);
        uint256 user3Before = token.balanceOf(user3);
        
        vm.prank(user1);
        pool.withdraw();
        
        vm.prank(user2);
        pool.withdraw();
        
        vm.prank(user3);
        pool.withdraw();
        
        // Total: 1000e18, Fee: 10e18 (1%), Net: 990e18
        // user1: 50% = 495e18, user2: 30% = 297e18, user3: 20% = 198e18
        assertEq(token.balanceOf(user1), user1Before + 495e18);
        assertEq(token.balanceOf(user2), user2Before + 297e18);
        assertEq(token.balanceOf(user3), user3Before + 198e18);
    }

    function test_FlexiblePoolMultipleDepositsWithdrawals() public {
        address[] memory members = new address[](2);
        members[0] = user1;
        members[1] = user2;
        
        vm.prank(user1);
        address poolAddress = factory.createFlexiblePool(
            members,
            10e18,
            50 // 0.5% withdrawal fee
        );
        
        BaseSafeFlexible pool = BaseSafeFlexible(poolAddress);
        
        // Mint tokens
        token.mint(user1, 2000e18);
        token.mint(user2, 2000e18);
        
        // Multiple deposits
        vm.startPrank(user1);
        token.approve(poolAddress, 500e18);
        pool.deposit(100e18);
        pool.deposit(200e18);
        vm.stopPrank();
        
        vm.startPrank(user2);
        token.approve(poolAddress, 300e18);
        pool.deposit(300e18);
        vm.stopPrank();
        
        assertEq(pool.balances(user1), 300e18);
        assertEq(pool.balances(user2), 300e18);
        assertEq(pool.totalBalance(), 600e18);
        
        // Partial withdrawal
        vm.prank(user1);
        pool.withdraw(150e18);
        
        assertEq(pool.balances(user1), 150e18);
        assertEq(pool.totalBalance(), 450e18);
    }

    function test_FactoryOwnershipFunctions() public {
        address newTreasury = address(0x200);
        
        // Owner can update treasury
        factory.setTreasury(newTreasury);
        assertEq(factory.treasury(), newTreasury);
        
        // Non-owner cannot update treasury
        vm.prank(user1);
        vm.expectRevert();
        factory.setTreasury(treasury);
    }
}