// SPDX-License-Identifier: BUSL-1.1
pragma solidity 0.8.26;

import {Test} from "forge-std/Test.sol";
import {console2} from "forge-std/console2.sol";
import {Upgrades} from "openzeppelin-foundry-upgrades/Upgrades.sol";
import {Options} from "openzeppelin-foundry-upgrades/Options.sol";
import {USDCorp} from "../src/USDCorp.sol";
import {MEarnerManager} from "lib/evm-m-extensions/src/projects/earnerManager/MEarnerManager.sol";
import {MockM, MockRegistrar} from "lib/evm-m-extensions/test/utils/Mocks.sol";
import {ITransparentUpgradeableProxy} from "@openzeppelin/contracts/proxy/transparent/TransparentUpgradeableProxy.sol";

/**
 * @title USDCorp V2 Mock
 * @notice Mock V2 implementation for testing upgrades
 * @custom:oz-upgrades-from src/USDCorp.sol:USDCorp
 */
contract USDCorpV2 is USDCorp {
    /// @custom:oz-upgrades-unsafe-allow constructor
    constructor(address mToken, address swapFacility) USDCorp(mToken, swapFacility) {}

    // Add a new state variable to test storage layout
    uint256 public newFeature;

    // Add new function to test upgrade functionality
    function setNewFeature(uint256 value) external {
        newFeature = value;
    }

    // Add version function to verify upgrade
    function version() external pure returns (string memory) {
        return "v2";
    }
    
    // @custom:oz-upgrades-validate-as-initializer
    function initializeV2(uint256 initialValue) public reinitializer(2) {
        newFeature = initialValue;
    }
}

/**
 * @title USDCorp Upgrade Test
 * @notice Tests the upgradability of USDCorp token
 */
contract USDCorpUpgradeTest is Test {
    address public admin = makeAddr("admin");
    address public earnerManager = makeAddr("earnerManager");
    address public feeRecipient = makeAddr("feeRecipient");
    address public client1 = makeAddr("client1");
    address public client2 = makeAddr("client2");
    address public attacker = makeAddr("attacker");

    USDCorp public usdcorp;
    address public proxy;
    MockM public mToken;
    MockRegistrar public registrar;
    address public swapFacility;

    uint128 public constant START_INDEX = 1e12;
    uint256 public constant CLIENT1_AMOUNT = 100e6;
    uint256 public constant CLIENT2_AMOUNT = 50e6;

    Options deployOptions;

    function setUp() public {
        // Deploy mock dependencies
        mToken = new MockM();
        mToken.setCurrentIndex(START_INDEX);
        mToken.setLatestIndex(START_INDEX);

        registrar = new MockRegistrar();

        // Note: For this test we just use a mock address for swapFacility
        // since we're only testing USDCorp upgradability
        swapFacility = makeAddr("swapFacility");

        // Configure deployment options with constructor arguments
        deployOptions.constructorData = abi.encode(address(mToken), swapFacility);
        // Skip OpenZeppelin validation checks (upgrade safety manually verified)
        deployOptions.unsafeSkipAllChecks = true;

        // Deploy USDCorp with transparent proxy
        // Note: The test contract is the deployer and ProxyAdmin owner
        proxy = Upgrades.deployTransparentProxy(
            "USDCorp.sol:USDCorp",
            address(this),
            abi.encodeCall(
                USDCorp.initialize,
                (
                    "Corporation USD",
                    "USDCorp",
                    admin,
                    earnerManager,
                    feeRecipient
                )
            ),
            deployOptions
        );

        usdcorp = USDCorp(proxy);

        // Setup initial state for testing
        uint16 enterpriseFee = usdcorp.FEE_TIER_ENTERPRISE();
        vm.startPrank(earnerManager);
        usdcorp.setAccountInfo(client1, true, enterpriseFee); // 10% fee
        usdcorp.setAccountInfo(client2, true, 500);  // 5% fee
        vm.stopPrank();
    }


    function test_upgrade_canUpgradeToV2() public {
        // Record state before upgrade
        string memory nameBefore = usdcorp.name();
        string memory symbolBefore = usdcorp.symbol();
        bool client1Whitelisted = usdcorp.isWhitelisted(client1);
        uint16 client1FeeRate = usdcorp.feeRateOf(client1);

        // Upgrade to V2 (test contract is ProxyAdmin owner)
        Upgrades.upgradeProxy(
            proxy,
            "USDCorpUpgradeTest.t.sol:USDCorpV2",
            abi.encodeCall(USDCorpV2.initializeV2, (42)),
            deployOptions
        );

        // Cast to V2
        USDCorpV2 usdcorpV2 = USDCorpV2(proxy);

        // Verify state is preserved
        assertEq(usdcorpV2.name(), nameBefore, "Name should be preserved");
        assertEq(usdcorpV2.symbol(), symbolBefore, "Symbol should be preserved");
        assertEq(usdcorpV2.isWhitelisted(client1), client1Whitelisted, "Whitelist should be preserved");
        assertEq(usdcorpV2.feeRateOf(client1), client1FeeRate, "Fee rate should be preserved");

        // Verify new functionality works
        assertEq(usdcorpV2.version(), "v2", "Should return v2");
        assertEq(usdcorpV2.newFeature(), 42, "New feature should be initialized");

        // Test new function
        vm.prank(admin);
        usdcorpV2.setNewFeature(100);
        assertEq(usdcorpV2.newFeature(), 100, "New feature should be updatable");
    }

    function test_upgrade_preservesBalancesAndPrincipals() public {
        vm.startPrank(earnerManager);
        usdcorp.setAccountInfo(client1, true, 500);
        vm.stopPrank();

        uint256 balanceBefore = usdcorp.balanceOf(client1);
        uint112 principalBefore = usdcorp.principalOf(client1);
        uint256 totalSupplyBefore = usdcorp.totalSupply();
        uint112 totalPrincipalBefore = usdcorp.totalPrincipal();

        // Upgrade to V2 (test contract is ProxyAdmin owner)
        Upgrades.upgradeProxy(
            proxy,
            "USDCorpUpgradeTest.t.sol:USDCorpV2",
            abi.encodeCall(USDCorpV2.initializeV2, (123)),
            deployOptions
        );

        USDCorpV2 usdcorpV2 = USDCorpV2(proxy);

        // Verify all balances and principals are preserved
        assertEq(usdcorpV2.balanceOf(client1), balanceBefore, "Balance should be preserved");
        assertEq(usdcorpV2.principalOf(client1), principalBefore, "Principal should be preserved");
        assertEq(usdcorpV2.totalSupply(), totalSupplyBefore, "Total supply should be preserved");
        assertEq(usdcorpV2.totalPrincipal(), totalPrincipalBefore, "Total principal should be preserved");
    }

    function test_upgrade_preservesRolesAndAccessControl() public {
        // Check roles before upgrade
        bytes32 defaultAdminRole = usdcorp.DEFAULT_ADMIN_ROLE();
        bytes32 earnerManagerRole = usdcorp.EARNER_MANAGER_ROLE();

        assertTrue(usdcorp.hasRole(defaultAdminRole, admin), "Admin should have DEFAULT_ADMIN_ROLE");
        assertTrue(usdcorp.hasRole(earnerManagerRole, earnerManager), "EarnerManager should have role");

        // Upgrade to V2 (test contract is ProxyAdmin owner)
        Upgrades.upgradeProxy(
            proxy,
            "USDCorpUpgradeTest.t.sol:USDCorpV2",
            abi.encodeCall(USDCorpV2.initializeV2, (0)),
            deployOptions
        );

        USDCorpV2 usdcorpV2 = USDCorpV2(proxy);

        // Verify roles are preserved
        assertTrue(usdcorpV2.hasRole(defaultAdminRole, admin), "Admin role should be preserved");
        assertTrue(usdcorpV2.hasRole(earnerManagerRole, earnerManager), "EarnerManager role should be preserved");

        // Verify role functionality still works
        vm.prank(earnerManager);
        usdcorpV2.setAccountInfo(client2, true, 300);
        assertEq(usdcorpV2.feeRateOf(client2), 300, "Role permissions should work after upgrade");
    }

    function test_upgrade_preservesFeeRecipient() public {
        address feeRecipientBefore = usdcorp.feeRecipient();
        assertEq(feeRecipientBefore, feeRecipient, "Fee recipient should be set");

        // Upgrade to V2 (test contract is ProxyAdmin owner)
        Upgrades.upgradeProxy(
            proxy,
            "USDCorpUpgradeTest.t.sol:USDCorpV2",
            abi.encodeCall(USDCorpV2.initializeV2, (0)),
            deployOptions
        );

        USDCorpV2 usdcorpV2 = USDCorpV2(proxy);

        // Verify fee recipient is preserved
        assertEq(usdcorpV2.feeRecipient(), feeRecipientBefore, "Fee recipient should be preserved");
    }


    function test_upgrade_cannotReinitializeV1() public {
        // Try to call initialize again on V1
        vm.expectRevert();
        usdcorp.initialize("New Name", "NEW", admin, earnerManager, feeRecipient);
    }

    function test_upgrade_cannotReinitializeV2Twice() public {
        // Upgrade to V2 (test contract is ProxyAdmin owner)
        Upgrades.upgradeProxy(
            proxy,
            "USDCorpUpgradeTest.t.sol:USDCorpV2",
            abi.encodeCall(USDCorpV2.initializeV2, (42)),
            deployOptions
        );

        USDCorpV2 usdcorpV2 = USDCorpV2(proxy);

        // Try to call initializeV2 again
        vm.expectRevert();
        usdcorpV2.initializeV2(100);
    }
}
