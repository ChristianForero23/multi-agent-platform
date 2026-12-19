// =============================================================================
// MODULE: Azure Communication Services (ACS) secrets in Key Vault
// =============================================================================
// Creates only the azure-communication-services-connection-string secret
// with the real ACS value (listKeys().primaryConnectionString).
// This module receives the ACS resource name as a required parameter, so
// the 'existing' reference is not conditional and the BCP422 warning is not raised.
//
// SCOPE: 'resourceGroup'
// =============================================================================

targetScope = 'resourceGroup'

param keyVaultName string
param communicationServiceName string  // required: avoids a conditional resource and BCP422

resource kv 'Microsoft.KeyVault/vaults@2023-07-01' existing = {
  name: keyVaultName
}

resource acs 'Microsoft.Communication/communicationServices@2023-04-01' existing = {
  name: communicationServiceName
}

resource secretAcsConnectionString 'Microsoft.KeyVault/vaults/secrets@2023-07-01' = {
  parent: kv
  name: 'azure-communication-services-connection-string'
  properties: {
    value: acs.listKeys().primaryConnectionString
  }
}
