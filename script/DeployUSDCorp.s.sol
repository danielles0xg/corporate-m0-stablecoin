// SPDX-License-Identifier: BUSL-1.1
pragma solidity 0.8.26;

import {Script} from "forge-std/Script.sol";
import {console2} from "forge-std/console2.sol";
import {Upgrades} from "openzeppelin-foundry-upgrades/Upgrades.sol";
import {USDCorp} from "../src/USDCorp.sol";

/**
 * @title Deploy USDCorp to Ethereum Mainnet
 * @notice Deployment script for USDCorp token with transparent proxy
 * @dev Run with: forge script script/Deploy.sol --rpc-url mainnet --broadcast --verify
 *      (export PRIVATE_KEY=<your-private-key>)
 */
contract Deploy is Script {
    // Ethereum Mainnet addresses
    address constant M_TOKEN = 0x866A2BF4E572CbcF37D5071A7a58503Bfb36be1b;
    address constant SWAP_FACILITY = 0xB6807116b3B1B321a390594e31ECD6e0076f6278;
    address constant REGISTRAR = 0x119FbeeDD4F4f4298Fb59B720d5654442b81ae2c;

    function run() external {
        // Get deployer from private key in environment
        uint256 deployerPrivateKey = vm.envUint("PRIVATE_KEY");
        address deployer = vm.addr(deployerPrivateKey);

        console2.log("Deploying USDCorp with deployer:", deployer);
        console2.log("M Token:", M_TOKEN);
        console2.log("Swap Facility:", SWAP_FACILITY);
        console2.log("Registrar:", REGISTRAR);

        vm.startBroadcast(deployerPrivateKey);

        // Deploy USDCorp with transparent proxy
        address proxy = Upgrades.deployTransparentProxy(
            "USDCorp.sol",
            deployer, // Initial owner of ProxyAdmin
            abi.encodeCall(
                USDCorp.initialize,
                (
                    "Corporation USD", // name
                    "USDCorp", // symbol
                    deployer, // admin (can grant/revoke roles)
                    deployer, // earnerManager admin grant roles after deployment
                    deployer  // feeRecipient admin grant roles after deployment
                )
            )
        );

        vm.stopBroadcast();

        console2.log("USDCorp deployed at proxy:", proxy);
        console2.log("ProxyAdmin owner:", deployer);

        // Get and log implementation address
        address implementation = Upgrades.getImplementationAddress(proxy);
        console2.log("Implementation address:", implementation);
    }
}
