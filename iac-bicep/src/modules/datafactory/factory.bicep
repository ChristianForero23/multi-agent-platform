targetScope = 'resourceGroup'

@description('Data Factory name. Must be globally unique within the tenant.')
param factoryName string

@description('Azure region for the factory.')
param location string

@description('Resource tags to apply to the factory.')
param tags object

@description('Enable system-assigned managed identity on the factory.')
param enableManagedIdentity bool = true

resource adf 'Microsoft.DataFactory/factories@2018-06-01' = {
  name: factoryName
  location: location
  tags: tags
  identity: enableManagedIdentity ? {
    type: 'SystemAssigned'
  } : null
  properties: {
    publicNetworkAccess: 'Enabled'
  }
}

output factoryId string = adf.id
output factoryName string = adf.name
output principalId string = enableManagedIdentity && !empty(adf.identity.principalId) ? adf.identity.principalId : ''
