// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

interface ITreasuryManager {
    function executePayment(address to, uint256 amount, string memory reason) external;
    function getAvailableBalance() external view returns (uint256);
    function requestRewardPayment(address recipient, uint256 amount, string memory reason) external;
    function getAvailableRewardBalance() external view returns (uint256);
}
