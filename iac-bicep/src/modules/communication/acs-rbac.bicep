// =============================================================================
// MODULE: ACS — Role Assignment for the Logic App Managed Identity
// =============================================================================
// Assigns the "Contributor" role to the Logic App MSI on the ACS resource.
// Required so the Logic App can send emails via the ACS REST API
// using Managed Identity (audience: https://communication.azure.com).
//
// ROL: Contributor (b24988ac-6180-42a0-ab88-20f7382dd24c)
// SCOPE: resourceGroup
// =============================================================================

targetScope = 'resourceGroup'

param acsName string
@description('Principal ID of the Logic App system-assigned managed identity.')
param principalId string

var contributorRoleId = 'b24988ac-6180-42a0-ab88-20f7382dd24c'

resource acs 'Microsoft.Communication/communicationServices@2023-04-01' existing = {
  name: acsName
}

resource roleAssignment 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(acs.id, principalId, contributorRoleId)
  scope: acs
  properties: {
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', contributorRoleId)
    principalId: principalId
    principalType: 'ServicePrincipal'
  }
}

output roleAssignmentId string = roleAssignment.id
