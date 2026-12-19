// =============================================================================
// MODULE: Azure Key Vault
// =============================================================================
// Key Vault is Azure's service for managing secrets, keys and certificates.
// In this architecture it serves two roles:
//
//   1. AI FOUNDRY HUB DEPENDENCY:
//      The AI Foundry Hub REQUIRES a Key Vault to store the connection keys
//      for the linked services (OpenAI, Storage, Search, etc.).
//      Without Key Vault, the Hub cannot be created.
//
//   2. SECRET STORE FOR THE APPS:
//      Applications (Web App, Function App) can store their secrets here
//      (API keys, connection strings, passwords) instead of keeping them in App Settings
//      as plain text. Reference: '@Microsoft.KeyVault(secretUri=...)'.
//
// RBAC vs ACCESS POLICIES:
//   Key Vault has two authorization models:
//   - Access Policies (legacy): you assign permissions directly on the vault per AAD object.
//   - RBAC (modern, recommended): you use Azure roles (Key Vault Secrets Officer, Reader, etc.)
//     just like with any other Azure resource. It is more consistent and auditable.
//   This module uses RBAC (enableRbacAuthorization: true).
//
// SOFT DELETE:
//   With soft delete enabled, deleted secrets/keys/certificates are NOT removed
//   immediately: they go to a "deleted" state and can be recovered during the
//   retention period. This protects against accidental deletions.
//   IMPORTANT: soft delete is irreversible once enabled on the vault.
//   For the PoC, the minimum of 7 days is used to make cleanup easier.
//
// GLOBALLY UNIQUE NAME:
//   The Key Vault name is part of its URI:
//   https://<name>.vault.azure.net
//   It must be globally unique. Max 24 characters.
//
// SCOPE: 'resourceGroup'
// =============================================================================

targetScope = 'resourceGroup'


// =============================================================================
// PARAMETERS
// =============================================================================

param keyVaultName string  // max 24 chars, globally unique. E.g.: kv-acme-aciac-poc-dev-001
param location string
param tags object

@description('Retention days for deleted secrets before they are permanently purged. Min: 7, Max: 90.')
@minValue(7)
@maxValue(90)
param softDeleteRetentionInDays int = 7  // minimum for dev/poc (makes cleanup easier). Prod: 30-90.


// =============================================================================
// RESOURCES
// =============================================================================

// --- Key Vault ----------------------------------------------------------------
// tenantId: subscription().tenantId → the Azure AD tenant of the current subscription.
//   The vault needs to know which tenant to authenticate users and services against.
//   subscription() is a Bicep function that returns info about the active subscription.
//
// enableRbacAuthorization: true → modern model. Permissions are assigned with Azure
//   roles (Key Vault Secrets User, Key Vault Secrets Officer, etc.) instead
//   of vault-specific "Access Policies".
//
// enableSoftDelete: true → protection against accidental deletion. Required by
//   AI Foundry Hub and recommended in all environments.
//
// sku.family: 'A' and sku.name: 'standard' → the only family available.
//   'standard': software-protected secrets and keys.
//   'premium' : adds support for HSM-protected (hardware) keys.
//   For PoC/dev, 'standard' is enough.
resource kv 'Microsoft.KeyVault/vaults@2023-07-01' = {
  name: keyVaultName
  location: location
  tags: tags
  properties: {
    tenantId: subscription().tenantId  // tenant of the active subscription
    sku: {
      family: 'A'
      name: 'standard'  // software-protected keys. 'premium' for HSM.
    }
    enableRbacAuthorization: true     // modern permission model (recommended)
    enableSoftDelete: true            // required by AI Foundry; protects against accidental deletion
    softDeleteRetentionInDays: softDeleteRetentionInDays
  }
}


// =============================================================================
// OUTPUTS
// =============================================================================
// The ID is passed to the AI Foundry Hub module as a required dependency.
// The URI can be used to reference secrets from the apps.
// =============================================================================

output keyVaultId string = kv.id
output keyVaultUri string = kv.properties.vaultUri  // https://<name>.vault.azure.net/
output keyVaultName string = kv.name
