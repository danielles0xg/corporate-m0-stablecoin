// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.26;

import {Test} from "forge-std/Test.sol";
import {console2} from "forge-std/console2.sol";
import {UnsafeUpgrades} from "openzeppelin-foundry-upgrades/Upgrades.sol";

import {USDCorp} from "../src/USDCorp.sol";
import {SwapFacility} from "evm-m-extensions/src/swap/SwapFacility.sol";

// Interfaces for Arbitrum mainnet contracts
interface IMTokenLike {
    function currentIndex() external view returns (uint128);
    function balanceOf(address account) external view returns (uint256);
    function transfer(address to, uint256 amount) external returns (bool);
    function approve(address spender, uint256 amount) external returns (bool);
    function isEarning(address account) external view returns (bool);
}

interface IRegistrarLike {
    function addToList(bytes32 list, address account) external;
}

contract USDCorpIntTest is Test {
    // Arbitrum Mainnet Addresses
    address public constant M_TOKEN = 0x866A2BF4E572CbcF37D5071A7a58503Bfb36be1b;
    address public constant REGISTRAR = 0x119FbeeDD4F4f4298Fb59B720d5654442b81ae2c;
    address public constant STANDARD_GOVERNOR = 0xB024aC5a7c6bC92fbACc8C3387E628a07e1Da016;

    // Large M holder on Arbitrum for funding tests
    address public constant M_TOKEN_WHALE = 0x437cc33344a0B27A429f795ff6B469C72698B291;

    bytes32 internal constant EARNERS_LIST = "earners";
    bytes32 public constant M_SWAPPER_ROLE = keccak256("M_SWAPPER_ROLE");

    // Real contracts
    IMTokenLike public mToken;
    IRegistrarLike public registrar;
    SwapFacility public swapFacility;

    // Test accounts
    address public admin = makeAddr("admin");
    address public earnerManager = makeAddr("earnerManager");
    address public feeRecipient = makeAddr("feeRecipient");

    address public client1 = makeAddr("client1");
    address public client2 = makeAddr("client2");

    USDCorp public usdcorp;

    uint256 public arbitrumFork;
    string public constant ARBITRUM_MAINNET = "https://arbitrum-mainnet.infura.io/v3/2a1f8b5a87034b7c91bd411a959f205b"; // api key here is only for this test
    uint256 public constant ARBITRUM_MAINNET_BLOCK_NUMBER = 392577530;


    function setUp() public {
        // Create Arbitrum fork
        arbitrumFork = vm.createSelectFork(ARBITRUM_MAINNET, ARBITRUM_MAINNET_BLOCK_NUMBER);

        // Use real Arbitrum contracts
        mToken = IMTokenLike(M_TOKEN);
        registrar = IRegistrarLike(REGISTRAR);

        // Deploy SwapFacility
        swapFacility = SwapFacility(
            UnsafeUpgrades.deployTransparentProxy(
                address(new SwapFacility(M_TOKEN, REGISTRAR)),
                admin,
                abi.encodeCall(SwapFacility.initialize, (admin))
            )
        );

        // Deploy USDCorp
        usdcorp = USDCorp(
            UnsafeUpgrades.deployTransparentProxy(
                address(new USDCorp(M_TOKEN, address(swapFacility))),
                admin,
                abi.encodeCall(USDCorp.initialize, ("Corporation USD", "USDCorp", admin, earnerManager, feeRecipient))
            )
        );

        // Fund test accounts
        _fundAccounts();

        console2.log("=== Arbitrum Fork Integration Test ===");
        console2.log("USDCorp deployed at:", address(usdcorp));
        console2.log("M Token:", M_TOKEN);
        console2.log("Swap Facility:", address(swapFacility));
        console2.log("Registrar:", REGISTRAR);
        console2.log("Current M Index:", mToken.currentIndex());
    }

    function _fundAccounts() internal {
        // Impersonate M whale and fund test accounts
        vm.startPrank(M_TOKEN_WHALE);
        mToken.transfer(client1, 1000e6);
        mToken.transfer(client2, 1000e6);
        vm.stopPrank();
    }

    function _addToList(bytes32 list, address account) internal {
        vm.prank(STANDARD_GOVERNOR);
        registrar.addToList(list, account);
    }

    function test_initialize() public view {
        assertEq(usdcorp.name(), "Corporation USD");
        assertEq(usdcorp.symbol(), "USDCorp");
        assertEq(usdcorp.decimals(), 6);
        assertEq(usdcorp.totalSupply(), 0);
    }

    function test_feeTierConstants() public view {
        assertEq(usdcorp.FEE_TIER_ZERO(), 0);
        assertEq(usdcorp.FEE_TIER_PREMIUM(), 250);
        assertEq(usdcorp.FEE_TIER_STANDARD(), 500);
        assertEq(usdcorp.FEE_TIER_PROFESSIONAL(), 750);
        assertEq(usdcorp.FEE_TIER_ENTERPRISE(), 1000);
        assertEq(usdcorp.FEE_TIER_INSTITUTIONAL(), 1500);
    }

    function test_setAccountInfo_whitelistSingleAccount() public {
        assertFalse(usdcorp.isWhitelisted(client1));

        uint16 feeRate = usdcorp.FEE_TIER_STANDARD();
        vm.prank(earnerManager);
        usdcorp.setAccountInfo(client1, true, feeRate);

        assertTrue(usdcorp.isWhitelisted(client1));
        assertEq(usdcorp.feeRateOf(client1), usdcorp.FEE_TIER_STANDARD());
    }

    function test_setAccountInfo_unwhitelistAccount() public {
        uint16 feeRate = usdcorp.FEE_TIER_STANDARD();
        vm.prank(earnerManager);
        usdcorp.setAccountInfo(client1, true, feeRate);
        assertTrue(usdcorp.isWhitelisted(client1));

        vm.prank(earnerManager);
        usdcorp.setAccountInfo(client1, false, 0);

        assertFalse(usdcorp.isWhitelisted(client1));
    }

    function test_setAccountInfo_batchWhitelist() public {
        address[] memory accounts = new address[](2);
        accounts[0] = client1;
        accounts[1] = client2;

        bool[] memory statuses = new bool[](2);
        statuses[0] = true;
        statuses[1] = true;

        uint16[] memory feeRates = new uint16[](2);
        feeRates[0] = usdcorp.FEE_TIER_STANDARD();
        feeRates[1] = usdcorp.FEE_TIER_ENTERPRISE();

        vm.prank(earnerManager);
        usdcorp.setAccountInfo(accounts, statuses, feeRates);

        assertTrue(usdcorp.isWhitelisted(client1));
        assertTrue(usdcorp.isWhitelisted(client2));
        assertEq(usdcorp.feeRateOf(client1), usdcorp.FEE_TIER_STANDARD());
        assertEq(usdcorp.feeRateOf(client2), usdcorp.FEE_TIER_ENTERPRISE());
    }

    function test_setAccountInfo_differentFeeTiers() public {
        vm.startPrank(earnerManager);

        usdcorp.setAccountInfo(client1, true, usdcorp.FEE_TIER_PREMIUM());
        assertEq(usdcorp.feeRateOf(client1), 250);

        usdcorp.setAccountInfo(client2, true, usdcorp.FEE_TIER_PROFESSIONAL());
        assertEq(usdcorp.feeRateOf(client2), 750);

        vm.stopPrank();
    }

    function test_isWhitelisted_returnsFalseForNonWhitelistedAccount() public view {
        assertFalse(usdcorp.isWhitelisted(client1));
    }

    function test_setAccountInfo_onlyEarnerManagerCanWhitelist() public {
        bytes32 role = usdcorp.EARNER_MANAGER_ROLE();
        uint16 feeRate = usdcorp.FEE_TIER_STANDARD();

        vm.prank(client1);
        vm.expectRevert(
            abi.encodeWithSelector(
                bytes4(keccak256("AccessControlUnauthorizedAccount(address,bytes32)")),
                client1,
                role
            )
        );
        usdcorp.setAccountInfo(client2, true, feeRate);
    }

    function test_setAccountInfo_revertIfInvalidFeeRate() public {
        vm.prank(earnerManager);
        vm.expectRevert();
        usdcorp.setAccountInfo(client1, true, 10001); // Over 100%
    }


}
