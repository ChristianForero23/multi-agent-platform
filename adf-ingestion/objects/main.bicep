targetScope = 'resourceGroup'

@description('Name of the existing Data Factory (created by IAC_MR).')
param factoryName string

@description('Name of the existing ADLS Gen2 storage account.')
param storageAccountName string

@description('Host of the existing Cosmos DB for PostgreSQL cluster.')
param postgresHost string

@secure()
@description('PostgreSQL administrator password.')
param postgresPassword string

@description('Name of the existing alerts Logic App (created by IAC_MR).')
param logicAppName string

@description('Start date/time (UTC) of the schedule triggers.')
param triggersStartTime string

// The Logic App manual trigger URL, with SAS signature, resolved
// natively via listCallbackUrl() — it is never hardcoded in any script.
var logicAppTriggerResourceId = resourceId('Microsoft.Logic/workflows/triggers', logicAppName, 'manual')
#disable-next-line BCP318
var logicAppAlertUrl = listCallbackUrl(logicAppTriggerResourceId, '2019-05-01').value

module linkedServices 'modules/linkedservices.bicep' = {
  name: 'deploy-adf-linkedservices'
  params: {
    factoryName: factoryName
    storageAccountName: storageAccountName
    postgresHost: postgresHost
    postgresPassword: postgresPassword
  }
}

module datasets 'modules/datasets.bicep' = {
  name: 'deploy-adf-datasets'
  params: {
    factoryName: factoryName
    lsAdlsGoldName: linkedServices.outputs.lsAdlsGoldName
    lsPostgreSqlName: linkedServices.outputs.lsPostgreSqlName
  }
  dependsOn: [linkedServices]
}

module pipelines 'modules/pipelines.bicep' = {
  name: 'deploy-adf-pipelines'
  params: {
    factoryName: factoryName
    logicAppAlertUrl: logicAppAlertUrl
  }
  dependsOn: [datasets]
}

module triggers 'modules/triggers.bicep' = {
  name: 'deploy-adf-triggers'
  params: {
    factoryName: factoryName
    startTime: triggersStartTime
  }
  dependsOn: [pipelines]
}

output pipelineNames array = pipelines.outputs.pipelineNames
output triggerNames array = triggers.outputs.triggerNames
