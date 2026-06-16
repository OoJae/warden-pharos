// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Script, console2} from "forge-std/Script.sol";
import {Warden} from "../src/warden/Warden.sol";

/// @title  DeployWarden — deploys the Warden treasury spend-guardrail to the Pharos Atlantic testnet.
/// @notice Reads the deployer key from the PRIVATE_KEY environment variable (never hardcode it). Run with:
///           forge script script/DeployWarden.s.sol:DeployWarden --rpc-url $RPC --private-key $PRIVATE_KEY --broadcast
///         Omit --broadcast for a dry run.
contract DeployWarden is Script {
    function run() external returns (Warden warden) {
        uint256 deployerKey = vm.envUint("PRIVATE_KEY");
        vm.startBroadcast(deployerKey);
        warden = new Warden();
        vm.stopBroadcast();
        console2.log("Chain ID: ", block.chainid);
        console2.log("Warden:   ", address(warden));
    }
}
