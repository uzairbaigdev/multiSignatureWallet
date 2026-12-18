// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Test} from "forge-std/Test.sol";
import {MultiSigWallet} from "../src/MultiSigWallet.sol";

contract RevertingTarget {
    error Rejected();

    fallback() external payable {
        revert Rejected();
    }
}

contract ReentrantTarget {
    MultiSigWallet private wallet;
    bool public reentryBlocked;

    function configure(MultiSigWallet wallet_) external {
        wallet = wallet_;
    }

    receive() external payable {
        try wallet.executeTransaction(0) {}
        catch {
            reentryBlocked = true;
        }
    }
}

contract MultiSigWalletTest is Test {
    MultiSigWallet private wallet;
    address private ownerOne = makeAddr("ownerOne");
    address private ownerTwo = makeAddr("ownerTwo");
    address private ownerThree = makeAddr("ownerThree");
    address private recipient = makeAddr("recipient");

    function setUp() public {
        address[] memory owners_ = new address[](3);
        owners_[0] = ownerOne;
        owners_[1] = ownerTwo;
        owners_[2] = ownerThree;
        wallet = new MultiSigWallet(owners_, 2);
        vm.deal(address(wallet), 10 ether);
    }

    function testConstructorStoresOwnersAndThreshold() public view {
        assertEq(wallet.getOwners().length, 3);
        assertEq(wallet.getOwners()[0], ownerOne);
        assertTrue(wallet.isOwner(ownerOne));
        assertEq(wallet.requiredApprovals(), 2);
    }

    function testConstructorRejectsEmptyOwners() public {
        address[] memory owners_ = new address[](0);
        vm.expectRevert(MultiSigWallet.InvalidOwners.selector);
        new MultiSigWallet(owners_, 1);
    }

    function testConstructorRejectsInvalidThreshold() public {
        address[] memory owners_ = new address[](2);
        owners_[0] = ownerOne;
        owners_[1] = ownerTwo;

        vm.expectRevert(abi.encodeWithSelector(MultiSigWallet.InvalidRequiredApprovals.selector, 0, 2));
        new MultiSigWallet(owners_, 0);

        vm.expectRevert(abi.encodeWithSelector(MultiSigWallet.InvalidRequiredApprovals.selector, 3, 2));
        new MultiSigWallet(owners_, 3);
    }

    function testConstructorRejectsZeroAndDuplicateOwners() public {
        address[] memory owners_ = new address[](1);
        owners_[0] = address(0);
        vm.expectRevert(MultiSigWallet.ZeroAddress.selector);
        new MultiSigWallet(owners_, 1);

        owners_ = new address[](2);
        owners_[0] = ownerOne;
        owners_[1] = ownerOne;
        vm.expectRevert(MultiSigWallet.InvalidOwners.selector);
        new MultiSigWallet(owners_, 1);
    }

    function testSubmitTransactionStoresDetailsAndReturnsId() public {
        vm.prank(ownerOne);
        uint256 transactionId = wallet.submitTransaction(recipient, 1 ether, hex"1234");

        MultiSigWallet.Transaction memory transaction = wallet.getTransaction(transactionId);
        assertEq(transactionId, 0);
        assertEq(transaction.to, recipient);
        assertEq(transaction.value, 1 ether);
        assertEq(transaction.data, hex"1234");
        assertFalse(transaction.executed);
        assertEq(transaction.approvalCount, 0);
        assertEq(wallet.getTransactionCount(), 1);
    }

    function testNonOwnerCannotSubmitOrApprove() public {
        vm.prank(recipient);
        vm.expectRevert(abi.encodeWithSelector(MultiSigWallet.NotOwner.selector, recipient));
        wallet.submitTransaction(recipient, 0, "");

        uint256 transactionId = _submit(recipient, 0, "");
        vm.prank(recipient);
        vm.expectRevert(abi.encodeWithSelector(MultiSigWallet.NotOwner.selector, recipient));
        wallet.approveTransaction(transactionId);
    }

    function testApprovalsTrackOwnersAndRejectDuplicates() public {
        uint256 transactionId = _submit(recipient, 0, "");

        vm.prank(ownerOne);
        wallet.approveTransaction(transactionId);
        assertTrue(wallet.approved(transactionId, ownerOne));
        assertEq(wallet.getTransaction(transactionId).approvalCount, 1);

        vm.prank(ownerOne);
        vm.expectRevert(abi.encodeWithSelector(MultiSigWallet.AlreadyApproved.selector, transactionId, ownerOne));
        wallet.approveTransaction(transactionId);
    }

    function testOwnerCanRevokeApprovalBeforeExecution() public {
        uint256 transactionId = _submit(recipient, 0, "");
        vm.prank(ownerOne);
        wallet.approveTransaction(transactionId);

        vm.prank(ownerOne);
        wallet.revokeApproval(transactionId);

        assertFalse(wallet.approved(transactionId, ownerOne));
        assertEq(wallet.getTransaction(transactionId).approvalCount, 0);
    }

    function testTransactionExecutesAfterThresholdAndTransfersEther() public {
        uint256 transactionId = _submit(recipient, 1 ether, "");
        _approveAs(ownerOne, transactionId);
        _approveAs(ownerTwo, transactionId);

        vm.prank(ownerThree);
        wallet.executeTransaction(transactionId);

        assertEq(recipient.balance, 1 ether);
        assertEq(address(wallet).balance, 9 ether);
        assertTrue(wallet.getTransaction(transactionId).executed);
    }

    function testCannotExecuteBeforeApprovalThreshold() public {
        uint256 transactionId = _submit(recipient, 0, "");
        _approveAs(ownerOne, transactionId);

        vm.prank(ownerOne);
        vm.expectRevert(abi.encodeWithSelector(MultiSigWallet.InsufficientApprovals.selector, transactionId, 1, 2));
        wallet.executeTransaction(transactionId);
    }

    function testExecutionRevertLeavesTransactionPending() public {
        RevertingTarget target = new RevertingTarget();
        uint256 transactionId = _submit(address(target), 0, hex"abcd");
        _approveAs(ownerOne, transactionId);
        _approveAs(ownerTwo, transactionId);

        bytes memory targetError = abi.encodeWithSelector(RevertingTarget.Rejected.selector);
        vm.prank(ownerOne);
        vm.expectRevert(
            abi.encodeWithSelector(MultiSigWallet.TransactionCallFailed.selector, transactionId, targetError)
        );
        wallet.executeTransaction(transactionId);

        assertFalse(wallet.getTransaction(transactionId).executed);
    }

    function testReceiveAcceptsEther() public {
        vm.deal(ownerOne, 1 ether);
        vm.prank(ownerOne);
        (bool success,) = address(wallet).call{value: 1 ether}("");

        assertTrue(success);
        assertEq(address(wallet).balance, 11 ether);
    }

    function testGetTransactionRejectsUnknownId() public {
        vm.expectRevert(abi.encodeWithSelector(MultiSigWallet.InvalidTransaction.selector, 0));
        wallet.getTransaction(0);
    }

    function testReentrantExecutionIsBlocked() public {
        ReentrantTarget target = new ReentrantTarget();
        target.configure(wallet);
        uint256 transactionId = _submit(address(target), 1 wei, "");
        _approveAs(ownerOne, transactionId);
        _approveAs(ownerTwo, transactionId);

        vm.prank(ownerOne);
        wallet.executeTransaction(transactionId);

        assertTrue(target.reentryBlocked());
        assertTrue(wallet.getTransaction(transactionId).executed);
    }

    function _submit(address to, uint256 value, bytes memory data) private returns (uint256) {
        vm.prank(ownerOne);
        return wallet.submitTransaction(to, value, data);
    }

    function _approveAs(address owner, uint256 transactionId) private {
        vm.prank(owner);
        wallet.approveTransaction(transactionId);
    }
}
