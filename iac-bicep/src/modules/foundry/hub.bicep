// =============================================================================
// MODULE: Azure AI Foundry — Foundry Account (AIServices) + Project + OpenAI Connection
// =============================================================================
// Azure AI Foundry (new GA model) uses an architecture based on
// Microsoft.CognitiveServices instead of Microsoft.MachineLearningServices.
//
// NEW ARCHITECTURE (GA since late 2025):
//
//   Foundry Account (CognitiveServices/AIServices)
//   ├── Connections to AI services (OpenAI, Search, etc.)
//   └── Projects (CognitiveServices/accounts/projects)
//       ├── Playground (chat with the models)
//       ├── Agents (Agent Service GA)
//       ├── Prompt Flow
//       └── Evaluations
//
// DIFFERENCE FROM THE CLASSIC (hub-based) MODEL:
//   Classic model (legacy):
//     - Hub:     Microsoft.MachineLearningServices/workspaces kind:'Hub'
//     - Project: Microsoft.MachineLearningServices/workspaces kind:'Project'
//     - Required Storage, Key Vault and App Insights as Hub dependencies
//
//   New model (this module):
//     - Foundry: Microsoft.CognitiveServices/accounts kind:'AIServices'
//     - Project: Microsoft.CognitiveServices/accounts/projects
//     - Does not require dedicated Storage, Key Vault or App Insights
//     - Allows creating Agents from the new portal (foundry.azure.com)
//
// RESOURCES CREATED BY THIS MODULE:
//   1. Foundry Account (Microsoft.CognitiveServices/accounts, kind: AIServices)
//   2. Foundry → Azure OpenAI connection (to use the models from the portal)
//   3. Foundry Project  (Microsoft.CognitiveServices/accounts/projects)
//
// DEPENDENCIES (received as parameters from main.bicep):
//   - OpenAI Account → to create the connection and use the models from Foundry
//
// SCOPE: 'resourceGroup'
// =============================================================================

targetScope = 'resourceGroup'


// =============================================================================
// PARAMETERS
// =============================================================================

param hubName string        // foundry account name, e.g.: hub-acme-aciac-poc-dev-001
param projectName string    // project name, e.g.: proj-acme-aciac-poc-dev-001
param location string
param tags object


// =============================================================================
// RESOURCES
// =============================================================================

// --- AI Foundry Account (new GA model) ---------------------------------------
// kind: 'AIServices' → new account kind that replaces the AML-based Hub.
//   Grants access to the new Azure AI Foundry portal (foundry.azure.com) and
//   enables the GA Agent Service to create agents directly from the portal.
//
// allowProjectManagement: true → enables Foundry project management within
//   this account. Without this flag the portal does not show the account as a target
//   when creating agents or projects.
//
// customSubDomainName → subdomain name for the account endpoint.
//   Generates the endpoint: https://<customSubDomainName>.cognitiveservices.azure.com/
//   Must be globally unique within Azure.
//
// identity: SystemAssigned → the account's Managed Identity, used to authenticate
//   against other Azure services without hardcoded credentials.
resource foundry 'Microsoft.CognitiveServices/accounts@2025-04-01-preview' = {
  name: hubName
  location: location
  tags: tags
  kind: 'AIServices'
  sku: {
    name: 'S0'  // only SKU available for AIServices
  }
  identity: {
    type: 'SystemAssigned'  // Managed Identity: the account authenticates without hardcoded credentials
  }
  properties: {
    allowProjectManagement: true       // enables Foundry project management (required for Agents)
    customSubDomainName: hubName       // globally unique subdomain for the endpoint
    publicNetworkAccess: 'Enabled'     // public access (acceptable for dev/poc)
    disableLocalAuth: false            // allows API keys (simpler for dev/poc)
  }
}


// --- AI Foundry Project -------------------------------------------------------
// The Project is the workspace where teams create agents and run
// experiments. It is a child of the Foundry Account (CognitiveServices).
//
// Unlike the classic model (AML workspace kind:'Project'), this Project
// appears in the new Azure AI Foundry portal and allows you to:
//   - Create and manage Agents (Agent Service GA)
//   - Use the Playground with the Foundry Account's models
//   - Run evaluations and fine-tuning
//
// It automatically inherits the connections of the parent Foundry Account.
resource project 'Microsoft.CognitiveServices/accounts/projects@2025-04-01-preview' = {
  parent: foundry
  name: projectName
  location: location
  tags: tags
  identity: {
    type: 'SystemAssigned'  // the Project's own Managed Identity
  }
  properties: {
    displayName: projectName  // display name in the AI Foundry portal
  }
}


// =============================================================================
// OUTPUTS
// =============================================================================

output hubId string       = foundry.id
output hubName string     = foundry.name
output projectId string   = project.id
output projectName string = project.name
output foundryEndpoint string = foundry.properties.endpoint  // https://<hubName>.cognitiveservices.azure.com/
output projectEndpoint string = '${foundry.properties.endpoint}api/projects/${project.name}'  // AI Projects Client endpoint
