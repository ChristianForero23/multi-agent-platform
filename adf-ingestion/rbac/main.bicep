targetScope = 'resourceGroup'

@description('Name of the existing storage account (Data Lake), created by IAC_MR.')
param storageAccountName string

@description('Name of the existing Data Factory, created by IAC_MR.')
param factoryName string

@description('Storage Blob Data Contributor role definition id.')
var storageBlobDataContributorRoleId = 'ba92f5b4-2d11-453d-a403-e96b0029c9fe'

resource storageAccount 'Microsoft.Storage/storageAccounts@2023-01-01' existing = {
  name: storageAccountName
}

resource adf 'Microsoft.DataFactory/factories@2018-06-01' existing = {
  name: factoryName
}

resource adfStorageRbac 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(storageAccount.id, adf.id, storageBlobDataContributorRoleId)
  scope: storageAccount
  properties: {
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', storageBlobDataContributorRoleId)
    principalId: adf.identity.principalId
    principalType: 'ServicePrincipal'
  }
}

output roleAssignmentId string = adfStorageRbac.id
