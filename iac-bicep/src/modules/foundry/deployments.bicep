// =============================================================================
// MODULE: Azure OpenAI — Model Deployments
// =============================================================================
// Project: proyecto — News RAG Agent (NewsRag)
//
// A "deployment" in Azure OpenAI is a specific instance of a model
// deployed inside your account. It is the resource your apps call directly.
//
// MODELS CREATED BY THIS MODULE (1 deployment):
//
//   gpt-4o-mini-standard (model: gpt-4o-mini):
//     Single LLM deployment for the agent and indexing.
//
// IMPORTANT: check quota and regional availability BEFORE deploying.
//   - The models must be available in the Account's region (eastus2).
//   - Quota (TPM) is requested in Azure OpenAI Studio or via a support ticket.
//   - gpt-5.4-mini: check availability in the region before deploying.
//     https://learn.microsoft.com/azure/ai-services/openai/concepts/models
//
// DEPENDENCY: the Foundry Hub (hub.bicep) must exist first.
//
// SCOPE: 'resourceGroup'
// =============================================================================

targetScope = 'resourceGroup'


// =============================================================================
// PARAMETERS
// =============================================================================

param accountName string  // name of the AI Services account (Foundry Hub) where the deployments live


// =============================================================================
// RESOURCES
// =============================================================================

// --- Reference to the existing AI Services Account (Foundry Hub) -------------
resource oai 'Microsoft.CognitiveServices/accounts@2025-04-01-preview' existing = {
  name: accountName
}

// NOTE: deployments are created serially (dependsOn) to avoid concurrency
//   conflicts on the same OpenAI Account. Azure may reject multiple
//   parallel deployments with conflict or throttling errors.

// --- Deployment 1: GPT-5-mini (single agent) ----------------------------------
// NOTE: gpt-4o / gpt-4o-mini are deprecated for new deployments as of
// 2026-03-31. gpt-5.1 has 0 quota (Batch only) in eastus2 for this
// subscription. gpt-5-mini (5.x family, GlobalStandard) has 500K TPM
// available and unused, so it is used as the agent model.
resource depGpt4oMiniStandard 'Microsoft.CognitiveServices/accounts/deployments@2025-04-01-preview' = {
  parent: oai
  name: 'gpt-5-mini-standard'
  sku: {
    name: 'GlobalStandard'
    capacity: 50  // 50,000 TPM
  }
  properties: {
    model: {
      format: 'OpenAI'
      name: 'gpt-5-mini'
      version: '2025-08-07'
    }
  }
}

// --- Deployment 2: GPT-4.1 ----------------------------------------------------
// Required by the 4 Foundry agents (orchestrator + 3 specialists, see
// foundry-woodgrove/agents/*.json: definition.model = "gpt-4.1"). Without this
// deployment, agent calls fail with 404 DeploymentNotFound.
resource depGpt41 'Microsoft.CognitiveServices/accounts/deployments@2025-04-01-preview' = {
  parent: oai
  name: 'gpt-4.1'
  sku: {
    name: 'GlobalStandard'
    capacity: 500  // 500,000 TPM
  }
  properties: {
    model: {
      format: 'OpenAI'
      name: 'gpt-4.1'
      version: '2025-04-14'
    }
  }
  dependsOn: [depGpt4oMiniStandard]
}

// =============================================================================
// OUTPUTS
// =============================================================================

output llmAgentDeploymentName string          = depGpt4oMiniStandard.name
output gpt5MiniAgentDeploymentName string    = depGpt4oMiniStandard.name
output gpt5MiniIndexingDeploymentName string = depGpt4oMiniStandard.name
output gpt51AgentDeploymentName string       = depGpt4oMiniStandard.name
output gpt41AgentDeploymentName string       = depGpt41.name
