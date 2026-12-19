// =============================================================================
// MODULE: Foundry Project Connection → Azure AI Search
// =============================================================================
// Creates a project connection between an AI Foundry Project and an
// Azure AI Search service. This connection lets the project's agents
// use the Azure AI Search tool to query indexes and ground
// their answers with indexed documents.
//
// RESOURCE TYPE:
//   Microsoft.CognitiveServices/accounts/projects/connections
//   Documentation:
//   https://learn.microsoft.com/en-us/azure/templates/microsoft.cognitiveservices/accounts/projects/connections
//
// AZURE AI SEARCH TOOL FOR FOUNDRY AGENTS:
//   https://learn.microsoft.com/en-us/azure/foundry/agents/how-to/tools/ai-search
//
// AUTHENTICATION:
//   This implementation uses ApiKey (the Search service admin key).
//   The key is obtained internally with listAdminKeys() — same pattern as
//   modules/keyvault/secrets.bicep.
//
// DOCUMENTED CONSTRAINTS:
//   - Azure AI Search and the Foundry Project must be in the same tenant.
//   - If Azure AI Search uses private networking (publicNetworkAccess: Disabled),
//     the connection MUST use managed identity (authType: AAD), NOT ApiKey.
//     This implementation assumes publicNetworkAccess: Enabled.
//   - Each Azure AI Search tool points to a single index per configuration.
//   Doc:
//   https://learn.microsoft.com/en-us/azure/foundry/agents/how-to/tools/ai-search
//
// CONNECTION NAME PATTERN:
//   The name must match: ^[a-zA-Z0-9][a-zA-Z0-9_-]{2,32}$
//
// SCOPE: 'resourceGroup'
// =============================================================================

targetScope = 'resourceGroup'


// =============================================================================
// PARAMETERS
// =============================================================================

@description('Name of the Foundry Account (Microsoft.CognitiveServices/accounts) that is the parent of the project.')
param foundryAccountName string

@description('Name of the Foundry Project (Microsoft.CognitiveServices/accounts/projects) where the connection is created.')
param projectName string

@description('Connection name. Must match: ^[a-zA-Z0-9][a-zA-Z0-9_-]{2,32}$')
@minLength(3)
@maxLength(33)
param connectionName string

@description('Name of the existing Azure AI Search service in the same resource group.')
param searchServiceName string


// =============================================================================
// REFERENCES TO EXISTING RESOURCES
// =============================================================================
// 'existing' references are used to:
//   - Get the parent (project) where the connection is created.
//   - Get the Search endpoint and admin key without recreating resources.
//
// Foundry Account resource documentation:
//   https://learn.microsoft.com/en-us/azure/templates/microsoft.cognitiveservices/accounts
//
// Foundry Project resource documentation:
//   https://learn.microsoft.com/en-us/azure/templates/microsoft.cognitiveservices/accounts/projects
//
// Azure AI Search resource documentation:
//   https://learn.microsoft.com/en-us/azure/templates/microsoft.search/searchservices
// =============================================================================

resource foundryAccount 'Microsoft.CognitiveServices/accounts@2025-04-01-preview' existing = {
  name: foundryAccountName
}

resource project 'Microsoft.CognitiveServices/accounts/projects@2025-04-01-preview' existing = {
  parent: foundryAccount
  name: projectName
}

resource srch 'Microsoft.Search/searchServices@2023-11-01' existing = {
  name: searchServiceName
}


// =============================================================================
// RESOURCE: Project Connection → Azure AI Search
// =============================================================================
// Creates the connection from the Foundry project to the Azure AI Search service.
//
// Key properties:
//   category: 'CognitiveSearch'    → type of connected service
//   target: Search endpoint        → URL of the search service
//   authType: 'ApiKey'             → admin key authentication
//   credentials.key                → admin key obtained with listAdminKeys()
//   isSharedToAll: true            → connection available to all project users
//   metadata.ApiType: 'Azure'      → classifies the service as a native Azure resource
//   metadata.ResourceId            → ARM resource ID of the Search service (traceability)
//
// Resource documentation:
//   https://learn.microsoft.com/en-us/azure/templates/microsoft.cognitiveservices/accounts/projects/connections
//
// Azure AI Search tool guide for Foundry agents:
//   https://learn.microsoft.com/en-us/azure/foundry/agents/how-to/tools/ai-search
//
// IMPORTANT — Network constraint:
//   This connection uses authType: 'ApiKey' and therefore requires Azure AI Search
//   to have publicNetworkAccess enabled. If Search moves to a private network
//   (publicNetworkAccess: 'Disabled'), it must be changed to:
//     authType: 'AAD' (managed identity / keyless)
//   and the corresponding RBAC permissions configured on the Search service.
//   Doc:
//   https://learn.microsoft.com/en-us/azure/foundry/agents/how-to/tools/ai-search
// =============================================================================

resource searchConnection 'Microsoft.CognitiveServices/accounts/projects/connections@2025-04-01-preview' = {
  parent: project
  name: connectionName
  properties: {
    category: 'CognitiveSearch'
    target: 'https://${srch.name}.search.windows.net'
    authType: 'ApiKey'
    isSharedToAll: true
    credentials: {
      key: srch.listAdminKeys().primaryKey
    }
    metadata: {
      ApiType: 'Azure'
      ResourceId: srch.id
    }
  }
}


// =============================================================================
// OUTPUTS
// =============================================================================
// The connectionId is required for the later step that creates/updates
// the agent. The Foundry agent uses project_connection_id + index_name
// to link the Azure AI Search tool.
//
// Tool documentation:
//   https://learn.microsoft.com/en-us/azure/foundry/agents/how-to/tools/ai-search
// =============================================================================

output connectionId string = searchConnection.id
output connectionName string = searchConnection.name
