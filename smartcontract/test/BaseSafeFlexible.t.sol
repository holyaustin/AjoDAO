// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Test} from "forge-std/Test.sol";
import {BaseSafeFlexible} from "../src/BaseSafeFactory.sol";
import "@openzeppelin/contracts/token/ERC20/ERC20.sol";

contract BaseToken is ERC20 {
    constructor(string memory name, string memory symbol) ERC20(name, symbol) {
        _mint(msg.sender, 1000000e18);
    }

    function mint(address to, uint256 amount) external {
        _mint(to, amount);
    }
}

contract BaseSafeFlexibleTest is Test {
    BaseSafeFlexible public pool;
    BaseToken public token;
    address public treasury;
    address public user1;
    address public user2;
    address public user3;

    event Deposited(address indexed user, uint256 amount);
    event Withdrawn(address indexed user, uint256 amount, uint256 fee);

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
        
        pool = new BaseSafeFlexible(
            address(token),
            members,
            10e18, // minimumDeposit
            50, // withdrawalFeeBps (0.5%)
            treasury
        );
    }

    function test_Deployment() public {
        assertEq(address(pool.token()), address(token));
        assertEq(pool.treasury(), treasury);
        assertEq(pool.minimumDeposit(), 10e18);
        assertEq(pool.withdrawalFeeBps(), 50);
        assertEq(pool.totalBalance(), 0);
        assertEq(pool.members(0), user1);
        assertEq(pool.members(1), user2);
        assertEq(pool.members(2), user3);
    }

    function test_DeploymentWithInvalidToken() public {
        address[] memory members = new address[](2);
        members[0] = user1;
        members[1] = user2;
        
        vm.expectRevert("token 0");
        new BaseSafeFlexible(address(0), members, 10e18, 50, treasury);
    }

    function test_DeploymentWithInsufficientMembers() public {
        address[] memory members = new address[](1);
        members[0] = user1;
        
        vm.expectRevert("need >=2 members");
        new BaseSafeFlexible(address(token), members, 10e18, 50, treasury);
    }

    function test_DeploymentWithZeroMinimum() public {
        address[] memory members = new address[](2);
        members[0] = user1;
        members[1] = user2;
        
        vm.expectRevert("minimum 0");
        new BaseSafeFlexible(address(token), members, 0, 50, treasury);
    }

    function test_DeploymentWithZeroTreasury() public {
        address[] memory members = new address[](2);
        members[0] = user1;
        members[1] = user2;
        
        vm.expectRevert("treasury 0");
        new BaseSafeFlexible(address(token), members, 10e18, 50, address(0));
    }

    function test_Deposit() public {
        token.mint(user1, 1000e18);
        
        vm.startPrank(user1);
        token.approve(address(pool), 100e18);
        
        vm.expectEmit(true, false, false, true);
        emit Deposited(user1, 100e18);
        
        pool.deposit(100e18);
        vm.stopPrank();
        
        assertEq(pool.balances(user1), 100e18);
        assertEq(pool.totalBalance(), 100e18);
        assertEq(token.balanceOf(address(pool)), 100e18);
    }

    function test_DepositBelowMinimum() public {
        token.mint(user1, 1000e18);
        
        vm.startPrank(user1);
        token.approve(address(pool), 100e18);
        vm.expectRevert("below minimum");
        pool.deposit(5e18); // below 10e18 minimum
        vm.stopPrank();
    }

    function test_DepositMultipleTimes() public {
        token.mint(user1, 1000e18);
        
        vm.startPrank(user1);
        token.approve(address(pool), 300e18);
        
        pool.deposit(100e18);
        assertEq(pool.balances(user1), 100e18);
        assertEq(pool.totalBalance(), 100e18);
        
        pool.deposit(200e18);
        assertEq(pool.balances(user1), 300e18);
        assertEq(pool.totalBalance(), 300e18);
        
        vm.stopPrank();
    }

    function test_DepositMultipleUsers() public {
        token.mint(user1, 1000e18);
        token.mint(user2, 1000e18);
        
        vm.startPrank(user1);
        token.approve(address(pool), 100e18);
        pool.deposit(100e18);
        vm.stopPrank();
        
        vm.startPrank(user2);
        token.approve(address(pool), 200e18);
        pool.deposit(200e18);
        vm.stopPrank();
        
        assertEq(pool.balances(user1), 100e18);
        assertEq(pool.balances(user2), 200e18);
        assertEq(pool.totalBalance(), 300e18);
    }

    function test_Withdraw() public {
        token.mint(user1, 1000e18);
        
        vm.startPrank(user1);
        token.approve(address(pool), 100e18);
        pool.deposit(100e18);
        vm.stopPrank();
        
        uint256 balanceBefore = token.balanceOf(user1);
        uint256 treasuryBalanceBefore = token.balanceOf(treasury);
        
        vm.prank(user1);
        vm.expectEmit(true, false, false, true);
        emit Withdrawn(user1, 99.5e18, 0.5e18); // 100 - 0.5% fee = 99.5
        
        pool.withdraw(100e18);
        
        // User gets 99.5e18 (100 - 0.5% fee), treasury gets 0.5e18 fee
        assertEq(token.balanceOf(user1), balanceBefore + 99.5e18);
        assertEq(token.balanceOf(treasury), treasuryBalanceBefore + 0.5e18);
        assertEq(pool.balances(user1), 0);
        assertEq(pool.totalBalance(), 0);
    }

    function test_WithdrawPartial() public {
        token.mint(user1, 1000e18);
        
        vm.startPrank(user1);
        token.approve(address(pool), 100e18);
        pool.deposit(100e18);
        vm.stopPrank();
        
        uint256 balanceBefore = token.balanceOf(user1);
        
        vm.prank(user1);
        pool.withdraw(50e18);
        
        // User withdraws 50e18, gets 49.75e18 (50 - 0.5% fee), treasury gets 0.25e18
        assertEq(pool.balances(user1), 50e18);
        assertEq(pool.totalBalance(), 50e18);
        assertEq(token.balanceOf(user1), balanceBefore + 49.75e18);
    }

    function test_WithdrawInsufficientBalance() public {
        token.mint(user1, 1000e18);
        
        vm.startPrank(user1);
        token.approve(address(pool), 100e18);
        pool.deposit(100e18);
        vm.expectRevert("insufficient");
        pool.withdraw(200e18);
        vm.stopPrank();
    }

    function test_WithdrawWithoutDeposit() public {
        vm.prank(user1);
        vm.expectRevert("insufficient");
        pool.withdraw(10e18);
    }

    function test_WithdrawZeroFee() public {
        // Create pool with 0% withdrawal fee
        address[] memory members = new address[](2);
        members[0] = user1;
        members[1] = user2;
        
        BaseSafeFlexible zeroFeePool = new BaseSafeFlexible(
            address(token),
            members,
            10e18,
            0, // 0% withdrawal fee
            treasury
        );
        
        token.mint(user1, 1000e18);
        
        vm.startPrank(user1);
        token.approve(address(zeroFeePool), 100e18);
        zeroFeePool.deposit(100e18);
        vm.stopPrank();
        
        uint256 balanceBefore = token.balanceOf(user1);
        uint256 treasuryBalanceBefore = token.balanceOf(treasury);
        
        vm.prank(user1);
        zeroFeePool.withdraw(100e18);
        
        // User gets full 100e18, no fee to treasury
        assertEq(token.balanceOf(user1), balanceBefore + 100e18);
        assertEq(token.balanceOf(treasury), treasuryBalanceBefore);
    }

    function test_MultipleUsersDepositAndWithdraw() public {
        token.mint(user1, 1000e18);
        token.mint(user2, 1000e18);
        token.mint(user3, 1000e18);
        
        // All users deposit
        vm.startPrank(user1);
        token.approve(address(pool), 100e18);
        pool.deposit(100e18);
        vm.stopPrank();
        
        vm.startPrank(user2);
        token.approve(address(pool), 200e18);
        pool.deposit(200e18);
        vm.stopPrank();
        
        vm.startPrank(user3);
        token.approve(address(pool), 300e18);
        pool.deposit(300e18);
        vm.stopPrank();
        
        assertEq(pool.totalBalance(), 600e18);
        
        // User1 withdraws
        vm.prank(user1);
        pool.withdraw(50e18);
        
        assertEq(pool.balances(user1), 50e18);
        assertEq(pool.totalBalance(), 550e18);
        
        // User2 withdraws all
        vm.prank(user2);
        pool.withdraw(200e18);
        
        assertEq(pool.balances(user2), 0);
        assertEq(pool.totalBalance(), 350e18);
    }

    function test_BalanceTracking() public {
        token.mint(user1, 1000e18);
        
        vm.startPrank(user1);
        token.approve(address(pool), 1000e18);
        
        // Deposit multiple times
        pool.deposit(100e18);
        pool.deposit(200e18);
        pool.deposit(300e18);
        
        assertEq(pool.balances(user1), 600e18);
        assertEq(pool.totalBalance(), 600e18);
        
        // Withdraw partially
        pool.withdraw(150e18);
        
        assertEq(pool.balances(user1), 450e18);
        assertEq(pool.totalBalance(), 450e18);
        
        vm.stopPrank();
    }
}