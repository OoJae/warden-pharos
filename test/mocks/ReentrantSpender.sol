// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Warden} from "../../src/warden/Warden.sol";

/// @dev Malicious native recipient that tries to re-enter Warden during a spend payout. With the
///      ReentrancyGuard, the re-entrant `requestSpend` reverts, the native `.call` fails, and the whole
///      spend reverts — proving the vault cannot be drained beyond policy via reentrancy.
contract ReentrantSpender {
    Warden public immutable warden;
    address public account;
    address public token;
    uint256 public amount;
    bool public armed;

    constructor(Warden warden_) {
        warden = warden_;
    }

    function arm(address account_, address token_, uint256 amount_) external {
        account = account_;
        token = token_;
        amount = amount_;
        armed = true;
    }

    function attack() external {
        warden.requestSpend(account, token, address(this), amount);
    }

    receive() external payable {
        if (armed) {
            armed = false;
            warden.requestSpend(account, token, address(this), amount); // should revert: ReentrancyGuardReentrantCall
        }
    }
}
