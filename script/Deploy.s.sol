// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Script} from "forge-std/Script.sol";
import {MultiSigWallet} from "../src/MultiSigWallet.sol";

/// @notice Deploys a MultiSigWallet using owners and threshold from the environment.
contract Deploy is Script {
    function run() external returns (MultiSigWallet wallet) {
        address[] memory owners_ = vm.envAddress("OWNERS", ",");
        uint256 requiredApprovals_ = vm.envUint("REQUIRED_APPROVALS");

        vm.startBroadcast();
        wallet = new MultiSigWallet(owners_, requiredApprovals_);
        vm.stopBroadcast();
    }
}
