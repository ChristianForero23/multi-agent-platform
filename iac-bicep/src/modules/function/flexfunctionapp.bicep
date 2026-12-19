// =============================================================================
// MODULE: Azure Function App (Flex Consumption)
// =============================================================================
// Function App on a Flex Consumption plan (FC1) with blob-based deployment.
// This means the code is packaged into a storage blob and downloaded
// when the function starts, without using container images (unlike the
// ../function/functionapp.bicep module).
//
// IN THIS RAG ARCHITECTURE:
//   These 6 function apps can run different stages of the pipeline:
//     - OCR, classification, splitting, enrichment, indexing, etc.
//   Each function runs in its own context, without sharing compute resources.
//
// DEPENDENCIES:
//   - Storage Account (listKeys to obtain the connection string)
//   - Application Insights (for telemetry)
//   - Key Vault (for secrets)
//   - Flex Consumption Plan (planId)
//
// SCOPE: 'resourceGroup'
// =============================================================================

targetScope = 'resourceGroup'


// =============================================================================
// PARAMETERS
// =============================================================================

param functionAppName string              // name, e.g.: func-sbs-agnrm-poc-dev-01
param location string
param tags object
param planId string                       // ID of the Flex Consumption Plan (output of flexplan.bicep)
param storageAccountName string           // storage name for deployment blobs + runtime storage
param appInsightsConnectionString string  // App Insights connection string
param keyVaultName string                 // Key Vault name, used to grant the function access to secrets
param appSettings object = {}

@description('Number of always-ready HTTP instances (alwaysReady). Use 1 when the Function has a blob trigger with EventGrid: Event Grid needs the app to respond to the webhook validation handshake, which fails if the app is scaled to zero (cold start).')
param alwaysReadyHttpInstances int = 0

@description('Assigns the EventGrid EventSubscription Contributor role to the Managed Identity on the Storage Account. Required for the Functions runtime to create and manage Event Grid subscriptions automatically via SyncTriggers.')
param enableEventGridRole bool = false

@description('Memory per instance in MB. Valid values: 512, 2048, 4096. 512 MB for lightweight functions (retriever); 2048 MB for ETL pipeline workers.')
@allowed([512, 2048, 4096])
param instanceMemoryMB int = 2048


// =============================================================================
// REFERENCES TO EXISTING RESOURCES
// =============================================================================

// --- Reference to the existing Key Vault (for RBAC) ------------------------
resource kv 'Microsoft.KeyVault/vaults@2023-07-01' existing = {
  name: keyVaultName
}

// --- Reference to the existing Storage Account ------------------------------
// 'existing' does NOT create the resource: it only "imports" its reference so we can
// call listKeys() to obtain the connection string, and to assign RBAC.
resource sa 'Microsoft.Storage/storageAccounts@2023-05-01' existing = {
  name: storageAccountName
}

// listKeys(): retrieves the storage access keys at deployment time.
var saKey = sa.listKeys().keys[0].value

// Storage connection string in the format expected by the Azure Functions SDK.
var storageConn = 'DefaultEndpointsProtocol=https;AccountName=${sa.name};AccountKey=${saKey};EndpointSuffix=${environment().suffixes.storage}'

// Flex Consumption requires a DEDICATED blob container per function.
// The name follows the pattern used by the portal: app-package-{functionAppName}.
var deployContainerName = 'app-package-${functionAppName}'
var deploymentStorageUri = '${sa.properties.primaryEndpoints.blob}${deployContainerName}'

// Convert the appSettings object to an array
var additionalAppSettings = [for item in items(appSettings): {
  name: item.key
  value: item.value
}]


// =============================================================================
// RESOURCES
// =============================================================================

// --- Deployment container for Flex Consumption -------------------------------
// Each Function App needs its own container to store the code
// package. It is created here so the first func publish does not fail with
// "The specified container does not exist".
resource deployContainer 'Microsoft.Storage/storageAccounts/blobServices/containers@2023-05-01' = {
  name: '${storageAccountName}/default/${deployContainerName}'
  properties: {
    publicAccess: 'None'
  }
}

// --- Function App (Flex Consumption) -----------------------------------------
// kind: 'functionapp,linux' — Function App running on Linux
//
// functionAppConfig: Flex Consumption-specific configuration
//   - deployment.storage: where the code is stored (blob container)
//   - scaleAndConcurrency: instance and memory limits
//   - runtime: language and version
//
// Required APP SETTINGS:
//   - AzureWebJobsStorage: storage connection string (always required)
//   - APPLICATIONINSIGHTS_CONNECTION_STRING: telemetry
//   - AZURE_KEY_VAULT_URL: Key Vault endpoint used to access secrets
//
resource flexFunc 'Microsoft.Web/sites@2023-12-01' = {
  name: functionAppName
  location: location
  tags: tags
  kind: 'functionapp,linux'
  identity: {
    type: 'SystemAssigned'    // enables Managed Identity
  }
  properties: {
    serverFarmId: planId      // linked to the Flex Consumption plan
    httpsOnly: true
    functionAppConfig: {
      // Configuration of where the code binaries are stored
      deployment: {
        storage: {
          type: 'blobContainer'
          value: deploymentStorageUri
          authentication: {
            type: 'StorageAccountConnectionString'
            storageAccountConnectionStringName: 'DEPLOYMENT_STORAGE_CONNECTION_STRING'
          }
        }
      }
      // Scale limits: maximum 100 instances, 2GB of RAM per instance.
      //
      // alwaysReady: keeps pre-warmed instances to avoid cold starts.
      //   For functions with blob trigger + EventGrid, at least 1 active
      //   HTTP instance is needed so Event Grid can validate the webhook
      //   when creating the subscription. Without it, validation fails with
      //   "Http POST request failed with response code Unknown".
      //   Use alwaysReadyHttpInstances=1 only on the orchst function.
      scaleAndConcurrency: {
        alwaysReady: alwaysReadyHttpInstances > 0 ? [
          { name: 'http', instanceCount: alwaysReadyHttpInstances }
        ] : []
        maximumInstanceCount: 100
        instanceMemoryMB: instanceMemoryMB
      }
      // Runtime: Python 3.12
      runtime: {
        name: 'python'
        version: '3.12'
      }
    }
    siteConfig: {
      appSettings: concat([
        {
          name: 'AzureWebJobsStorage'
          value: storageConn               // required for the Functions runtime
        }
        {
          // Required by Flex Consumption: connection string used to
          // authenticate access to the deployment container (deployContainerName).
          name: 'DEPLOYMENT_STORAGE_CONNECTION_STRING'
          value: storageConn
        }
        {
          name: 'APPLICATIONINSIGHTS_CONNECTION_STRING'
          value: appInsightsConnectionString  // telemetry
        }
        {
          name: 'AZURE_KEY_VAULT_URL'
          value: kv.properties.vaultUri
        }
      ], additionalAppSettings)
    }
  }
}


// =============================================================================
// RBAC ASSIGNMENTS
// =============================================================================

// --- Key Vault Secrets User role on the Key Vault ----------------------------
// Allows the Function App to read Key Vault secrets using its Managed Identity.
var kvSecretsUserRoleId = '4633458b-17de-408a-b874-0445c86b69e6'  // Key Vault Secrets User

resource kvSecretsUserAssignment 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(kv.id, flexFunc.id, kvSecretsUserRoleId)
  scope: kv
  properties: {
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', kvSecretsUserRoleId)
    principalId: flexFunc.identity.principalId
    principalType: 'ServicePrincipal'
  }
}

// --- Storage Blob Data Contributor role on the Storage Account ----------------
// Allows the Function App to read/write blobs in the storage account:
//   - Download the code from the deployment blob
//   - Access data in storage (ADLS Gen2 containers: landing, bronze, silver, gold, public)
var storageBlobDataContributorRoleId = 'ba92f5b4-2d11-453d-a403-e96b0029c9fe'  // Storage Blob Data Contributor

resource storageRoleAssignment 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(sa.id, flexFunc.id, storageBlobDataContributorRoleId)
  scope: sa
  properties: {
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', storageBlobDataContributorRoleId)
    principalId: flexFunc.identity.principalId
    principalType: 'ServicePrincipal'
  }
}

// --- Storage Queue Data Contributor role on the Storage Account ---------------
// Required for Blob Trigger: the runtime uses internal queues to
// handle retries and poison blobs.
var storageQueueDataContributorRoleId = '974c5e8b-45b9-4653-ba55-5f855dd0fb88'  // Storage Queue Data Contributor

resource storageQueueRoleAssignment 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(sa.id, flexFunc.id, storageQueueDataContributorRoleId)
  scope: sa
  properties: {
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', storageQueueDataContributorRoleId)
    principalId: flexFunc.identity.principalId
    principalType: 'ServicePrincipal'
  }
}

// --- EventGrid EventSubscription Contributor role on the Storage Account ------
// Required when the Function App has a blob trigger with source=EventGrid.
// Allows the Function's Managed Identity to create and manage Event Grid
// subscriptions on the Storage Account. Without this role, the runtime fails when
// trying to register the subscription automatically via SyncTriggers.
//
// Built-in role GUID: 428e0ff0-5e57-4d9c-a221-2c70d0e0a443
// Confirm with: az role definition list --query "[?roleName=='EventGrid EventSubscription Contributor']"
//
// Only assigned when enableEventGridRole=true (optional parameter, default false).
// Enable it only on the orchst function, which has the blob trigger configured.
var egEventSubscriptionContributorRoleId = '428e0ff0-5e57-4d9c-a221-2c70d0e0a443'

resource egRoleAssignment 'Microsoft.Authorization/roleAssignments@2022-04-01' = if (enableEventGridRole) {
  name: guid(sa.id, flexFunc.id, egEventSubscriptionContributorRoleId)
  scope: sa
  properties: {
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', egEventSubscriptionContributorRoleId)
    principalId: flexFunc.identity.principalId
    principalType: 'ServicePrincipal'
  }
}


// =============================================================================
// OUTPUTS
// =============================================================================

output functionHostName string = flexFunc.properties.defaultHostName    // host URL
output functionAppId string = flexFunc.id
output functionAppName string = flexFunc.name
output principalId string = flexFunc.identity.principalId               // Managed Identity (useful for other roles)
