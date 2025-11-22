// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.26;

import {Test} from "forge-std/Test.sol";
import {console2} from "forge-std/console2.sol";
import {SwapFacility} from "lib/evm-m-extensions/src/swap/SwapFacility.sol";
import {MockM, MockRegistrar} from "lib/evm-m-extensions/test/utils/Mocks.sol";
import {UnsafeUpgrades} from "openzeppelin-foundry-upgrades/Upgrades.sol";

import {USDCorp} from "../src/USDCorp.sol";

/*
    - The yield mechanism works
    - Whitelisting functions
    - Users can actually use (wrap/unwrap) the token
    - The claimFor mechanism operates correctly
    - Corporation admin can upgrade the token
    - Fuzz only external function
*/

contract USDCorpTest is Test {
    address public admin = makeAddr("admin");
    address public earnerManager = makeAddr("earnerManager");
    address public feeRecipient = makeAddr("feeRecipient");

    address public client1 = makeAddr("client1");
    address public client2 = makeAddr("client2");

    USDCorp public usdcorp;
    MockM public mToken;
    MockRegistrar public registrar;
    SwapFacility public swapFacility;
    
    uint128 public startIndex = 11e11;

    
    function setUp() public {

        // Initialize M token indices at 1.1e12 (1,100,000,000,000)
        mToken = new MockM();
        mToken.setCurrentIndex(startIndex);           // Starting index: 1.1e11
        mToken.setLatestIndex(startIndex);            // Latest recorded index
        mToken.setEarnerRate(1_000);             // 1000 basis points = 10% earner rate
        mToken.setLatestUpdateTimestamp(block.timestamp);

        registrar = new MockRegistrar();
        swapFacility = SwapFacility(
            UnsafeUpgrades.deployTransparentProxy(
                address(new SwapFacility(address(mToken), address(registrar))),
                admin,
                abi.encodeWithSelector(SwapFacility.initialize.selector, admin)
            )
        );

        usdcorp = USDCorp(
            UnsafeUpgrades.deployTransparentProxy(
                address(new USDCorp(address(mToken), address(swapFacility))),
                admin,
                abi.encodeCall(USDCorp.initialize, ("USDCorp", "$USDC", admin, earnerManager, feeRecipient))
            )
        );
    }

    function test_initialize() public view {
        assertEq(usdcorp.name(), "USDCorp");
        assertEq(usdcorp.symbol(), "$USDC");
        assertEq(usdcorp.decimals(), 6);
        assertEq(usdcorp.totalSupply(), 0);
        assertEq(usdcorp.balanceOf(admin), 0);
    }

    function test_feeTierGetters() public view {
        assertEq(usdcorp.FEE_TIER_ZERO(), 0);
        assertEq(usdcorp.FEE_TIER_PREMIUM(), 250);
        assertEq(usdcorp.FEE_TIER_STANDARD(), 500);
        assertEq(usdcorp.FEE_TIER_PROFESSIONAL(), 750);
        assertEq(usdcorp.FEE_TIER_ENTERPRISE(), 1000);
        assertEq(usdcorp.FEE_TIER_INSTITUTIONAL(), 1500);
    }

    function test_getAccountStatus() public {
        // Initially not whitelisted
        (bool isWhitelisted_, uint16 feeRate) = usdcorp.getAccountStatus(client1);
        assertFalse(isWhitelisted_);
        assertEq(feeRate, 0);

        // Whitelist with standard tier
        vm.prank(earnerManager);
        usdcorp.setAccountInfo(client1, true, 500);

        (isWhitelisted_, feeRate) = usdcorp.getAccountStatus(client1);
        assertTrue(isWhitelisted_);
        assertEq(feeRate, 500);
    }

    function test_OneYearYield() public {
        uint256 client1Amount = 100 * 1e6;
        uint256 client2Amount = 50 * 1e6;

        // Give both clients M tokens to swap into USDCorp
        mToken.setBalanceOf(client1, client1Amount);
        mToken.setBalanceOf(client2, client2Amount);

        // simulates M0 protocol approval
        registrar.setEarner(address(usdcorp), true);

        // USDCorp calls startEarning() on M token to begin accruing yield
        vm.prank(earnerManager);
        usdcorp.enableEarning();

        vm.startPrank(earnerManager);
        usdcorp.setAccountInfo(client1, true, 1000); // client1: whitelisted, 10% fee on yield
        usdcorp.setAccountInfo(client2, true, 500);  // client2: whitelisted, 5% fee on yield
        vm.stopPrank();

        // Grant clients permission to swap M tokens via SwapFacility
        vm.startPrank(admin);
        swapFacility.grantRole(swapFacility.M_SWAPPER_ROLE(), client1);
        swapFacility.grantRole(swapFacility.M_SWAPPER_ROLE(), client2);
        vm.stopPrank();

        // Client1 swaps 100 M tokens for 100 USDCorp tokens
        // mints USDCorp tokens and records principal at current index
        vm.startPrank(client1);
        mToken.approve(address(swapFacility), client1Amount);
        swapFacility.swapInM(address(usdcorp), client1Amount, client1);
        vm.stopPrank();

        // Client2 swaps 50 M tokens for 50 USDCorp tokens
        vm.startPrank(client2);
        mToken.approve(address(swapFacility), client2Amount);
        swapFacility.swapInM(address(usdcorp), client2Amount, client2);
        vm.stopPrank();

        // Fast forward time by 365 days
        vm.warp(vm.getBlockTimestamp() + 365 days);
        mToken.setCurrentIndex(startIndex + 1e11); // update one index to simulate yield accrual

        (uint256 client1YieldWithFee, uint256 client1Fee, uint256 client1Yield) = usdcorp.accruedYieldAndFeeOf(client1);
        (uint256 client2YieldWithFee, uint256 client2Fee, uint256 client2Yield) = usdcorp.accruedYieldAndFeeOf(client2);

        assertEq(client1YieldWithFee, client2YieldWithFee*2);
        assertEq(client1YieldWithFee, client1Yield + client1Fee);
        assertEq(client2YieldWithFee, client2Yield + client2Fee);

        // test claiming
        vm.prank(client1);
        usdcorp.claimFor(client1);
        vm.prank(client2);
        usdcorp.claimFor(client2);

        // Verify correct fee split between client and feeRecipient
        assertEq(usdcorp.balanceOf(feeRecipient), client1Fee + client2Fee);
    }

    function test_SixMonthYield() public {
        uint256 client1Amount = 200 * 1e6;
        uint256 client2Amount = 100 * 1e6;

        // Give both clients M tokens to swap into USDCorp
        mToken.setBalanceOf(client1, client1Amount);
        mToken.setBalanceOf(client2, client2Amount);

        // simulates M0 protocol approval
        registrar.setEarner(address(usdcorp), true);

        // USDCorp calls startEarning() on M token to begin accruing yield
        vm.prank(earnerManager);
        usdcorp.enableEarning();

        vm.startPrank(earnerManager);
        usdcorp.setAccountInfo(client1, true, 750);  // client1: whitelisted, 7.5% fee on yield
        usdcorp.setAccountInfo(client2, true, 250);  // client2: whitelisted, 2.5% fee on yield
        vm.stopPrank();

        // Grant clients permission to swap M tokens via SwapFacility
        vm.startPrank(admin);
        swapFacility.grantRole(swapFacility.M_SWAPPER_ROLE(), client1);
        swapFacility.grantRole(swapFacility.M_SWAPPER_ROLE(), client2);
        vm.stopPrank();

        // Client1 swaps 200 M tokens for 200 USDCorp tokens
        vm.startPrank(client1);
        mToken.approve(address(swapFacility), client1Amount);
        swapFacility.swapInM(address(usdcorp), client1Amount, client1);
        vm.stopPrank();

        // Client2 swaps 100 M tokens for 100 USDCorp tokens
        vm.startPrank(client2);
        mToken.approve(address(swapFacility), client2Amount);
        swapFacility.swapInM(address(usdcorp), client2Amount, client2);
        vm.stopPrank();

        // Fast forward time by 182.5 days (approximately 6 months)
        vm.warp(vm.getBlockTimestamp() + 182.5 days);
        // Update index for 6 months of yield (half of yearly increase)
        mToken.setCurrentIndex(startIndex + 5e10); // Half of 1e11 yearly increase

        (uint256 client1YieldWithFee, uint256 client1Fee, uint256 client1Yield) = usdcorp.accruedYieldAndFeeOf(client1);
        (uint256 client2YieldWithFee, uint256 client2Fee, uint256 client2Yield) = usdcorp.accruedYieldAndFeeOf(client2);

        // Verify client1 has 2x the yield of client2 (proportional to principal)
        // Using approxEqAbs to account for rounding differences
        assertApproxEqAbs(client1YieldWithFee, client2YieldWithFee * 2, 10);
        assertEq(client1YieldWithFee, client1Yield + client1Fee);
        assertEq(client2YieldWithFee, client2Yield + client2Fee);

        // Test claiming
        vm.prank(client1);
        usdcorp.claimFor(client1);
        vm.prank(client2);
        usdcorp.claimFor(client2);

        // Verify correct fee split between clients and feeRecipient
        assertEq(usdcorp.balanceOf(feeRecipient), client1Fee + client2Fee);

        // Verify clients received their net yield
        assertEq(usdcorp.balanceOf(client1), client1Amount + client1Yield);
        assertEq(usdcorp.balanceOf(client2), client2Amount + client2Yield);
    }

    // Whitelisting Functions Tests

    function test_setAccountInfo_whitelistSingleAccount() public {
        assertFalse(usdcorp.isWhitelisted(client1));

        vm.prank(earnerManager);
        usdcorp.setAccountInfo(client1, true, 500);

        assertTrue(usdcorp.isWhitelisted(client1));
    }

    function test_setAccountInfo_unwhitelistAccount() public {
        vm.prank(earnerManager);
        usdcorp.setAccountInfo(client1, true, 500);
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
        feeRates[0] = 500;
        feeRates[1] = 1000;

        vm.prank(earnerManager);
        usdcorp.setAccountInfo(accounts, statuses, feeRates);

        assertTrue(usdcorp.isWhitelisted(client1));
        assertTrue(usdcorp.isWhitelisted(client2));
    }

    function test_isWhitelisted_returnsFalseForNonWhitelistedAccount() public view {
        assertFalse(usdcorp.isWhitelisted(client1));
    }

    function test_setAccountInfo_onlyEarnerManagerCanWhitelist() public {
        vm.prank(client1);
        vm.expectRevert();
        usdcorp.setAccountInfo(client2, true, 500);
    }

    // BatchWhitelistWithTiers Tests

    function test_batchWhitelistWithTiers_emitsEventWithCorrectParameters() public {
        address[] memory accounts = new address[](3);
        accounts[0] = client1;
        accounts[1] = client2;
        accounts[2] = makeAddr("client3");

        uint16[] memory feeRates = new uint16[](3);
        feeRates[0] = 250;  // Premium tier
        feeRates[1] = 500;  // Standard tier
        feeRates[2] = 1000; // Enterprise tier

        vm.prank(earnerManager);
        vm.expectEmit(true, true, true, true);
        emit USDCorp.BatchWhitelistWithTiers(3, 3);
        usdcorp.batchWhitelistWithTiers(accounts, feeRates);

        // Verify all accounts are whitelisted with correct fee rates
        assertTrue(usdcorp.isWhitelisted(client1));
        assertTrue(usdcorp.isWhitelisted(client2));
        assertTrue(usdcorp.isWhitelisted(accounts[2]));
        assertEq(usdcorp.feeRateOf(client1), 250);
        assertEq(usdcorp.feeRateOf(client2), 500);
        assertEq(usdcorp.feeRateOf(accounts[2]), 1000);
    }

    function test_batchWhitelistWithTiers_revertsOnArrayLengthMismatch() public {
        address[] memory accounts = new address[](2);
        accounts[0] = client1;
        accounts[1] = client2;

        uint16[] memory feeRates = new uint16[](3);
        feeRates[0] = 250;
        feeRates[1] = 500;
        feeRates[2] = 1000;

        vm.prank(earnerManager);
        vm.expectRevert(USDCorp.USDCorp__ArrayLengthMismatch.selector);
        usdcorp.batchWhitelistWithTiers(accounts, feeRates);
    }

    function test_batchWhitelistWithTiers_revertsForUnauthorizedCaller() public {
        address[] memory accounts = new address[](2);
        accounts[0] = client1;
        accounts[1] = client2;

        uint16[] memory feeRates = new uint16[](2);
        feeRates[0] = 250;
        feeRates[1] = 500;

        bytes32 role = usdcorp.EARNER_MANAGER_ROLE();

        vm.prank(client1);
        vm.expectRevert(
            abi.encodeWithSelector(
                bytes4(keccak256("AccessControlUnauthorizedAccount(address,bytes32)")),
                client1,
                role
            )
        );
        usdcorp.batchWhitelistWithTiers(accounts, feeRates);
    }

    // Unwrapping Test

    function test_unwrap_clientCanUnwrapUSDCorpToM() public {
        uint256 client1Amount = 100 * 1e6;

        // Give client1 M tokens
        mToken.setBalanceOf(client1, client1Amount);

        // Enable earning and whitelist client1 and swapFacility
        registrar.setEarner(address(usdcorp), true);
        vm.prank(earnerManager);
        usdcorp.enableEarning();

        vm.startPrank(earnerManager);
        usdcorp.setAccountInfo(client1, true, 500); // 5% fee
        usdcorp.setAccountInfo(address(swapFacility), true, 0); // SwapFacility needs to be whitelisted with 0% fee
        vm.stopPrank();

        // Configure SwapFacility and grant client1 permission to swap
        vm.startPrank(admin);
        swapFacility.setPermissionedExtension(address(usdcorp), false);
        swapFacility.grantRole(swapFacility.M_SWAPPER_ROLE(), client1);
        vm.stopPrank();

        // Client1 swaps M tokens for USDCorp tokens (wrapping)
        vm.startPrank(client1);
        mToken.approve(address(swapFacility), client1Amount);
        swapFacility.swapInM(address(usdcorp), client1Amount, client1);

        // Verify client1 has USDCorp tokens and no M tokens
        assertEq(usdcorp.balanceOf(client1), client1Amount);
        assertEq(mToken.balanceOf(client1), 0);

        // Client1 unwraps USDCorp tokens back to M tokens
        uint256 unwrapAmount = 50 * 1e6;
        usdcorp.approve(address(swapFacility), unwrapAmount);
        swapFacility.swapOutM(address(usdcorp), unwrapAmount, client1);
        vm.stopPrank();

        // Verify balances after unwrapping
        assertEq(usdcorp.balanceOf(client1), client1Amount - unwrapAmount);
        assertEq(mToken.balanceOf(client1), unwrapAmount);
    }

    function testFuzz_batchWhitelistWithTiers(uint256 accountsLength, uint256 feeRatesLength) public {

        //on 2025  arbitrum: 32M gas limit, Ethereum: 30M-45M gas limit
        // ~25k-30k gas per account = max ~1000 accounts theoretically
        // using 500 as safe upper bound for both chains (even though admin could possibly do 1k addresses)
        accountsLength = bound(accountsLength, 1, 500);
        feeRatesLength = bound(feeRatesLength, 1, 500);

        // Create arrays
        address[] memory accounts = new address[](accountsLength);
        uint16[] memory feeRates = new uint16[](feeRatesLength);

        // Populate accounts
        for (uint256 i = 0; i < accountsLength; i++) {
            accounts[i] = makeAddr(string(abi.encodePacked("fuzz_client_", i)));
        }

        // Populate fee rates 
        for (uint256 i = 0; i < feeRatesLength; i++) {
            feeRates[i] = uint16(bound(i * 100, 0, 10000)); // Distribute across valid range
        }

        // Should revert on length mismatch 
        if (accountsLength != feeRatesLength) {
            vm.prank(earnerManager);
            vm.expectRevert(USDCorp.USDCorp__ArrayLengthMismatch.selector);
            usdcorp.batchWhitelistWithTiers(accounts, feeRates);
        }else{
            // Should emit event and whitelist all accounts
            vm.prank(earnerManager);
            vm.expectEmit(true, true, true, true);
            emit USDCorp.BatchWhitelistWithTiers(accountsLength, feeRatesLength);
            usdcorp.batchWhitelistWithTiers(accounts, feeRates);

            // Verify all accounts were whitelisted with correct fee rates
            for (uint256 i = 0; i < accountsLength; i++) {
                assertTrue(usdcorp.isWhitelisted(accounts[i]), "Account should be whitelisted");
                assertEq(usdcorp.feeRateOf(accounts[i]), feeRates[i], "Fee rate should match");
            }
        }
    }
}
