// =============================================================================
// MODULE: Key Vault Secrets
// =============================================================================
// Creates the secrets in Azure Key Vault that the application needs at runtime.
// Secret names match exactly the ones read by
// regulatory_agent_ma/indexing/src/config/settings.py via KeyVaultService.
//
// SECRETS CREATED BY THIS MODULE:
//
//   azure-ai-foundry-endpoint             → root endpoint of the AI Services account (for the AzureOpenAI SDK with azure_endpoint)
//   azure-ai-foundry-endpoint-openai-v1   → same endpoint + /openai/v1/ (for the OpenAI SDK with base_url)
//   azure-ai-foundry-api-key              → Azure OpenAI Account key (via listKeys)
//   azure-ai-foundry-deployment-llm-name-agent      → LLM deployment for the agent
//   azure-ai-foundry-deployment-llm-name-indexing-0 → LLM deployment for indexing (gpt-4.1-mini)
//   azure-ai-foundry-deployment-llm-name-indexing-1 → LLM deployment for indexing (e.g. gpt-5.4-mini)
//   azure-ai-foundry-deployment-name                → canonical alias of the indexing deployment used
//                                                      by FunctionChunkStructEnrichmentCU1 (= indexing-0)
//   azure-ai-foundry-api-version          → Azure OpenAI API version
//   azure-datalake-account-name           → ADLS Gen2 Storage Account name
//   azure-datalake-account-key            → ADLS Gen2 Storage Account key (via listKeys)
//   azure-datalake-filesystem-name        → name of the landing container (landing zone)
//   azure-datalake-bronze-container-name   → name of the bronze container (Delta Lake, extracted news)
//   azure-datalake-gold-container-name    → name of the gold container (Delta Lake, indexed news)
//   postgres-host / user / password / db  → credentials and host for Cosmos DB for PostgreSQL (Citus).
//                                            'db' is always 'citus' (the cluster's only DB).
//   postgres-data-schema                  → name of the schema (inside 'citus') reserved for monitoring
//                                            data (MOREA, DataLoggers, Interruptions). Not yet used
//                                            by the app; it is created in a later phase.
//   azure-email-sender-address            → verified sender (e.g.: DoNotReply@<domain>.azurecomm.net)
// The azure-communication-services-connection-string secret is created in the acs-secrets.bicep module.
//
// SCOPE: 'resourceGroup'
// =============================================================================

targetScope = 'resourceGroup'


// =============================================================================
// PARAMETERS
// =============================================================================

param keyVaultName string         // name of the Key Vault where the secrets are created
param accountName string          // name of the AI Services account (Foundry Hub) for listKeys
param datalakeAccountName string  // name of the ADLS Gen2 Storage Account (for listKeys)
param postgresHost string
param postgresUser string
@secure()
param postgresPassword string
@description('Name of the PostgreSQL database used by the application. Always "citus" (the only DB in the Cosmos DB for PostgreSQL cluster).')
param postgresDbName string

@description('Name of the PostgreSQL schema (inside "citus") reserved for monitoring data (MOREA, DataLoggers, Interruptions). Not currently used by the app.')
param postgresDataSchemaName string

@description('Name of the LLM deployment for the agent. E.g.: gpt-5.4.')
param llmAgentDeploymentName string

@description('Name of the LLM deployment for indexing slot 0. E.g.: gpt-4-1-mini.')
param llmIndexing0DeploymentName string

@description('Name of the LLM deployment for indexing slot 1. E.g.: gpt-4-1.')
param llmIndexing1DeploymentName string

@description('Azure OpenAI API version the clients will use.')
param openAiApiVersion string = '2024-08-01-preview'

@description('Sender address for email notifications (e.g.: DoNotReply@<domain>.azurecomm.net). If empty, the secret is not created; the app can use the AZURE_EMAIL_SENDER_ADDRESS environment variable.')
param emailSenderAddress string = ''

@description('Native Azure OpenAI endpoint for the AI Search vectorizer. Must end in openai.azure.com, cognitiveservices.azure.com, services.ai.azure.com or models.ai.azure.com. Different from the AI Foundry endpoint.')
param openAiNativeEndpoint string

@description('AI Foundry Project endpoint, used by AIProjectClient (Chainlit app).')
param foundryProjectEndpoint string

@description('Application Insights connection string for the Chainlit app.')
param appInsightsConnectionString string


// =============================================================================
// REFERENCES TO EXISTING RESOURCES
// =============================================================================
// 'existing' imports the reference so we can call listKeys / listAdminKeys
// and read properties without recreating the resources.
// =============================================================================

resource kv 'Microsoft.KeyVault/vaults@2023-07-01' existing = {
  name: keyVaultName
}

// srch: reference removed; listAdminKeys(resourceId(...)) is used directly
// to avoid a reference to a nullable resource when searchServiceName = ''

resource oai 'Microsoft.CognitiveServices/accounts@2025-04-01-preview' existing = {
  name: accountName
}

resource sa 'Microsoft.Storage/storageAccounts@2023-05-01' existing = {
  name: datalakeAccountName
}


// =============================================================================
// SECRETS
// =============================================================================

// --- Azure AI Foundry (OpenAI) -----------------------------------------------
// listKeys() returns the account's two keys (key1 and key2).
// For rotation: update the secret with key2 and regenerate key1.

resource secretOpenAiEndpoint 'Microsoft.KeyVault/vaults/secrets@2023-07-01' = {
  parent: kv
  name: 'azure-ai-foundry-endpoint'
  properties: {
    value: oai.properties.endpoint
  }
}

// Endpoint with the /openai/v1/ suffix for clients that use openai.OpenAI(base_url=...).
// oai.properties.endpoint already ends in '/' → 'openai/v1/' is appended directly.
// Affected clients: FunctionSourcesScraper, FunctionChunkStructEnrichmentCU1.
// FunctionIndexUpsertCU1 uses AzureOpenAI(azure_endpoint=...) → keeps reading 'azure-ai-foundry-endpoint'.
resource secretOpenAiEndpointOpenAiV1 'Microsoft.KeyVault/vaults/secrets@2023-07-01' = {
  parent: kv
  name: 'azure-ai-foundry-endpoint-openai-v1'
  properties: {
    value: '${oai.properties.endpoint}openai/v1/'
  }
}

resource secretOpenAiApiKey 'Microsoft.KeyVault/vaults/secrets@2023-07-01' = {
  parent: kv
  name: 'azure-ai-foundry-api-key'
  properties: {
    value: oai.listKeys().key1
  }
}

resource secretLlmAgentDeploymentName 'Microsoft.KeyVault/vaults/secrets@2023-07-01' = {
  parent: kv
  name: 'azure-ai-foundry-deployment-llm-name-agent'
  properties: {
    value: llmAgentDeploymentName
  }
}

resource secretLlmIndexing0DeploymentName 'Microsoft.KeyVault/vaults/secrets@2023-07-01' = {
  parent: kv
  name: 'azure-ai-foundry-deployment-llm-name-indexing-0'
  properties: {
    value: llmIndexing0DeploymentName
  }
}

resource secretLlmIndexing1DeploymentName 'Microsoft.KeyVault/vaults/secrets@2023-07-01' = {
  parent: kv
  name: 'azure-ai-foundry-deployment-llm-name-indexing-1'
  properties: {
    value: llmIndexing1DeploymentName
  }
}

// Canonical alias for FunctionChunkStructEnrichmentCU1 (and other pipeline components
// that read azure-ai-foundry-deployment-name). Points to the indexing slot-0 deployment.
resource secretEnrichmentDeploymentName 'Microsoft.KeyVault/vaults/secrets@2023-07-01' = {
  parent: kv
  name: 'azure-ai-foundry-deployment-name'
  properties: {
    value: llmIndexing0DeploymentName
  }
}

resource secretOpenAiApiVersion 'Microsoft.KeyVault/vaults/secrets@2023-07-01' = {
  parent: kv
  name: 'azure-ai-foundry-api-version'
  properties: {
    value: openAiApiVersion
  }
}

// --- Azure Data Lake Storage Gen2 --------------------------------------------
// listKeys() returns the storage account access keys.
// The first key (keys[0]) is stored. For rotation: update with keys[1] and regenerate keys[0].

resource secretDatalakeAccountName 'Microsoft.KeyVault/vaults/secrets@2023-07-01' = {
  parent: kv
  name: 'azure-datalake-account-name'
  properties: {
    value: sa.name
  }
}

resource secretDatalakeAccountKey 'Microsoft.KeyVault/vaults/secrets@2023-07-01' = {
  parent: kv
  name: 'azure-datalake-account-key'
  properties: {
    value: sa.listKeys().keys[0].value
  }
}

resource secretDatalakeFilesystemName 'Microsoft.KeyVault/vaults/secrets@2023-07-01' = {
  parent: kv
  name: 'azure-datalake-filesystem-name'
  properties: {
    value: 'landing'  // landing zone container (raw files)
  }
}

resource secretDatalakeBronzeContainerName 'Microsoft.KeyVault/vaults/secrets@2023-07-01' = {
  parent: kv
  name: 'azure-datalake-bronze-container-name'
  properties: {
    value: 'bronze'  // bronze layer container (Delta Lake, ingested untransformed data)
  }
}

resource secretDatalakeGoldContainerName 'Microsoft.KeyVault/vaults/secrets@2023-07-01' = {
  parent: kv
  name: 'azure-datalake-gold-container-name'
  properties: {
    value: 'gold'  // gold layer container (Delta Lake, news indexed with embeddings)
  }
}

// --- PostgreSQL secrets -------------------------------------------------------
resource secretPostgresHost 'Microsoft.KeyVault/vaults/secrets@2023-07-01' = {
  parent: kv
  name: 'postgres-host'
  properties: {
    value: postgresHost
  }
}

resource secretPostgresUser 'Microsoft.KeyVault/vaults/secrets@2023-07-01' = {
  parent: kv
  name: 'postgres-user'
  properties: {
    value: postgresUser
  }
}

resource secretPostgresPassword 'Microsoft.KeyVault/vaults/secrets@2023-07-01' = {
  parent: kv
  name: 'postgres-password'
  properties: {
    value: postgresPassword
  }
}

resource secretPostgresDb 'Microsoft.KeyVault/vaults/secrets@2023-07-01' = {
  parent: kv
  name: 'postgres-db'
  properties: {
    value: postgresDbName
  }
}

resource secretPostgresDataSchema 'Microsoft.KeyVault/vaults/secrets@2023-07-01' = {
  parent: kv
  name: 'postgres-data-schema'
  properties: {
    value: postgresDataSchemaName
  }
}

// --- Azure Communication Services - Email (sender) ---------------------------
// The ACS connection string is created in modules/keyvault/acs-secrets.bicep (avoids BCP422).
// Sender: created if emailSenderAddress is passed (the app reads Key Vault or the AZURE_EMAIL_SENDER_ADDRESS variable).

resource secretEmailSenderAddress 'Microsoft.KeyVault/vaults/secrets@2023-07-01' = if (!empty(emailSenderAddress)) {
  parent: kv
  name: 'azure-email-sender-address'
  properties: {
    value: emailSenderAddress
  }
}

// --- Azure OpenAI (vectorizer for AI Search / Foundry) -----------------------
// The AI Search vectorizer requires the native Azure OpenAI endpoint (openai.azure.com),
// which is different from the AI Foundry endpoint.

resource secretAoaiEndpoint 'Microsoft.KeyVault/vaults/secrets@2023-07-01' = {
  parent: kv
  name: 'azure-openai-endpoint'
  properties: {
    value: openAiNativeEndpoint
  }
}

resource secretAoaiApiKey 'Microsoft.KeyVault/vaults/secrets@2023-07-01' = {
  parent: kv
  name: 'azure-openai-api-key'
  properties: {
    value: oai.listKeys().key1
  }
}

// --- Azure AI Foundry Project Endpoint (AIProjectClient) ------------------
// Endpoint for the AI Projects client used by the Chainlit app.
// Format: https://<hubName>.cognitiveservices.azure.com/api/projects/<projectName>

resource secretFoundryProjectEndpoint 'Microsoft.KeyVault/vaults/secrets@2023-07-01' = {
  parent: kv
  name: 'azure-ai-foundry-project-endpoint'
  properties: {
    value: foundryProjectEndpoint
  }
}

// --- Application Insights Connection String --------------------------------
// Connection string so the App Insights SDK can send telemetry.
// Resolved in settings.py as APPLICATION_INSIGHTS_CONNECTION_STRING.

resource secretAppInsightsConnectionString 'Microsoft.KeyVault/vaults/secrets@2023-07-01' = {
  parent: kv
  name: 'app-insights-connection-string'
  properties: {
    value: appInsightsConnectionString
  }
}

