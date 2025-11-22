// SPDX-License-Identifier: BUSL-1.1
pragma solidity 0.8.26;

import {MEarnerManager} from "lib/evm-m-extensions/src/projects/earnerManager/MEarnerManager.sol";

/**
 * @title USDCorp
 * @dev M Extension for corporate treasury - adds tiered fees to MEarnerManager
 */
contract USDCorp is MEarnerManager {

    // ERC-7201 namespaced storage
    struct FeeTierStorage {
        uint16 premium;         // Premium tier - 2.5% fee (250 basis points)
        uint16 standard;        // Standard tier - 5% fee (500 basis points)
        uint16 professional;    // Professional tier - 7.5% fee (750 basis points)
        uint16 enterprise;      // Enterprise tier - 10% fee (1000 basis points)
        uint16 institutional;   // Institutional tier - 15% fee (1500 basis points)
        uint16 zero;            // Zero fee tier - 0% fee (0 basis points)
    }

    // keccak256(abi.encode(uint256(keccak256("USDCorp.storage.FeeTiers")) - 1)) & ~bytes32(uint256(0xff))
    bytes32 private constant FEE_TIER_STORAGE_LOCATION =
        0x8f4a5c9d2e7b6f1a3c8d5e9f2b4a7c1d6e8f3a5b9c2d7e4f1a6b8c3d9e5f2a00;

    error USDCorp__ArrayLengthMismatch();
    event BatchWhitelistWithTiers(uint256 accountsLength, uint256 feeRatesLength);

    /// @custom:oz-upgrades-unsafe-allow constructor
    constructor(address mToken, address swapFacility) MEarnerManager(mToken, swapFacility) {
        _disableInitializers();
    }

    function _getFeeTierStorage() private pure returns (FeeTierStorage storage $) {
        assembly {
            $.slot := FEE_TIER_STORAGE_LOCATION
        }
    }
    function initialize(
        string memory name,
        string memory symbol,
        address admin,
        address earnerManager,
        address feeRecipient_
    ) public override initializer {
        MEarnerManager.initialize(name, symbol, admin, earnerManager, feeRecipient_);

        FeeTierStorage storage $ = _getFeeTierStorage();
        $.premium = 250;        
        $.standard = 500;       
        $.professional = 750;   
        $.enterprise = 1000;    
        $.institutional = 1500;
        $.zero = 0;
    }

    function FEE_TIER_PREMIUM() external view returns (uint16) {
        return _getFeeTierStorage().premium;
    }

    function FEE_TIER_STANDARD() external view returns (uint16) {
        return _getFeeTierStorage().standard;
    }

    function FEE_TIER_PROFESSIONAL() external view returns (uint16) {
        return _getFeeTierStorage().professional;
    }

    function FEE_TIER_ENTERPRISE() external view returns (uint16) {
        return _getFeeTierStorage().enterprise;
    }

    function FEE_TIER_INSTITUTIONAL() external view returns (uint16) {
        return _getFeeTierStorage().institutional;
    }

    function FEE_TIER_ZERO() external view returns (uint16) {
        return _getFeeTierStorage().zero;
    }

    // Batch whitelist - all accounts set to whitelisted with their fee tier
    function batchWhitelistWithTiers(
        address[] calldata accounts,
        uint16[] calldata feeRates
    ) external onlyRole(EARNER_MANAGER_ROLE) {
        if(accounts.length != feeRates.length) revert USDCorp__ArrayLengthMismatch();

        for (uint256 index_ = 0; index_ < accounts.length; ) {
            setAccountInfo(accounts[index_], true, feeRates[index_]);
            
            unchecked {
                ++index_;
            }
        }
        emit BatchWhitelistWithTiers(accounts.length, feeRates.length);
    }

    // Combined query for whitelist status + fee tier
    function getAccountStatus(address account)
        external
        view
        returns (bool isWhitelisted_, uint16 feeRate)
    {
        isWhitelisted_ = isWhitelisted(account);
        feeRate = feeRateOf(account);
    }

}
