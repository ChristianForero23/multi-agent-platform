// =============================================================================
// MODULE: Azure AI Foundry — Role Assignments for the developer
// =============================================================================
// Assigns the Azure AI Foundry roles the developer needs to
// create and manage agents from the portal and from Python scripts.
//
// ASSIGNED ROLES:
//
//   Azure AI Developer (64702f94-c441-49e6-a78b-ef80e0188fee)
//     Permissions: management plane — create connections, deployments and projects.
//     Doc: https://learn.microsoft.com/en-us/azure/ai-studio/concepts/rbac-ai-studio
//
//   Azure AI User (53ca6127-db72-4b80-b1b0-d745d6d5456d)
//     Official description: "Grants reader access to AI projects, reader access to
//     AI accounts, and data actions for an AI project."
//     Key permissions:
//       dataActions: ["Microsoft.CognitiveServices/*"]  ← covers ALL data actions
//       includes: agents/read, agents/write, agents/action
//     Required for:
//       - Foundry portal: view and create agents (without this role it shows
//         "You don't have permission: assign the Azure AI User role")
//       - Python SDK: check whether an agent exists (GET /api/projects/.../agents/*)
//     GUID confirmed via: az role definition list --query "[?roleName=='Azure AI User']"
//     Created: 2025-05-01 | Updated: 2025-12-08
//     Doc: https://learn.microsoft.com/en-us/azure/ai-studio/concepts/rbac-ai-studio
//
// WHY FROM IAC AND NOT FROM THE PORTAL:
//   If the user does not have Owner/User Access Administrator on the RG,
//   the portal blocks the assignment. By deploying from the template, the
//   assignment is made with the deployment identity, which does have permissions.
//
// IDEMPOTENCY:
//   Role assignment names are generated with guid() from the
//   hub scope, the principalId and the roleDefinitionId. Re-deployments do not
//   create duplicates.
//
// SCOPE: 'resourceGroup'
// =============================================================================

targetScope = 'resourceGroup'


// =============================================================================
// PARAMETERS
// =============================================================================

param hubName string            // name of the Foundry Account (CognitiveServices)
param developerObjectId string  // Object ID of the user in Azure AD
                                // Get it with: az ad signed-in-user show --query id -o tsv


// =============================================================================
// VARIABLES
// =============================================================================

// Azure AI Developer: Foundry management plane (connections, deployments, projects).
// Doc: https://learn.microsoft.com/en-us/azure/ai-studio/concepts/rbac-ai-studio
var azureAiDeveloperRoleId = '64702f94-c441-49e6-a78b-ef80e0188fee'

// Azure AI User: Foundry data plane — data actions Microsoft.CognitiveServices/*.
// GUID confirmed with: az role definition list --query "[?roleName=='Azure AI User']"
// (the previous GUID 53ca9b6e-... was incorrect; the correct one is 53ca6127-...)
// Doc: https://learn.microsoft.com/en-us/azure/ai-studio/concepts/rbac-ai-studio
var azureAiUserRoleId = '53ca6127-db72-4b80-b1b0-d745d6d5456d'


// =============================================================================
// RESOURCES
// =============================================================================

// --- Reference to the existing Foundry Account -------------------------------
resource foundry 'Microsoft.CognitiveServices/accounts@2025-04-01-preview' existing = {
  name: hubName
}

// --- Role Assignment: Azure AI Developer → developer ------------------------
// guid() with three inputs guarantees a deterministic, unique name per (hub, user, role).
// The role is assigned at hub level and inherited by all child projects.
resource aiDeveloperRoleAssignment 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(foundry.id, developerObjectId, azureAiDeveloperRoleId)
  scope: foundry
  properties: {
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', azureAiDeveloperRoleId)
    principalId: developerObjectId
    principalType: 'User'  // 'User' for personal accounts; 'ServicePrincipal' for CI/CD pipelines
  }
}

// --- Role Assignment: Azure AI User → developer ------------------------------
// Grants dataActions: ["Microsoft.CognitiveServices/*"] — covers agents/read,
// agents/write and agents/action for the Foundry Agent Service.
// Without this role the portal shows: "You don't have permission: assign the Azure AI User role".
resource azureAiUserRoleAssignment 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(foundry.id, developerObjectId, azureAiUserRoleId)
  scope: foundry
  properties: {
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', azureAiUserRoleId)
    principalId: developerObjectId
    principalType: 'User'  // 'User' for personal accounts; 'ServicePrincipal' for CI/CD pipelines
  }
}


// =============================================================================
// OUTPUTS
// =============================================================================

output aiDeveloperRoleAssignmentId string = aiDeveloperRoleAssignment.id
output azureAiUserRoleAssignmentId  string = azureAiUserRoleAssignment.id
