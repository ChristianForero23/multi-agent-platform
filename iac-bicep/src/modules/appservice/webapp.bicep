// =============================================================================
// MODULE: Web App (Linux)
// =============================================================================
// Azure App Service Web App is the PaaS (Platform as a Service) offering for
// hosting web applications, REST APIs and backends.
//
// "PaaS" means Azure manages the operating system, the runtime, security
// patches and the infrastructure. You only deploy the code.
//
// IN THIS RAG ARCHITECTURE:
//   The Web App typically hosts the frontend or the orchestration API that:
//     1. Receives the user's question
//     2. Calls AI Search to retrieve relevant documents (retrieval)
//     3. Calls OpenAI with the retrieved context (generation)
//     4. Returns the answer to the user
//
// DEPENDENCY: requires an existing App Service Plan (planId).
//   In main.bicep, the 'web' module receives the 'planId' output of the 'asp' module.
//
// APP SETTINGS:
//   The app's environment variables are configured as 'appSettings'.
//   They are equivalent to a process's environment variables, but managed
//   by Azure (not hardcoded in the code). They can be changed without redeploying the app.
//
// SCOPE: 'resourceGroup'
// =============================================================================

targetScope = 'resourceGroup'


// =============================================================================
// PARAMETERS
// =============================================================================

param webAppName string       // app name, e.g.: app-sbs-agnrm-poc-dev-001
param location string
param tags object
param planId string           // ID of the App Service Plan (output of the plan.bicep module)
param acrName string          // ACR name, used to assign the AcrPull role to the app identity
param keyVaultName string     // Key Vault name, used to assign Key Vault Secrets User to the app identity
param foundryAccountName string  // name of the Foundry resource (AIServices) that contains the project
param foundryProjectName string  // name of the Foundry project used by the Web App

@description('Application runtime. Format: RUNTIME|VERSION. E.g.: PYTHON|3.11, NODE|20, DOTNETCORE|8.0')
param linuxFxVersion string = 'PYTHON|3.11'

@description('Additional App Settings as a key-value object. They become environment variables.')
param appSettings object = {}  // empty object by default: no extra settings are added


// =============================================================================
// RESOURCES
// =============================================================================

// --- Web App (Linux) ---------------------------------------------------------
// serverFarmId: the ID of the App Service Plan where the app runs.
//   All apps sharing the same plan share the same compute.
//
// httpsOnly: true — automatically redirects all HTTP traffic to HTTPS.
//   Security best practice; always enable it.
//
// linuxFxVersion: defines the runtime and its version.
//   Examples: 'PYTHON|3.11', 'NODE|20-lts', 'DOTNETCORE|8.0', 'JAVA|17-java17'
//   Check with: az webapp list-runtimes --os linux
//
// appSettings (items()): converts the key-value object into the array Azure expects.
//   Bicep cannot iterate directly over an object's keys with a for loop,
//   but the items() function converts the object into an array of {key, value}
//   that can be iterated. This is the correct pattern in Bicep.
// --- Reference to the existing ACR (for role assignment scoping) -------------
resource acr 'Microsoft.ContainerRegistry/registries@2023-07-01' existing = {
  name: acrName
}

// --- Reference to the existing Key Vault (for role assignment scoping) -------
resource kv 'Microsoft.KeyVault/vaults@2023-07-01' existing = {
  name: keyVaultName
}

// --- Reference to the Foundry resource and its Project ----------------------
// Used to assign data-plane RBAC on the project where the Web App invokes
// agents via AIProjectClient + DefaultAzureCredential.
resource foundry 'Microsoft.CognitiveServices/accounts@2025-04-01-preview' existing = {
  name: foundryAccountName
}

resource foundryProject 'Microsoft.CognitiveServices/accounts/projects@2025-04-01-preview' existing = {
  parent: foundry
  name: foundryProjectName
}

// --- Web App (Linux) ---------------------------------------------------------
resource app 'Microsoft.Web/sites@2023-12-01' = {
  name: webAppName
  location: location
  tags: tags
  identity: {
    type: 'SystemAssigned'    // enables Managed Identity: Azure generates a service principal automatically
  }
  properties: {
    serverFarmId: planId
    httpsOnly: true           // enforces HTTPS on all requests
    siteConfig: {
      linuxFxVersion: linuxFxVersion
      appSettings: [for item in items(appSettings): {
        name: item.key
        value: item.value
      }]
    }
  }
}

// --- AcrPull role on the ACR -------------------------------------------------
// Allows the Web App to docker pull from the ACR using its Managed Identity.
var acrPullRoleId = '7f951dda-4ed3-4680-a7ca-43fe172d538d'  // AcrPull (built-in)

resource acrPullAssignment 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(acr.id, app.id, acrPullRoleId)
  scope: acr
  properties: {
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', acrPullRoleId)
    principalId: app.identity.principalId
    principalType: 'ServicePrincipal'
  }
}

// --- Key Vault Secrets User role on the Key Vault ----------------------------
// Allows the Web App to read Key Vault secrets using its Managed Identity.
var kvSecretsUserRoleId = '4633458b-17de-408a-b874-0445c86b69e6'  // Key Vault Secrets User (built-in)

resource kvSecretsUserAssignment 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(kv.id, app.id, kvSecretsUserRoleId)
  scope: kv
  properties: {
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', kvSecretsUserRoleId)
    principalId: app.identity.principalId
    principalType: 'ServicePrincipal'
  }
}

// --- Azure AI User role on the Foundry Project ------------------------------
// Allows the Web App's Managed Identity to use the Foundry project,
// including the data actions to invoke and operate agents.
var azureAiUserRoleId = '53ca6127-db72-4b80-b1b0-d745d6d5456d'  // Azure AI User (built-in)

// Assigned at both scopes (Account and Project) to cover data operations
// and account-level reads, in addition to the specific project.
resource foundryAccountUserAssignment 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(foundry.id, app.id, azureAiUserRoleId)
  scope: foundry
  properties: {
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', azureAiUserRoleId)
    principalId: app.identity.principalId
    principalType: 'ServicePrincipal'
  }
}

resource foundryProjectUserAssignment 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(foundryProject.id, app.id, azureAiUserRoleId)
  scope: foundryProject
  properties: {
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', azureAiUserRoleId)
    principalId: app.identity.principalId
    principalType: 'ServicePrincipal'
  }
}


// =============================================================================
// OUTPUTS
// =============================================================================

output defaultHostName string = app.properties.defaultHostName  // public URL of the app
output webAppId string = app.id
output webAppName string = app.name
output principalId string = app.identity.principalId  // Managed Identity of the app (useful for assigning other roles)
