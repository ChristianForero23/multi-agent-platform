// =============================================================================
// MODULE: Azure OpenAI Account
// =============================================================================
// Azure OpenAI Service is Microsoft's managed service that provides access
// to OpenAI models (GPT-4, embeddings, DALL-E, Whisper) with:
//   - Enterprise security (private networks, Managed Identity, compliance)
//   - Microsoft availability SLA
//   - Billing integrated into the Azure subscription
//   - Configurable content policies and filters
//
// KEY CONCEPTS:
//   - Account (this resource): the service "container". Defines the region,
//     the SKU and general policies. Only one is created per project.
//   - Deployment (deployments.bicep module): an instance of a specific model
//     deployed inside the Account. For example: an instance of gpt-4.1-mini
//     with a certain capacity (TPM = tokens per minute).
//
// ANALOGY: the Account is like a "factory" and the deployments are the specific
// "production lines" for each model.
//
// ARCHITECTURE FLOW:
//   Function App / Web App / API → call the configured LLM deployment
//                                   for processing and responses.
//
// IMPORTANT: model availability by region
//   Not all models are available in all Azure regions.
//   Check availability before deploying:
//   https://learn.microsoft.com/azure/ai-services/openai/concepts/models
//
// SCOPE: 'resourceGroup'
// =============================================================================

targetScope = 'resourceGroup'


// =============================================================================
// PARAMETERS
// =============================================================================

param openAiName string  // account name, e.g.: oai-acme-aciac-poc-dev-001
param location string    // IMPORTANT: must be a region that supports Azure OpenAI
param tags object


// =============================================================================
// RESOURCES
// =============================================================================

// --- Azure OpenAI Account ----------------------------------------------------
// kind: 'OpenAI' — specifies that this Cognitive Services account is of type OpenAI.
//   (Microsoft.CognitiveServices/accounts is used for multiple cognitive services;
//   the 'kind' distinguishes between OpenAI, ComputerVision, TextAnalytics, etc.)
//
// sku.name: 'S0' — currently the only SKU available for Azure OpenAI.
//   Capacity (tokens per minute) is configured at deployment level, not account level.
//
// publicNetworkAccess: 'Enabled' — reachable from the internet.
//   For production consider 'Disabled' + Private Endpoint.
//
// disableLocalAuth: false — allows authentication with API keys.
//   For production consider true + Managed Identity (more secure, no keys to rotate).
resource oai 'Microsoft.CognitiveServices/accounts@2025-04-01-preview' = {
  name: openAiName
  location: location
  kind: 'OpenAI'
  tags: tags
  sku: {
    name: 'S0'  // only SKU for Azure OpenAI; capacity is controlled in the deployments
  }
  properties: {
    publicNetworkAccess: 'Enabled'
    disableLocalAuth: false  // allows API keys (simpler for dev/poc)
    customSubDomainName: openAiName  // enables the {name}.openai.azure.com endpoint required by the AI Search vectorizer
  }
}


// =============================================================================
// OUTPUTS
// =============================================================================
// The ID and endpoint are passed to the deployments module and as App Settings
// to the Web App and Function App so they can call the models.
// =============================================================================

output openAiId string = oai.id
output openAiEndpoint string = oai.properties.endpoint  // e.g.: https://<name>.openai.azure.com/
output openAiName string = oai.name
