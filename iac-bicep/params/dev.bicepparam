using '../src/main.bicep'

// =============================================================================
// CU03 — AQUAFLOW Multi-Agent Assistant — DEV parameters (IAC_NEW)
// =============================================================================
//
// GENERATED RESOURCE NAMES (company-project-type-environment-enumerator):
//   Resource Group           : rg-woodgrove-aquaflow-poc-dev-001
//   Storage (Data Lake)      : dlswoodgroveaquaflowdev001
//   Storage (Ops)            : stwoodgroveaquaflowdev001
//   Key Vault                : kv-aquaflow-poc-dev-001
//   Log Analytics            : log-woodgrove-aquaflow-poc-dev-001
//   App Insights             : appi-woodgrove-aquaflow-poc-dev-001
//   App Service Plan         : asp-woodgrove-aquaflow-poc-dev-001
//   App Service (frontend)   : app-woodgrove-aquaflow-poc-dev-001
//   Cosmos DB for PostgreSQL : cosmos-woodgrove-aquaflow-poc-dev-001 (Citus, single-node)
//     - Single DB            : citus (Cosmos DB for PostgreSQL does not allow creating other DBs)
//     - Conversations schema : public (Chainlit tables, created automatically at runtime)
//     - Monitoring data schema: aquaflow_data (MOREA, DataLoggers, Interruptions)
//   Container Registry       : crwoodgroveaquaflowpocdev001
//   AI Foundry Hub/Account   : hub-woodgrove-aquaflow-poc-dev-001
//   AI Foundry Project       : proj-woodgrove-aquaflow-poc-dev-001
//   Data Factory             : adf-woodgrove-aquaflow-poc-dev-001
//   Cost Budget              : budget-woodgrove-aquaflow-poc-dev-001
//
// To deploy to another environment/subscription: change 'enumerador' and the
// values marked below (developerObjectId, costAlertEmails).
// =============================================================================

param empresa    = 'woodgrove'
param proyecto   = 'aquaflow'
param tipo       = 'poc'
param entorno    = 'dev'
param enumerador = '009'
param location   = 'eastus2'
param appServiceLocation = 'eastus2'
param cosmosLocation     = 'eastus2'

// =============================================================================
// COSMOS DB FOR POSTGRESQL (CITUS) — conversation history (Chainlit)
// =============================================================================
// The administrator user is always 'citus' (fixed, not configurable).
//
// NOTE: Cosmos DB for PostgreSQL (Citus) only allows the 'citus' DB (others
// cannot be created, neither via ARM nor via SQL). The Chainlit app connects to
// 'citus' and creates its tables in the 'public' schema automatically.
//
// The value is read directly from this file (it is not passed as a command-line
// argument): in the deployment environment, passing it as a CLI argument
// appended an invisible \r\n at the end, which stored in Key Vault a
// password different from the real one and silently broke authentication against
// Postgres. Edit it here if another value is needed.
param postgresAdminPassword = '<REPLACE_SECRET>'
// Schema name (inside 'citus') reserved for monitoring data
// (MOREA, DataLoggers, Interruptions). It is created in a later phase; not
// currently used by the app.
param postgresDataSchemaName = 'aquaflow_data'
param postgresCoordinatorEdition = 'BurstableMemoryOptimized' // 1 vCore Burstable, ~2 GiB RAM
param postgresCoordinatorVCores  = 1
param postgresStorageSizeGb      = 32
param postgresNodeCount          = 0   // 0 = coordinator only (single-node)

// =============================================================================
// NAME PREFIXES
// =============================================================================
param rgNamePrefix       = 'rg'
param storageAccountPrefix = 'dls'
param stgOpsPrefix       = 'st'
param logPrefix          = 'log'
param appiPrefix         = 'appi'
param planPrefix         = 'asp'
param webPrefix          = 'app'
param kvPrefix            = 'kv'
param hubPrefix           = 'hub'
param projPrefix          = 'proj'
param cosmosPrefix        = 'cosmos'
param acrPrefix           = 'cr'
param budgetPrefix        = 'budget'
param flexPlanPrefix      = 'asp-flex'
param adfPrefix           = 'adf'
param acsPrefix           = 'acs'
param logicAppPrefix      = 'logic'

// =============================================================================
// APP SERVICE (Chainlit frontend)
// =============================================================================
// linuxFxVersion placeholder: the Web App (image) deployment step
// overrides this with the real image cu03-aquaflow-chat:<timestamp>
// published to the ACR, once it exists.
param appServiceSku   = 'B1'
param linuxFxVersion  = 'DOCKER|mcr.microsoft.com/appsvc/staticsite:latest'
param logRetentionDays = 30

// =============================================================================
// MODULES TO CREATE (initial CU03 scope: front end + agent + data only)
// =============================================================================
param createAppServicePlan   = true
param createWebApp           = true
param createOpenAiDeployments = true
param createKeyVaultRbac     = true
param createFoundryRbac      = true
param createDataFactory      = true
param createAcs              = true
param createLogicApp         = true

// No Function Apps in this scope (only bringing up the front end for now)
param funcRoles = ['data', 'tools']

// =============================================================================
// COSTS
// =============================================================================
param costAlertEnabled     = true
param costAlertBudgetAmount = 120
param costAlertStepAmount   = 30
param costAlertStartDate    = '2026-06-01T00:00:00Z'
param costAlertEmails = [
  'dev@example.com'
]

// =============================================================================
// AI FOUNDRY / OPENAI
// =============================================================================
param defaultLlmAgentDeploymentName = 'gpt-5-mini-standard'
param openAiApiVersion = '2024-08-01-preview'

// Object ID of the developer user/SP for RBAC on KV and Foundry
param developerObjectId = '00000000-0000-0000-0000-000000000004'

// =============================================================================
// COMMUNICATION SERVICES (not used in this scope, required by the schema)
// =============================================================================
param acsDataLocation = 'United States'
param acsLocation     = 'global'

// =============================================================================
// TAGS
// =============================================================================
param tags = {
  Company:     'woodgrove'
  Project:     'aquaflow'
  Type:        'poc'
  Environment: 'dev'
  Owner:       'IA-Team'
  CostCenter:  'cu03'
  UseCase:     'CU03-SistemaMultiagente-Aquaflow'
}
