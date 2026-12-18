// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

/// @title MultiSigWallet
/// @notice Holds ETH and executes owner-approved transactions after a threshold is met.
contract MultiSigWallet {
    struct Transaction {
        address to;
        uint256 value;
        bytes data;
        bool executed;
        uint256 approvalCount;
    }

    address[] public owners;
    mapping(address owner => bool isAuthorized) public isOwner;
    uint256 public requiredApprovals;

    Transaction[] private _transactions;
    mapping(uint256 transactionId => mapping(address owner => bool hasApproved)) public approved;
    uint256 private _reentrancyStatus = 1;

    event EtherReceived(address indexed sender, uint256 amount);
    event TransactionSubmitted(
        uint256 indexed transactionId, address indexed submitter, address indexed to, uint256 value, bytes data
    );
    event TransactionApproved(uint256 indexed transactionId, address indexed owner);
    event ApprovalRevoked(uint256 indexed transactionId, address indexed owner);
    event TransactionExecuted(
        uint256 indexed transactionId, address indexed executor, address indexed to, uint256 value
    );

    error NotOwner(address account);
    error InvalidOwners();
    error InvalidRequiredApprovals(uint256 requiredApprovals, uint256 ownerCount);
    error ZeroAddress();
    error InvalidTransaction(uint256 transactionId);
    error TransactionAlreadyExecuted(uint256 transactionId);
    error AlreadyApproved(uint256 transactionId, address owner);
    error NotApproved(uint256 transactionId, address owner);
    error InsufficientApprovals(uint256 transactionId, uint256 actual, uint256 required);
    error TransactionCallFailed(uint256 transactionId, bytes returnData);
    error ReentrantCall();

    modifier onlyOwner() {
        if (!isOwner[msg.sender]) revert NotOwner(msg.sender);
        _;
    }

    modifier nonReentrant() {
        if (_reentrancyStatus != 1) revert ReentrantCall();
        _reentrancyStatus = 2;
        _;
        _reentrancyStatus = 1;
    }

    /// @param owners_ Unique, nonzero addresses authorized to control this wallet.
    /// @param requiredApprovals_ Number of owner approvals required per transaction.
    constructor(address[] memory owners_, uint256 requiredApprovals_) {
        uint256 ownerCount = owners_.length;
        if (ownerCount == 0) revert InvalidOwners();
        if (requiredApprovals_ == 0 || requiredApprovals_ > ownerCount) {
            revert InvalidRequiredApprovals(requiredApprovals_, ownerCount);
        }

        for (uint256 i; i < ownerCount; ++i) {
            address owner = owners_[i];
            if (owner == address(0)) revert ZeroAddress();
            if (isOwner[owner]) revert InvalidOwners();

            isOwner[owner] = true;
            owners.push(owner);
        }

        requiredApprovals = requiredApprovals_;
    }

    /// @notice Accepts ETH deposits into the multisignature wallet.
    receive() external payable {
        emit EtherReceived(msg.sender, msg.value);
    }

    /// @notice Submits a transaction for owner review and approval.
    function submitTransaction(address to, uint256 value, bytes calldata data)
        external
        onlyOwner
        returns (uint256 transactionId)
    {
        if (to == address(0)) revert ZeroAddress();

        transactionId = _transactions.length;
        _transactions.push(Transaction({to: to, value: value, data: data, executed: false, approvalCount: 0}));

        emit TransactionSubmitted(transactionId, msg.sender, to, value, data);
    }

    /// @notice Approves a pending transaction once for the calling owner.
    function approveTransaction(uint256 transactionId) external onlyOwner {
        Transaction storage transaction = _getPendingTransaction(transactionId);
        if (approved[transactionId][msg.sender]) {
            revert AlreadyApproved(transactionId, msg.sender);
        }

        approved[transactionId][msg.sender] = true;
        ++transaction.approvalCount;

        emit TransactionApproved(transactionId, msg.sender);
    }

    /// @notice Revokes this owner's approval while the transaction is still pending.
    function revokeApproval(uint256 transactionId) external onlyOwner {
        Transaction storage transaction = _getPendingTransaction(transactionId);
        if (!approved[transactionId][msg.sender]) {
            revert NotApproved(transactionId, msg.sender);
        }

        approved[transactionId][msg.sender] = false;
        --transaction.approvalCount;

        emit ApprovalRevoked(transactionId, msg.sender);
    }

    /// @notice Executes a transaction after it reaches the approval threshold.
    function executeTransaction(uint256 transactionId) external nonReentrant onlyOwner {
        Transaction storage transaction = _getPendingTransaction(transactionId);
        uint256 approvalCount = transaction.approvalCount;
        if (approvalCount < requiredApprovals) {
            revert InsufficientApprovals(transactionId, approvalCount, requiredApprovals);
        }

        // Mark the transaction before the external call; a failed call reverts this update too.
        transaction.executed = true;
        emit TransactionExecuted(transactionId, msg.sender, transaction.to, transaction.value);

        // This wallet is designed to call owner-approved destinations with ETH.
        // forge-lint: disable-next-line(arbitrary-send-eth,reentrancy-eth)
        (bool success, bytes memory returnData) = transaction.to.call{value: transaction.value}(transaction.data);
        if (!success) revert TransactionCallFailed(transactionId, returnData);
    }

    /// @notice Returns the configured owner addresses.
    function getOwners() external view returns (address[] memory) {
        return owners;
    }

    /// @notice Returns a transaction's details, including approval count and execution status.
    function getTransaction(uint256 transactionId) external view returns (Transaction memory) {
        if (transactionId >= _transactions.length) revert InvalidTransaction(transactionId);
        return _transactions[transactionId];
    }

    /// @notice Returns the number of submitted transactions.
    function getTransactionCount() external view returns (uint256) {
        return _transactions.length;
    }

    function _getPendingTransaction(uint256 transactionId) private view returns (Transaction storage transaction) {
        if (transactionId >= _transactions.length) revert InvalidTransaction(transactionId);
        transaction = _transactions[transactionId];
        if (transaction.executed) revert TransactionAlreadyExecuted(transactionId);
    }
}
