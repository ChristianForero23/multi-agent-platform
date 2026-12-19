targetScope = 'resourceGroup'

@description('Logic App workflow name.')
param workflowName string

@description('Azure region for the workflow.')
param location string

@description('Resource tags to apply to the workflow.')
param tags object

@description('Enable or disable the workflow on deployment.')
param enabled bool = true

@description('Enable system-assigned managed identity for the workflow.')
param enableManagedIdentity bool = true

@description('Workflow definition (logic app schema). Default is a simple manual trigger + 200 OK response.')
param definition object = {
  '$schema': 'https://schema.management.azure.com/providers/Microsoft.Logic/schemas/2016-06-01/workflowdefinition.json#'
  contentVersion: '1.0.0.0'
  parameters: {}
  triggers: {
    manual: {
      type: 'Request'
      kind: 'Http'
      inputs: {
        schema: {
          type: 'object'
        }
      }
    }
  }
  actions: {
    Response: {
      type: 'Response'
      kind: 'Http'
      inputs: {
        statusCode: 200
        body: {
          message: 'Logic App deployed'
        }
      }
    }
  }
  outputs: {}
}

@description('Runtime parameter values (e.g. API connection references). Passed as workflow parameters.')
param workflowParameters object = {}

resource workflow 'Microsoft.Logic/workflows@2019-05-01' = {
  name: workflowName
  location: location
  tags: tags
  identity: enableManagedIdentity ? {
    type: 'SystemAssigned'
  } : null
  properties: {
    state: enabled ? 'Enabled' : 'Disabled'
    definition: definition
    parameters: workflowParameters
  }
}

output workflowId string = workflow.id
output workflowName string = workflow.name
output principalId string = (enableManagedIdentity && !empty(workflow.identity.principalId)) ? workflow.identity.principalId : ''
output triggerCallbackUrl string = listCallbackUrl('${workflow.id}/triggers/manual', '2019-05-01').value
