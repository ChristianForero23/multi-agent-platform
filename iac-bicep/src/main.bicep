targetScope = 'subscription'

param empresa string
param proyecto string
param tipo string
param entorno string
param enumerador string
param location string
param appServiceLocation string
param cosmosLocation string
@secure()
param postgresAdminPassword string
@description('Name of the PostgreSQL schema (inside the single "citus" DB) reserved for monitoring data (MOREA, DataLoggers, Interruptions). Not currently used by the app.')
param postgresDataSchemaName string

@description('Coordinator node edition for Cosmos DB for PostgreSQL (Citus): BurstableMemoryOptimized, GeneralPurpose or MemoryOptimized.')
param postgresCoordinatorEdition string

@description('Coordinator node vCores.')
param postgresCoordinatorVCores int

@description('Coordinator storage in GB.')
param postgresStorageSizeGb int

@description('Number of worker nodes in the Citus cluster. 0 = coordinator only (single-node, recommended for PoC).')
param postgresNodeCount int
param tags object
param developerObjectId string
param appServiceSku string
param createAppServicePlan bool
param createWebApp bool
param createOpenAiDeployments bool
param createKeyVaultRbac bool
param createFoundryRbac bool
param createDataFactory bool
param createAcs bool
param createLogicApp bool
param linuxFxVersion string
param logRetentionDays int
param costAlertEnabled bool
param costAlertBudgetAmount int
param costAlertStepAmount int
param costAlertEmails array
param costAlertStartDate string
param funcRoles array
param defaultLlmAgentDeploymentName string
param openAiApiVersion string
param rgNamePrefix string
param storageAccountPrefix string
param stgOpsPrefix string
param logPrefix string
param appiPrefix string
param planPrefix string
param webPrefix string
param kvPrefix string
param hubPrefix string
param projPrefix string
param cosmosPrefix string
param acrPrefix string
param budgetPrefix string
param flexPlanPrefix string
param adfPrefix string
param acsPrefix string
param acsDataLocation string
param acsLocation string
param logicAppPrefix string

var rgName = toLower('${rgNamePrefix}-${empresa}-${proyecto}-${tipo}-${entorno}-${enumerador}')
// Storage account names: global limit of 24 characters; 'tipo' is omitted so as not to exceed
// the limit with long project names (e.g. 'aquaflow').
var storageAccountName = toLower('${storageAccountPrefix}${empresa}${proyecto}${entorno}${enumerador}')
var stgOpsName = toLower('${stgOpsPrefix}${empresa}${proyecto}${entorno}${enumerador}')
var logName = toLower('${logPrefix}-${empresa}-${proyecto}-${tipo}-${entorno}-${enumerador}')
var appiName = toLower('${appiPrefix}-${empresa}-${proyecto}-${tipo}-${entorno}-${enumerador}')
var planName = toLower('${planPrefix}-${empresa}-${proyecto}-${tipo}-${entorno}-${enumerador}')
var webName = toLower('${webPrefix}-${empresa}-${proyecto}-${tipo}-${entorno}-${enumerador}')
var kvName = toLower('${kvPrefix}-${proyecto}-${tipo}-${entorno}-${enumerador}')
var hubName = toLower('${hubPrefix}-${empresa}-${proyecto}-${tipo}-${entorno}-${enumerador}')
var projName = toLower('${projPrefix}-${empresa}-${proyecto}-${tipo}-${entorno}-${enumerador}')
var cosmosName = toLower('${cosmosPrefix}-${empresa}-${proyecto}-${tipo}-${entorno}-${enumerador}')
var crName = toLower('${acrPrefix}${empresa}${proyecto}${tipo}${entorno}${enumerador}')
var budgetName = toLower('${budgetPrefix}-${empresa}-${proyecto}-${tipo}-${entorno}-${enumerador}')
var adfName = toLower('${adfPrefix}-${empresa}-${proyecto}-${tipo}-${entorno}-${enumerador}')
var acsName = toLower('${acsPrefix}${empresa}${proyecto}${tipo}${entorno}${enumerador}')
var logicAppName = toLower('${logicAppPrefix}-${empresa}-${proyecto}-${tipo}-${entorno}-${enumerador}')

resource rg 'Microsoft.Resources/resourceGroups@2024-11-01' = {
  name: rgName
  location: location
  tags: tags
}

module stg 'modules/storage/account.bicep' = {
  name: 'deploy-${storageAccountName}'
  scope: resourceGroup(rg.name)
  params: {
    storageAccountName: storageAccountName
    location: location
    tags: tags
    containers: [
      { name: 'landing', publicAccess: 'None' }
      { name: 'bronze', publicAccess: 'None' }
      { name: 'silver', publicAccess: 'None' }
      { name: 'gold', publicAccess: 'None' }
    ]
    allowBlobPublicAccess: false
    isHnsEnabled: true
    enableChangeFeed: false
  }
}

module stgInitFolders 'modules/storage/init-folders.bicep' = {
  name: 'deploy-${storageAccountName}-init-folders'
  scope: resourceGroup(rg.name)
  params: {
    storageAccountName: storageAccountName
    location: location
    tags: tags
  }
  dependsOn: [stg]
}

module stgOps 'modules/storage/account.bicep' = {
  name: 'deploy-${stgOpsName}'
  scope: resourceGroup(rg.name)
  params: {
    storageAccountName: stgOpsName
    location: location
    tags: tags
    containers: []
    allowBlobPublicAccess: false
    isHnsEnabled: false
    enableChangeFeed: false
  }
}

module kv 'modules/keyvault/keyvault.bicep' = {
  name: 'deploy-${kvName}'
  scope: resourceGroup(rg.name)
  params: {
    keyVaultName: kvName
    location: location
    tags: tags
  }
}
// Common app settings: plain resource names + Key Vault references for secrets
var sharedSecretSettings = {
  FOUNDRY_ACCOUNT_NAME: foundryHub.outputs.hubName
  FOUNDRY_PROJECT_NAME: foundryHub.outputs.projectName
  AZURE_AI_FOUNDRY_ENDPOINT: format('@Microsoft.KeyVault(SecretUri={0}secrets/{1}/)', kv.outputs.keyVaultUri, 'azure-ai-foundry-endpoint')
  AZURE_AI_FOUNDRY_ENDPOINT_OPENAI_V1: format('@Microsoft.KeyVault(SecretUri={0}secrets/{1}/)', kv.outputs.keyVaultUri, 'azure-ai-foundry-endpoint-openai-v1')
  AZURE_AI_FOUNDRY_API_KEY: format('@Microsoft.KeyVault(SecretUri={0}secrets/{1}/)', kv.outputs.keyVaultUri, 'azure-ai-foundry-api-key')
  AZURE_AI_FOUNDRY_PROJECT_ENDPOINT: format('@Microsoft.KeyVault(SecretUri={0}secrets/{1}/)', kv.outputs.keyVaultUri, 'azure-ai-foundry-project-endpoint')
  AZURE_AI_FOUNDRY_DEPLOYMENT_LLM_NAME_AGENT: format('@Microsoft.KeyVault(SecretUri={0}secrets/{1}/)', kv.outputs.keyVaultUri, 'azure-ai-foundry-deployment-llm-name-agent')
  AZURE_AI_FOUNDRY_DEPLOYMENT_LLM_NAME_INDEXING_0: format('@Microsoft.KeyVault(SecretUri={0}secrets/{1}/)', kv.outputs.keyVaultUri, 'azure-ai-foundry-deployment-llm-name-indexing-0')
  AZURE_AI_FOUNDRY_DEPLOYMENT_LLM_NAME_INDEXING_1: format('@Microsoft.KeyVault(SecretUri={0}secrets/{1}/)', kv.outputs.keyVaultUri, 'azure-ai-foundry-deployment-llm-name-indexing-1')
  AZURE_AI_FOUNDRY_API_VERSION: format('@Microsoft.KeyVault(SecretUri={0}secrets/{1}/)', kv.outputs.keyVaultUri, 'azure-ai-foundry-api-version')

  STORAGE_ACCOUNT_NAME: storageAccountName
  DATALAKE_ACCOUNT_NAME: storageAccountName
  DATALAKE_ACCOUNT_KEY: format('@Microsoft.KeyVault(SecretUri={0}secrets/{1}/)', kv.outputs.keyVaultUri, 'azure-datalake-account-key')
  DATALAKE_FILESYSTEM_NAME: format('@Microsoft.KeyVault(SecretUri={0}secrets/{1}/)', kv.outputs.keyVaultUri, 'azure-datalake-filesystem-name')
  DATALAKE_BRONZE_CONTAINER_NAME: format('@Microsoft.KeyVault(SecretUri={0}secrets/{1}/)', kv.outputs.keyVaultUri, 'azure-datalake-bronze-container-name')
  DATALAKE_GOLD_CONTAINER_NAME: format('@Microsoft.KeyVault(SecretUri={0}secrets/{1}/)', kv.outputs.keyVaultUri, 'azure-datalake-gold-container-name')

  POSTGRES_HOST: format('@Microsoft.KeyVault(SecretUri={0}secrets/{1}/)', kv.outputs.keyVaultUri, 'postgres-host')
  POSTGRES_DB: format('@Microsoft.KeyVault(SecretUri={0}secrets/{1}/)', kv.outputs.keyVaultUri, 'postgres-db')
  POSTGRES_USER: format('@Microsoft.KeyVault(SecretUri={0}secrets/{1}/)', kv.outputs.keyVaultUri, 'postgres-user')
  POSTGRES_PASSWORD: format('@Microsoft.KeyVault(SecretUri={0}secrets/{1}/)', kv.outputs.keyVaultUri, 'postgres-password')

  // Use the standard setting name so App Service auto-wires the SDK telemetry
  //APPLICATIONINSIGHTS_CONNECTION_STRING: format('@Microsoft.KeyVault(SecretUri={0}secrets/{1}/)', kv.outputs.keyVaultUri, 'app-insights-connection-string')
}

var acsEmailSettings = createAcs ? {
  EMAIL_SENDER_ADDRESS: format('@Microsoft.KeyVault(SecretUri={0}secrets/{1}/)', kv.outputs.keyVaultUri, 'azure-email-sender-address')
} : {}

module log 'modules/monitor/loganalytics.bicep' = {
  name: 'deploy-${logName}'
  scope: resourceGroup(rg.name)
  params: {
    workspaceName: logName
    location: location
    tags: tags
    retentionInDays: logRetentionDays
  }
}

module appi 'modules/monitor/appinsights.bicep' = {
  name: 'deploy-${appiName}'
  scope: resourceGroup(rg.name)
  params: {
    appInsightsName: appiName
    location: location
    tags: tags
    workspaceResourceId: log.outputs.workspaceId
  }
}

module adf 'modules/datafactory/factory.bicep' = if (createDataFactory) {
  name: 'deploy-${adfName}'
  scope: resourceGroup(rg.name)
  params: {
    factoryName: adfName
    location: location
    tags: tags
  }
}

module acs 'modules/communication/acs.bicep' = if (createAcs) {
  name: 'deploy-${acsName}'
  scope: resourceGroup(rg.name)
  params: {
    acsName: acsName
    location: acsLocation
    tags: tags
    dataLocation: acsDataLocation
  }
}

// Logic App: the base IaC only creates the resource with the module's placeholder
// definition (manual trigger + 200 OK). The real content (sending alerts
// via ACS) and the RBAC needed to send them are deployed separately in
// IAC_Post_Cu03/07-logicapp, just as ADF/Foundry/Functions receive their
// content in their own post-IaC steps.
module logicApp 'modules/logicapp/workflow.bicep' = if (createLogicApp) {
  name: 'deploy-${logicAppName}'
  scope: resourceGroup(rg.name)
  params: {
    workflowName: logicAppName
    location: location
    tags: tags
  }
}

module asp 'modules/appservice/plan.bicep' = if (createAppServicePlan) {
  name: 'deploy-${planName}'
  scope: resourceGroup(rg.name)
  params: {
    planName: planName
    location: appServiceLocation
    tags: tags
    skuName: appServiceSku
  }
}

module web 'modules/appservice/webapp.bicep' = if (createWebApp && createAppServicePlan) {
  name: 'deploy-${webName}'
  scope: resourceGroup(rg.name)
  params: {
    webAppName: webName
    location: appServiceLocation
    tags: tags
    planId: asp!.outputs.planId
    linuxFxVersion: linuxFxVersion
    acrName: acr.outputs.acrName
    keyVaultName: kv.outputs.keyVaultName
    foundryAccountName: foundryHub.outputs.hubName
    foundryProjectName: foundryHub.outputs.projectName
    appSettings: union({
      AZURE_KEY_VAULT_URL: kv.outputs.keyVaultUri
      // KeyVaultService (src/services/key_vault_service.py) reads KEY_VAULT_URL,
      // not AZURE_KEY_VAULT_URL. Without this key the client is never initialized
      // and all secrets (including PROJECT_ENDPOINT) return None.
      KEY_VAULT_URL: kv.outputs.keyVaultUri
    }, sharedSecretSettings, acsEmailSettings)
  }
}

module flexPlans 'modules/function/flexplan.bicep' = [for (role, i) in funcRoles: {
  name: 'deploy-asp-flex-${empresa}-${proyecto}-${tipo}-${entorno}-${enumerador}-${role}'
  scope: resourceGroup(rg.name)
  params: {
    planName: toLower('${flexPlanPrefix}-${empresa}-${proyecto}-${tipo}-${entorno}-${enumerador}-${role}')
    location: location
    tags: tags
  }
}]

var orchstSettings = {
  // Example custom settings: replace or extend with real values when needed
  EXAMPLE_SETTING_ONE: 'replace-me'
  EXAMPLE_SETTING_TWO: 'replace-me'
}

module flexFuncs 'modules/function/flexfunctionapp.bicep' = [for (role, i) in funcRoles: {
  name: 'deploy-func-flex-${empresa}-${proyecto}-${tipo}-${entorno}-${enumerador}-${role}'
  scope: resourceGroup(rg.name)
  params: {
    functionAppName: toLower('func-${empresa}-${proyecto}-${tipo}-${entorno}-${enumerador}-${role}')
    location: location
    tags: tags
    planId: flexPlans[i].outputs.planId
    storageAccountName: stgOpsName
    appInsightsConnectionString: appi.outputs.connectionString
    keyVaultName: kv.outputs.keyVaultName
    appSettings: role == 'orchst'
      ? union(orchstSettings, sharedSecretSettings, acsEmailSettings)
      : union(sharedSecretSettings, acsEmailSettings)
    instanceMemoryMB: role == 'retriever' ? 512 : 2048
    alwaysReadyHttpInstances: 0
    enableEventGridRole: false
  }
}]

module oaiDeps 'modules/foundry/deployments.bicep' = if (createOpenAiDeployments) {
  name: 'deploy-oai-models-${rgName}'
  scope: resourceGroup(rg.name)
  params: {
    accountName: foundryHub.outputs.hubName
  }
}

// Resolve deployment names to plain strings to avoid object-valued parameters when the deployment module is skipped
var llmAgentDeploymentName = string(createOpenAiDeployments ? oaiDeps!.outputs.llmAgentDeploymentName : defaultLlmAgentDeploymentName)
var gpt5MiniIndexingDeploymentName = string(createOpenAiDeployments ? oaiDeps!.outputs.gpt5MiniIndexingDeploymentName : defaultLlmAgentDeploymentName)
var gpt51AgentDeploymentName = string(createOpenAiDeployments ? oaiDeps!.outputs.gpt51AgentDeploymentName : defaultLlmAgentDeploymentName)

// NOTE: accessing 'module.outputs' as a whole object (instead of a
// specific property) generates 'reference(...).outputs' in ARM, whose value
// is {type, value} per property — not the unwrapped value. That is why
// each property is accessed directly in each branch of the conditional.
var webAppNameOut = (createWebApp && createAppServicePlan) ? web!.outputs.webAppName : ''
var webAppHostNameOut = (createWebApp && createAppServicePlan) ? web!.outputs.defaultHostName : ''

var costBudgetIdOut = costAlertEnabled ? costBudget!.outputs.budgetId : ''

var funcOrchstNameOut = length(funcRoles) > 0 ? flexFuncs[0].outputs.functionAppName : ''
var funcCompareNameOut = length(funcRoles) > 1 ? flexFuncs[1].outputs.functionAppName : ''
var funcValidateNameOut = length(funcRoles) > 2 ? flexFuncs[2].outputs.functionAppName : ''
var funcExtstrucNameOut = length(funcRoles) > 3 ? flexFuncs[3].outputs.functionAppName : ''

var functionApps = {
  orchst: funcOrchstNameOut
  compare: funcCompareNameOut
  validate: funcValidateNameOut
  extstruc: funcExtstrucNameOut
}

module cosmos 'modules/cosmosdb/account.bicep' = {
  name: 'deploy-${cosmosName}'
  scope: resourceGroup(rg.name)
  params: {
    serverName: cosmosName
    location: cosmosLocation
    tags: tags
    adminPassword: postgresAdminPassword
    coordinatorServerEdition: postgresCoordinatorEdition
    coordinatorVCores: postgresCoordinatorVCores
    coordinatorStorageQuotaInMb: postgresStorageSizeGb * 1024
    nodeCount: postgresNodeCount
    postgresqlVersion: '16'
  }
}

module acr 'modules/containerregistry/registry.bicep' = {
  name: 'deploy-${crName}'
  scope: resourceGroup(rg.name)
  params: {
    registryName: crName
    location: location
    tags: tags
  }
}

module foundryHub 'modules/foundry/hub.bicep' = {
  name: 'deploy-${hubName}'
  scope: resourceGroup(rg.name)
  params: {
    hubName: hubName
    projectName: projName
    location: location
    tags: tags
  }
}


module secrets 'modules/keyvault/secrets.bicep' = {
  name: 'deploy-kv-secrets-${rgName}'
  scope: resourceGroup(rg.name)
  params: {
    keyVaultName: kv.outputs.keyVaultName
    accountName: foundryHub.outputs.hubName
    datalakeAccountName: storageAccountName
    llmAgentDeploymentName: llmAgentDeploymentName
    llmIndexing0DeploymentName: gpt5MiniIndexingDeploymentName
    llmIndexing1DeploymentName: gpt51AgentDeploymentName
    openAiApiVersion: openAiApiVersion
    postgresHost: cosmos.outputs.fqdn
    postgresUser: cosmos.outputs.administratorLogin
    postgresPassword: postgresAdminPassword
    postgresDbName: cosmos.outputs.databaseName
    postgresDataSchemaName: postgresDataSchemaName
    openAiNativeEndpoint: 'https://${foundryHub.outputs.hubName}.openai.azure.com/'
    foundryProjectEndpoint: foundryHub.outputs.projectEndpoint
    appInsightsConnectionString: appi.outputs.connectionString
  }
}

module kvRbac 'modules/keyvault/rbac.bicep' = if (createKeyVaultRbac && !empty(developerObjectId)) {
  name: 'deploy-kv-rbac-developer-${rgName}'
  scope: resourceGroup(rg.name)
  params: {
    keyVaultName: kv.outputs.keyVaultName
    developerObjectId: developerObjectId
  }
}

module foundryRbac 'modules/foundry/rbac.bicep' = if (createFoundryRbac && !empty(developerObjectId)) {
  name: 'deploy-foundry-rbac-developer-${rgName}'
  scope: resourceGroup(rg.name)
  params: {
    hubName: foundryHub.outputs.hubName
    developerObjectId: developerObjectId
  }
}

module costBudget 'modules/cost/budget.bicep' = if (costAlertEnabled) {
  name: 'deploy-${rgName}'
  scope: resourceGroup(rg.name)
  params: {
    budgetName: budgetName
    budgetAmount: costAlertBudgetAmount
    alertStepAmount: costAlertStepAmount
    contactEmails: costAlertEmails
    startDate: costAlertStartDate
  }
}

output resourceGroupName string = rg.name
output storageName string = storageAccountName
output storageAccountId string = stg.outputs.storageAccountId
output stgOpsName string = stgOpsName
output logWorkspaceId string = log.outputs.workspaceId
output appInsightsConnString string = appi.outputs.connectionString
output appServicePlanId string = createAppServicePlan ? asp!.outputs.planId : ''
output webAppName string = webAppNameOut
output webAppHostName string = webAppHostNameOut
output foundryEndpoint string = foundryHub.outputs.foundryEndpoint
output llmAgentDeploymentName string = llmAgentDeploymentName
output gpt5MiniIndexingDeploymentName string = gpt5MiniIndexingDeploymentName
output gpt51AgentDeploymentName string = gpt51AgentDeploymentName
output foundryHubName string = foundryHub.outputs.hubName
output foundryProjectName string = foundryHub.outputs.projectName
output foundryProjectEndpoint string = foundryHub.outputs.projectEndpoint
output postgresHost string = cosmos.outputs.fqdn
output postgresDatabaseName string = cosmos.outputs.databaseName
output postgresDataSchemaName string = postgresDataSchemaName
output acrLoginServer string = acr.outputs.acrLoginServer
output acrName string = acr.outputs.acrName
output funcOrchstName string = funcOrchstNameOut
output funcCompareName string = funcCompareNameOut
output funcValidateName string = funcValidateNameOut
output funcExtstrucName string = funcExtstrucNameOut
output functionApps object = functionApps
output costBudgetId string = costBudgetIdOut
output dataFactoryName string = createDataFactory ? adf!.outputs.factoryName : ''
output acsName string = createAcs ? acs!.outputs.acsName : ''
output logicAppName string = createLogicApp ? logicApp!.outputs.workflowName : ''
