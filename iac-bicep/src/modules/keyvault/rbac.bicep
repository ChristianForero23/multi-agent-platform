// =============================================================================
// MODULE: Key Vault — Role Assignment for the developer
// =============================================================================
// Assigns the "Key Vault Secrets Officer" role to a user (or service principal)
// on the stack's Key Vault.
//
// ROLE: Key Vault Secrets Officer (b86a8fe4-44ce-4948-aee5-eccb2c155cd7)
//   Permissions: read, write, delete and list secrets in the vault.
//   Required so the developer can view and edit the secrets
//   created by the deployment (API keys, connection strings, etc.).
//
// WHY FROM IAC AND NOT FROM THE PORTAL:
//   If the deploying user does not have the "Owner" or
//   "User Access Administrator" role on the RG, the portal blocks the assignment.
//   By deploying from the same template, the assignment is made with the identity
//   of the deployment (pipeline service principal or az cli), which does have
//   write permissions on the vault scope.
//
// IDEMPOTENCY:
//   The role assignment name is generated with guid() from the vault id
//   and the principalId. This guarantees re-deployments do not create duplicates.
//
// SCOPE: 'resourceGroup'
// =============================================================================

targetScope = 'resourceGroup'


// =============================================================================
// PARAMETERS
// =============================================================================

param keyVaultName string    // name of the existing Key Vault in the same RG
param developerObjectId string  // Object ID of the user in Azure AD (az ad signed-in-user show --query id -o tsv)


// =============================================================================
// VARIABLES
// =============================================================================

// Key Vault Secrets Officer: full permissions on secrets (read, write, delete, list)
var keyVaultSecretsOfficerRoleId = 'b86a8fe4-44ce-4948-aee5-eccb2c155cd7'


// =============================================================================
// RESOURCES
// =============================================================================

// --- Reference to the existing Key Vault -------------------------------------
resource kv 'Microsoft.KeyVault/vaults@2023-07-01' existing = {
  name: keyVaultName
}

// --- Role Assignment: Key Vault Secrets Officer → developer -------------------
// guid() with three inputs guarantees a deterministic, unique name per (vault, user).
// If redeployed, Azure detects that it already exists and does not create a duplicate.
resource roleAssignment 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(kv.id, developerObjectId, keyVaultSecretsOfficerRoleId)
  scope: kv
  properties: {
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', keyVaultSecretsOfficerRoleId)
    principalId: developerObjectId
    principalType: 'User'  // 'User' for personal accounts; 'ServicePrincipal' for apps/pipelines
  }
}


// =============================================================================
// OUTPUTS
// =============================================================================

output roleAssignmentId string = roleAssignment.id
