// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Test} from "forge-std/Test.sol";
import {BaseToken} from "../src/BaseToken.sol";

contract BaseTokenTest is Test {
    BaseToken public token;
    address public owner;
    address public user1;
    address public user2;

    function setUp() public {
        owner = address(this);
        user1 = address(0x1);
        user2 = address(0x2);
        
        token = new BaseToken("Base Safe Token", "BST");
    }

    function test_Deployment() public {
        assertEq(token.name(), "Base Safe Token");
        assertEq(token.symbol(), "BST");
        assertEq(token.decimals(), 18);
        assertEq(token.owner(), owner);
        assertEq(token.totalSupply(), 0);
    }

    function test_Mint() public {
        uint256 amount = 1000e18;
        token.mint(user1, amount);
        
        assertEq(token.balanceOf(user1), amount);
        assertEq(token.totalSupply(), amount);
    }

    function test_MintMultiple() public {
        token.mint(user1, 100e18);
        token.mint(user2, 200e18);
        
        assertEq(token.balanceOf(user1), 100e18);
        assertEq(token.balanceOf(user2), 200e18);
        assertEq(token.totalSupply(), 300e18);
    }

    function test_MintToSameAddressMultipleTimes() public {
        token.mint(user1, 100e18);
        assertEq(token.balanceOf(user1), 100e18);
        
        token.mint(user1, 200e18);
        assertEq(token.balanceOf(user1), 300e18);
        assertEq(token.totalSupply(), 300e18);
    }

    function test_MintFuzz(uint256 amount) public {
        vm.assume(amount < type(uint256).max / 2);
        token.mint(user1, amount);
        assertEq(token.balanceOf(user1), amount);
    }

    function test_TransferOwnership() public {
        token.transferOwnership(user1);
        assertEq(token.owner(), user1);
    }

    function test_OnlyOwnerCanMint() public {
        // Owner can mint
        token.mint(user1, 100e18);
        assertEq(token.balanceOf(user1), 100e18);
        
        // Transfer ownership to user1
        token.transferOwnership(user1);
        
        // user1 (new owner) can mint
        vm.prank(user1);
        token.mint(user2, 100e18);
        assertEq(token.balanceOf(user2), 100e18);
        
        // user2 (not owner) cannot mint
        vm.prank(user2);
        vm.expectRevert();
        token.mint(user2, 100e18);
    }

    function test_OnlyOwnerCanTransferOwnership() public {
        // Non-owner cannot transfer ownership
        vm.prank(user1);
        vm.expectRevert();
        token.transferOwnership(user1);
        
        // Owner can transfer ownership
        token.transferOwnership(user1);
        assertEq(token.owner(), user1);
    }

    function test_ERC20Transfer() public {
        token.mint(owner, 1000e18);
        token.transfer(user1, 500e18);
        
        assertEq(token.balanceOf(owner), 500e18);
        assertEq(token.balanceOf(user1), 500e18);
    }

    function test_ERC20TransferFrom() public {
        token.mint(owner, 1000e18);
        token.approve(user1, 500e18);
        
        assertEq(token.allowance(owner, user1), 500e18);
        
        vm.prank(user1);
        token.transferFrom(owner, user2, 300e18);
        
        assertEq(token.balanceOf(owner), 700e18);
        assertEq(token.balanceOf(user2), 300e18);
        assertEq(token.allowance(owner, user1), 200e18);
    }

    function test_ERC20ApproveAndTransferFrom() public {
        token.mint(owner, 1000e18);
        token.approve(user1, 300e18);
        
        vm.prank(user1);
        token.transferFrom(owner, user2, 300e18);
        
        assertEq(token.balanceOf(owner), 700e18);
        assertEq(token.balanceOf(user2), 300e18);
        assertEq(token.allowance(owner, user1), 0);
    }

    function test_ERC20TransferInsufficientBalance() public {
        token.mint(owner, 100e18);
        
        vm.expectRevert();
        token.transfer(user1, 200e18);
    }

    function test_ERC20TransferFromInsufficientAllowance() public {
        token.mint(owner, 1000e18);
        token.approve(user1, 100e18);
        
        vm.prank(user1);
        vm.expectRevert();
        token.transferFrom(owner, user2, 200e18);
    }

    function test_ERC20TransferToZeroAddress() public {
        token.mint(owner, 1000e18);
        
        vm.expectRevert();
        token.transfer(address(0), 100e18);
    }

    function test_MintToZeroAddress() public {
        vm.expectRevert();
        token.mint(address(0), 100e18);
    }

    function test_Burn() public {
        token.mint(owner, 1000e18);
        assertEq(token.totalSupply(), 1000e18);
        
        // ERC20 doesn't have burn by default, but we can transfer to address(0) won't work
        // or transfer to a burn address
        token.transfer(address(0xdead), 100e18);
        
        assertEq(token.balanceOf(owner), 900e18);
        assertEq(token.balanceOf(address(0xdead)), 100e18);
        assertEq(token.totalSupply(), 1000e18); // Total supply doesn't decrease
    }

    function test_MultipleUsersTransactions() public {
        // Mint to multiple users
        token.mint(user1, 500e18);
        token.mint(user2, 300e18);
        
        // user1 transfers to user2
        vm.prank(user1);
        token.transfer(user2, 100e18);
        
        assertEq(token.balanceOf(user1), 400e18);
        assertEq(token.balanceOf(user2), 400e18);
        
        // user2 approves user1 and user1 transfers from user2
        vm.prank(user2);
        token.approve(user1, 200e18);
        
        vm.prank(user1);
        token.transferFrom(user2, user1, 150e18);
        
        assertEq(token.balanceOf(user1), 550e18);
        assertEq(token.balanceOf(user2), 250e18);
        assertEq(token.allowance(user2, user1), 50e18);
    }
}