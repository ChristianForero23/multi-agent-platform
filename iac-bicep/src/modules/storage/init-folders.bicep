// =============================================================================
// MODULE: Initialization of ingestion folders (ADLS Gen2)
// =============================================================================
// The bronze/gold containers are empty when created -- ADLS Gen2 only
// creates the folder hierarchy when the first blob is uploaded to that path.
// This module pre-creates the (empty) ingestion folders using a
// deploymentScript, so the storage account has the expected structure
// from the first deployment, without depending on the first manual upload.
//
// Uses the account key (not data RBAC) to avoid failures caused by the
// propagation delay of a freshly created role assignment.
// =============================================================================
targetScope = 'resourceGroup'

param storageAccountName string
param location string
param tags object

@description('Relative paths to create inside each container listed in targetContainers.')
param ingestPaths array = [
  'ingest/dataloggers'
  'ingest/morea-mediciones'
  'ingest/morea-horarios'
  'ingest/interrupciones'
]

@description('Containers where the ingestPaths paths are created.')
param targetContainers array = ['bronze', 'gold']

resource sa 'Microsoft.Storage/storageAccounts@2023-05-01' existing = {
  name: storageAccountName
}

resource initFolders 'Microsoft.Resources/deploymentScripts@2023-08-01' = {
  name: 'init-ingest-folders'
  location: location
  tags: tags
  kind: 'AzureCLI'
  properties: {
    azCliVersion: '2.60.0'
    retentionInterval: 'PT1H'
    timeout: 'PT10M'
    cleanupPreference: 'OnSuccess'
    environmentVariables: [
      { name: 'STORAGE_ACCOUNT', value: storageAccountName }
      { name: 'STORAGE_KEY', secureValue: sa.listKeys().keys[0].value }
      { name: 'CONTAINERS', value: join(targetContainers, ' ') }
      { name: 'PATHS', value: join(ingestPaths, ' ') }
    ]
    scriptContent: '''
      set -e
      for fs in $CONTAINERS; do
        for dir in $PATHS; do
          az storage fs directory create --file-system "$fs" --name "$dir" \
            --account-name "$STORAGE_ACCOUNT" --account-key "$STORAGE_KEY" --output none
        done
      done
    '''
  }
}
