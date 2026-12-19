@description('Name of the existing Data Factory.')
param factoryName string

@description('Name of the ADLS Gen2 storage account (gold container).')
param storageAccountName string

@description('Host of the Cosmos DB for PostgreSQL (Citus) cluster.')
param postgresHost string

@description('PostgreSQL administrator user.')
param postgresUser string = 'citus'

@description('PostgreSQL database.')
param postgresDatabase string = 'citus'

@secure()
@description('PostgreSQL administrator password.')
param postgresPassword string

resource factory 'Microsoft.DataFactory/factories@2018-06-01' existing = {
  name: factoryName
}

resource lsAdlsGold 'Microsoft.DataFactory/factories/linkedservices@2018-06-01' = {
  parent: factory
  name: 'LS_ADLS_Gold'
  properties: {
    type: 'AzureBlobFS'
    typeProperties: {
      url: 'https://${storageAccountName}.dfs.core.windows.net'
    }
  }
}

resource lsPostgreSql 'Microsoft.DataFactory/factories/linkedservices@2018-06-01' = {
  parent: factory
  name: 'LS_PostgreSQL'
  properties: {
    type: 'AzurePostgreSql'
    typeProperties: {
      connectionString: 'host=${postgresHost};port=5432;database=${postgresDatabase};uid=${postgresUser};encryptionMethod=1;validateServerCertificate=0'
      password: {
        type: 'SecureString'
        value: postgresPassword
      }
    }
  }
}

output lsAdlsGoldName string = lsAdlsGold.name
output lsPostgreSqlName string = lsPostgreSql.name
