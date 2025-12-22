// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Test} from "forge-std/Test.sol";
import {BaseSafeRotational} from "../src/BaseSafeFactory.sol";
import "@openzeppelin/contracts/token/ERC20/ERC20.sol";

contract BaseToken is ERC20 {
    constructor(string memory name, string memory symbol) ERC20(name, symbol) {
        _mint(msg.sender, 1000000e18);
    }

    function mint(address to, uint256 amount) external {
        _mint(to, amount);
    }
}

contract BaseSafeRotationalTest is Test {
    BaseSafeRotational public pool;
    BaseToken public token;
    address public treasury;
    address public user1;
    address public user2;
    address public user3;

    event Deposit(address indexed user, uint256 amount);
    event Payout(address indexed beneficiary, uint256 amount, uint256 treasuryCut, uint256 relayerCut);
    event Slashed(address indexed offender, uint256 penalty);
    event PoolCompleted();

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
        
        pool = new BaseSafeRotational(
            address(token),
            members,
            100e18, // depositAmount
            7 days, // roundDuration
            100, // treasuryFeeBps (1%)
            50, // relayerFeeBps (0.5%)
            treasury
        );
    }

    function test_Deployment() public view {
        assertEq(address(pool.token()), address(token));
        assertEq(pool.treasury(), treasury);
        assertEq(pool.totalMembers(), 3);
        assertEq(pool.depositAmount(), 100e18);
        assertEq(pool.roundDuration(), 7 days);
        assertEq(pool.treasuryFeeBps(), 100);
        assertEq(pool.relayerFeeBps(), 50);
        assertEq(pool.currentRound(), 0);
        assertTrue(pool.active());
        assertEq(pool.members(0), user1);
        assertEq(pool.members(1), user2);
        assertEq(pool.members(2), user3);
    }

    function test_DeploymentWithZeroToken() public {
        address[] memory members = new address[](2);
        members[0] = user1;
        members[1] = user2;
        
        vm.expectRevert("token 0");
        new BaseSafeRotational(address(0), members, 100e18, 7 days, 100, 50, treasury);
    }

    function test_DeploymentWithInsufficientMembers() public {
        address[] memory members = new address[](1);
        members[0] = user1;
        
        vm.expectRevert("need >=2 members");
        new BaseSafeRotational(address(token), members, 100e18, 7 days, 100, 50, treasury);
    }

    function test_DeploymentWithZeroDeposit() public {
        address[] memory members = new address[](2);
        members[0] = user1;
        members[1] = user2;
        
        vm.expectRevert("deposit 0");
        new BaseSafeRotational(address(token), members, 0, 7 days, 100, 50, treasury);
    }

    function test_DeploymentWithZeroRoundDuration() public {
        address[] memory members = new address[](2);
        members[0] = user1;
        members[1] = user2;
        
        vm.expectRevert("roundDuration 0");
        new BaseSafeRotational(address(token), members, 100e18, 0, 100, 50, treasury);
    }

    function test_DeploymentWithZeroTreasury() public {
        address[] memory members = new address[](2);
        members[0] = user1;
        members[1] = user2;
        
        vm.expectRevert("treasury 0");
        new BaseSafeRotational(address(token), members, 100e18, 7 days, 100, 50, address(0));
    }

    function test_Deposit() public {
        token.mint(user1, 1000e18);
        vm.startPrank(user1);
        token.approve(address(pool), 100e18);
        
        vm.expectEmit(true, false, false, true);
        emit Deposit(user1, 100e18);
        
        pool.deposit();
        vm.stopPrank();
        
        assertTrue(pool.hasDeposited(user1));
        assertEq(token.balanceOf(address(pool)), 100e18);
    }

    function test_DepositMultipleMembers() public {
        token.mint(user1, 1000e18);
        token.mint(user2, 1000e18);
        
        vm.startPrank(user1);
        token.approve(address(pool), 100e18);
        pool.deposit();
        vm.stopPrank();
        
        vm.startPrank(user2);
        token.approve(address(pool), 100e18);
        pool.deposit();
        vm.stopPrank();
        
        assertTrue(pool.hasDeposited(user1));
        assertTrue(pool.hasDeposited(user2));
        assertEq(token.balanceOf(address(pool)), 200e18);
    }

    function test_DepositNotMember() public {
        address nonMember = address(0x999);
        token.mint(nonMember, 1000e18);
        
        vm.startPrank(nonMember);
        token.approve(address(pool), 100e18);
        vm.expectRevert("not member");
        pool.deposit();
        vm.stopPrank();
    }

    function test_DepositAlreadyDeposited() public {
        token.mint(user1, 1000e18);
        
        vm.startPrank(user1);
        token.approve(address(pool), 200e18);
        pool.deposit();
        vm.expectRevert("already deposited");
        pool.deposit();
        vm.stopPrank();
    }

    function test_TriggerPayout() public {
        // All members deposit
        token.mint(user1, 1000e18);
        token.mint(user2, 1000e18);
        token.mint(user3, 1000e18);
        
        vm.startPrank(user1);
        token.approve(address(pool), 100e18);
        pool.deposit();
        vm.stopPrank();
        
        vm.startPrank(user2);
        token.approve(address(pool), 100e18);
        pool.deposit();
        vm.stopPrank();
        
        vm.startPrank(user3);
        token.approve(address(pool), 100e18);
        pool.deposit();
        vm.stopPrank();
        
        // Fast forward time
        vm.warp(block.timestamp + 7 days);
        
        uint256 balanceBefore = token.balanceOf(user1);
        uint256 treasuryBalanceBefore = token.balanceOf(treasury);
        address relayer = address(0x999);
        uint256 relayerBalanceBefore = token.balanceOf(relayer);
        
        vm.expectEmit(true, false, false, false);
        emit Payout(user1, 0, 0, 0); // We only check the indexed parameter
        
        vm.prank(relayer);
        pool.triggerPayout();
        
        // Total: 300e18, Treasury: 3e18 (1%), Relayer: 1.5e18 (0.5%), Payout: 295.5e18
        assertEq(token.balanceOf(user1), balanceBefore + 295.5e18);
        assertEq(token.balanceOf(treasury), treasuryBalanceBefore + 3e18);
        assertEq(token.balanceOf(relayer), relayerBalanceBefore + 1.5e18);
        assertEq(pool.currentRound(), 1);
        assertFalse(pool.hasDeposited(user1));
        assertFalse(pool.hasDeposited(user2));
        assertFalse(pool.hasDeposited(user3));
    }

    function test_TriggerPayoutTooEarly() public {
        token.mint(user1, 1000e18);
        vm.startPrank(user1);
        token.approve(address(pool), 100e18);
        pool.deposit();
        vm.stopPrank();
        
        vm.expectRevert("too early");
        pool.triggerPayout();
    }

    function test_TriggerPayoutNoDeposits() public {
        vm.warp(block.timestamp + 7 days);
        
        vm.expectRevert("no deposits");
        pool.triggerPayout();
    }

    function test_TriggerPayoutPartialDeposits() public {
        // Only 2 out of 3 members deposit
        token.mint(user1, 1000e18);
        token.mint(user2, 1000e18);
        
        vm.startPrank(user1);
        token.approve(address(pool), 100e18);
        pool.deposit();
        vm.stopPrank();
        
        vm.startPrank(user2);
        token.approve(address(pool), 100e18);
        pool.deposit();
        vm.stopPrank();
        
        // user3 doesn't deposit
        
        vm.warp(block.timestamp + 7 days);
        
        uint256 balanceBefore = token.balanceOf(user1);
        
        pool.triggerPayout();
        
        // Total: 200e18 (only 2 deposits), Treasury: 2e18 (1%), Relayer: 1e18 (0.5%), Payout: 197e18
        assertEq(token.balanceOf(user1), balanceBefore + 197e18);
        assertEq(pool.currentRound(), 1);
    }

    function test_TriggerPayoutMultipleRounds() public {
        // Store initial timestamp
        uint256 startTime = block.timestamp;
        
        // Round 1: user1 is beneficiary
        token.mint(user1, 1000e18);
        token.mint(user2, 1000e18);
        token.mint(user3, 1000e18);
        
        vm.startPrank(user1);
        token.approve(address(pool), 100e18);
        pool.deposit();
        vm.stopPrank();
        
        vm.startPrank(user2);
        token.approve(address(pool), 100e18);
        pool.deposit();
        vm.stopPrank();
        
        vm.startPrank(user3);
        token.approve(address(pool), 100e18);
        pool.deposit();
        vm.stopPrank();
        
        vm.warp(startTime + 7 days);
        
        uint256 user1BalanceBefore = token.balanceOf(user1);
        pool.triggerPayout();
        assertEq(token.balanceOf(user1), user1BalanceBefore + 295.5e18);
        assertEq(pool.currentRound(), 1);
        assertTrue(pool.active());
        
        // Round 2: user2 is beneficiary
        uint256 round2StartTime = block.timestamp;
        token.mint(user1, 1000e18);
        token.mint(user2, 1000e18);
        token.mint(user3, 1000e18);
        
        vm.startPrank(user1);
        token.approve(address(pool), 100e18);
        pool.deposit();
        vm.stopPrank();
        
        vm.startPrank(user2);
        token.approve(address(pool), 100e18);
        pool.deposit();
        vm.stopPrank();
        
        vm.startPrank(user3);
        token.approve(address(pool), 100e18);
        pool.deposit();
        vm.stopPrank();
        
        vm.warp(round2StartTime + 7 days);
        
        uint256 user2BalanceBefore = token.balanceOf(user2);
        pool.triggerPayout();
        assertEq(token.balanceOf(user2), user2BalanceBefore + 295.5e18);
        assertEq(pool.currentRound(), 2);
        assertTrue(pool.active());
    }

    function test_TriggerPayoutAfterAllRounds() public {
        // Complete all 3 rounds
        uint256 currentTime = block.timestamp;
        
        for (uint i = 0; i < 3; i++) {
            token.mint(user1, 1000e18);
            token.mint(user2, 1000e18);
            token.mint(user3, 1000e18);
            
            vm.startPrank(user1);
            token.approve(address(pool), 100e18);
            pool.deposit();
            vm.stopPrank();
            
            vm.startPrank(user2);
            token.approve(address(pool), 100e18);
            pool.deposit();
            vm.stopPrank();
            
            vm.startPrank(user3);
            token.approve(address(pool), 100e18);
            pool.deposit();
            vm.stopPrank();
            
            currentTime += 7 days;
            vm.warp(currentTime);
            
            if (i == 2) {
                // Last round should emit PoolCompleted
                vm.expectEmit(false, false, false, false);
                emit PoolCompleted();
            }
            
            pool.triggerPayout();
        }
        
        assertFalse(pool.active());
        assertEq(pool.currentRound(), 3);
    }

    function test_DepositInactivePool() public {
        // Complete all rounds to deactivate
        uint256 currentTime = block.timestamp;
        
        for (uint i = 0; i < 3; i++) {
            token.mint(user1, 1000e18);
            token.mint(user2, 1000e18);
            token.mint(user3, 1000e18);
            
            vm.startPrank(user1);
            token.approve(address(pool), 100e18);
            pool.deposit();
            vm.stopPrank();
            
            vm.startPrank(user2);
            token.approve(address(pool), 100e18);
            pool.deposit();
            vm.stopPrank();
            
            vm.startPrank(user3);
            token.approve(address(pool), 100e18);
            pool.deposit();
            vm.stopPrank();
            
            currentTime += 7 days;
            vm.warp(currentTime);
            pool.triggerPayout();
        }
        
        // Try to deposit after pool is inactive
        token.mint(user1, 1000e18);
        vm.startPrank(user1);
        token.approve(address(pool), 100e18);
        vm.expectRevert("inactive");
        pool.deposit();
        vm.stopPrank();
    }

    function test_TriggerPayoutInactivePool() public {
        // Complete all rounds
        uint256 currentTime = block.timestamp;
        
        for (uint i = 0; i < 3; i++) {
            token.mint(user1, 1000e18);
            token.mint(user2, 1000e18);
            token.mint(user3, 1000e18);
            
            vm.startPrank(user1);
            token.approve(address(pool), 100e18);
            pool.deposit();
            vm.stopPrank();
            
            vm.startPrank(user2);
            token.approve(address(pool), 100e18);
            pool.deposit();
            vm.stopPrank();
            
            vm.startPrank(user3);
            token.approve(address(pool), 100e18);
            pool.deposit();
            vm.stopPrank();
            
            currentTime += 7 days;
            vm.warp(currentTime);
            pool.triggerPayout();
        }
        
        vm.expectRevert("inactive");
        pool.triggerPayout();
    }

    function test_IsMember() public view {
        assertTrue(pool.isMember(user1));
        assertTrue(pool.isMember(user2));
        assertTrue(pool.isMember(user3));
        assertFalse(pool.isMember(address(0x999)));
    }

    function test_MembersArray() public view {
        // Access members via public array
        assertEq(pool.members(0), user1);
        assertEq(pool.members(1), user2);
        assertEq(pool.members(2), user3);
    }

    function test_NextPayoutTime() public {
        uint256 initialTime = block.timestamp;
        uint256 expectedTime = initialTime + 7 days;
        assertEq(pool.nextPayoutTime(), expectedTime);
        
        // After payout, time should be updated
        token.mint(user1, 1000e18);
        token.mint(user2, 1000e18);
        token.mint(user3, 1000e18);
        
        vm.startPrank(user1);
        token.approve(address(pool), 100e18);
        pool.deposit();
        vm.stopPrank();
        
        vm.startPrank(user2);
        token.approve(address(pool), 100e18);
        pool.deposit();
        vm.stopPrank();
        
        vm.startPrank(user3);
        token.approve(address(pool), 100e18);
        pool.deposit();
        vm.stopPrank();
        
        vm.warp(initialTime + 7 days);
        pool.triggerPayout();
        
        // Next payout time should be current time + 7 days
        expectedTime = block.timestamp + 7 days;
        assertEq(pool.nextPayoutTime(), expectedTime);
    }

    function test_ZeroFees() public {
        // Create pool with 0% fees
        address[] memory members = new address[](2);
        members[0] = user1;
        members[1] = user2;
        
        BaseSafeRotational zeroFeePool = new BaseSafeRotational(
            address(token),
            members,
            100e18,
            7 days,
            0, // 0% treasury fee
            0, // 0% relayer fee
            treasury
        );
        
        token.mint(user1, 1000e18);
        token.mint(user2, 1000e18);
        
        vm.startPrank(user1);
        token.approve(address(zeroFeePool), 100e18);
        zeroFeePool.deposit();
        vm.stopPrank();
        
        vm.startPrank(user2);
        token.approve(address(zeroFeePool), 100e18);
        zeroFeePool.deposit();
        vm.stopPrank();
        
        vm.warp(block.timestamp + 7 days);
        
        uint256 user1BalanceBefore = token.balanceOf(user1);
        uint256 treasuryBalanceBefore = token.balanceOf(treasury);
        
        zeroFeePool.triggerPayout();
        
        // user1 gets full 200e18, no fees
        assertEq(token.balanceOf(user1), user1BalanceBefore + 200e18);
        assertEq(token.balanceOf(treasury), treasuryBalanceBefore);
    }
}