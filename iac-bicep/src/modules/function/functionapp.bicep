// =============================================================================
// MODULE: Azure Function App (Linux)
// =============================================================================
// Azure Functions is Azure's serverless service for running code
// in response to events, without managing servers.
//
// IN THIS RAG ARCHITECTURE:
//   The Function App typically handles the data ingestion pipeline:
//     1. It is triggered when a new file arrives in Storage (BlobCreated event)
//     2. Reads the file and splits it into chunks (fragments)
//     3. Generates embeddings for each chunk by calling OpenAI
//     4. Stores the embeddings in AI Search so they are searchable
//
// RESOURCES CREATED BY THIS MODULE:
//   1. Function App — the app itself (the plan is received as a parameter)
//
// WHY IT DOES NOT CREATE ITS OWN PLAN (Y1 Consumption):
//   Azure has a limitation: a Linux Consumption Plan (Y1) CANNOT coexist
//   in the same Resource Group with other App Service Plans (such as the Web App's B1).
//   Error: "LinuxDynamicWorkersNotAllowedInResourceGroup".
//   Solution: the Function App shares the existing B1 App Service Plan (planId).
//   For production with variable load, consider a dedicated Premium plan (EP1).
//
// DEPENDENCIES:
//   - Storage Account (already created by modules/storage/account.bicep)
//     → Azure Functions REQUIRES a Storage Account for its internal operation
//       (message queue, execution state, internal runtime logs).
//   - Application Insights (already created by modules/monitor/appinsights.bicep)
//     → to send execution telemetry.
//
// REFERENCES TO EXISTING RESOURCES ('existing'):
//   The 'existing' keyword in Bicep lets you reference a resource that already exists
//   in Azure without trying to create it again. It is used to read properties or IDs
//   of resources created by other modules. It is equivalent to an "import" or "lookup".
//
// SCOPE: 'resourceGroup'
// =============================================================================

targetScope = 'resourceGroup'


// =============================================================================
// PARAMETERS
// =============================================================================

param functionAppName string              // name, e.g.: func-sbs-agnrm-poc-dev-001
param location string
param tags object
param planId string                       // ID of the shared App Service Plan (output of modules/appservice/plan.bicep)
param storageAccountName string           // name of the storage account created in modules/storage/account.bicep
param appInsightsConnectionString string  // App Insights connection string (output of the appi module)
param acrName string                      // ACR name, used to assign the AcrPull role to the app identity
param keyVaultName string                 // Key Vault name, used to assign Key Vault Secrets User to the app identity
param appSettings object = {}


// =============================================================================
// RESOURCES
// =============================================================================

// --- Reference to the existing ACR (for role assignment scoping) -------------
resource acr 'Microsoft.ContainerRegistry/registries@2023-07-01' existing = {
  name: acrName
}

// --- Reference to the existing Key Vault (for role assignment scoping) -------
resource kv 'Microsoft.KeyVault/vaults@2023-07-01' existing = {
  name: keyVaultName
}


// --- Reference to the existing Storage Account -------------------------------
// 'existing' does NOT create the resource: it only "imports" its reference so we can
// call listKeys() and obtain the connection string dynamically.
// This avoids hardcoding credentials in the template.
resource sa 'Microsoft.Storage/storageAccounts@2023-05-01' existing = {
  name: storageAccountName
}

// listKeys(): ARM function that retrieves the storage access keys at deployment time.
//   sa.listKeys() → resource reference syntax (recommended by the Bicep linter).
//   It is equivalent to listKeys(sa.id, sa.apiVersion) but more readable, and
//   lets Bicep resolve the dependency graph better.
//   .keys[0].value → first access key (there are 2 by default for rotation)
//
// SECURITY NOTE: in production consider using Managed Identity to authenticate
//   the Function App against Storage, removing the need for key-based connection strings.
var saKey = sa.listKeys().keys[0].value

// Storage connection string in the format expected by the Azure Functions SDK.
// ${environment().suffixes.storage} resolves the correct suffix for the cloud
// (Azure Commercial: core.windows.net, Azure Gov: core.usgovcloudapi.net, etc.)
var storageConn = 'DefaultEndpointsProtocol=https;AccountName=${sa.name};AccountKey=${saKey};EndpointSuffix=${environment().suffixes.storage}'
var additionalAppSettings = [for item in items(appSettings): {
  name: item.key
  value: item.value
}]


// --- Function App (Linux) ----------------------------------------------------
// kind: 'functionapp,linux' — indicates a Function App running on Linux.
//
// Required APP SETTINGS for the Functions runtime to work:
//
//   AzureWebJobsStorage:
//     Storage Account connection string. The Functions runtime uses it to:
//     - Store execution state (durable functions)
//     - Internal trigger queue
//     - Host configuration blobs
//     WITHOUT this setting the Function App does not start.
//
//   FUNCTIONS_WORKER_RUNTIME:
//     Indicates the code language. Values: 'python', 'node', 'dotnet', 'java', 'powershell'
//     Must match the code you deploy.
//
//   APPLICATIONINSIGHTS_CONNECTION_STRING:
//     Sends telemetry (logs, exceptions, execution duration) to App Insights.
//     Without it, executions do not appear in the monitoring portal.
resource func 'Microsoft.Web/sites@2023-12-01' = {
  name: functionAppName
  location: location
  tags: tags
  kind: 'functionapp,linux,container'
  identity: {
    type: 'SystemAssigned'    // enables Managed Identity: Azure generates a service principal automatically
  }
  properties: {
    serverFarmId: planId  // plan shared with the Web App (see comment in the module header)
    httpsOnly: true
    siteConfig: {
      acrUseManagedIdentityCreds: true  // pull images from ACR with managed identity (no ACR admin user required)
      healthCheckPath: '/api/health'    // endpoint exposed in function_app.py; Azure pings it every minute to detect unhealthy instances
      appSettings: concat([
        {
          name: 'AzureWebJobsStorage'
          value: storageConn               // storage for the internal Functions runtime
        }
        {
          name: 'FUNCTIONS_WORKER_RUNTIME'
          value: 'python'                  // code runtime (change it if you use another language)
        }
        {
          name: 'APPLICATIONINSIGHTS_CONNECTION_STRING'
          value: appInsightsConnectionString  // telemetry to App Insights
        }
      ], additionalAppSettings)
    }
  }
}


// =============================================================================
// OUTPUTS
// =============================================================================

// --- AcrPull role on the ACR -------------------------------------------------
// Allows the Function App to docker pull from the ACR using its Managed Identity.
var acrPullRoleId = '7f951dda-4ed3-4680-a7ca-43fe172d538d'  // AcrPull (built-in)

resource acrPullAssignment 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(acr.id, func.id, acrPullRoleId)
  scope: acr
  properties: {
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', acrPullRoleId)
    principalId: func.identity.principalId
    principalType: 'ServicePrincipal'
  }
}

// --- Key Vault Secrets User role on the Key Vault ----------------------------
// Allows the Function App to read Key Vault secrets using its Managed Identity.
var kvSecretsUserRoleId = '4633458b-17de-408a-b874-0445c86b69e6'  // Key Vault Secrets User (built-in)

resource kvSecretsUserAssignment 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(kv.id, func.id, kvSecretsUserRoleId)
  scope: kv
  properties: {
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', kvSecretsUserRoleId)
    principalId: func.identity.principalId
    principalType: 'ServicePrincipal'
  }
}


// =============================================================================
// OUTPUTS
// =============================================================================

output functionHostName string = func.properties.defaultHostName  // function host URL
output functionAppId string = func.id
output functionAppName string = func.name
output principalId string = func.identity.principalId  // Managed Identity of the function (useful for assigning other roles)
