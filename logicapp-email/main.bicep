// =============================================================================
// 07-logicapp — Real content of the alerts Logic App (ACS Email)
// =============================================================================
// The base IaC (IAC_MR) creates the empty Logic App (placeholder: manual trigger +
// 200 OK). This step replaces that definition with the real one (sending email via
// ACS with Managed Identity) and grants the required role on ACS — it separates the
// "content" of the Logic App component from the bare infrastructure, just as
// 02-adf-objects does with ADF or 06-foundry-agents with Foundry.
// =============================================================================
targetScope = 'resourceGroup'

@description('Name of the existing Logic App (created by the base IaC).')
param workflowName string

@description('Azure region of the Logic App (must match the existing resource).')
param location string

@description('Resource tags.')
param tags object

@description('Name of the existing ACS resource.')
param acsName string

@description('Destination email for the alerts.')
param alertRecipient string = 'dev@example.com'

resource acs 'Microsoft.Communication/communicationServices@2023-04-01' existing = {
  name: acsName
}

resource emailDomain 'Microsoft.Communication/emailServices/domains@2023-04-01' existing = {
  name: '${acsName}-email/AzureManagedDomain'
}

var acsHostName = acs.properties.hostName
var acsSenderAddress = 'DoNotReply@${emailDomain.properties.mailFromSenderDomain}'

var logicAppDefinition = {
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
          properties: {
            pipelineName: { type: 'string' }
            runId: { type: 'string' }
            errorMessage: { type: 'string' }
            factoryName: { type: 'string' }
            startTime: { type: 'string' }
          }
        }
      }
    }
  }
  actions: {
    Enviar_alerta_ACS: {
      type: 'Http'
      runAfter: {}
      inputs: {
        method: 'POST'
        uri: 'https://${acsHostName}/emails:send?api-version=2023-03-31'
        headers: { 'Content-Type': 'application/json' }
        body: {
          senderAddress: acsSenderAddress
          recipients: { to: [{ address: alertRecipient }] }
          content: {
            subject: '[ALERT] ADF pipeline failed: @{triggerBody()?[\'pipelineName\']}'
            html: '<p>The pipeline <strong>@{triggerBody()?[\'pipelineName\']}</strong> in <strong>@{triggerBody()?[\'factoryName\']}</strong> has failed.</p><p><strong>Run ID:</strong> @{triggerBody()?[\'runId\']}<br><strong>Start:</strong> @{triggerBody()?[\'startTime\']}<br><strong>Error:</strong> @{triggerBody()?[\'errorMessage\']}</p>'
          }
        }
        authentication: {
          type: 'ManagedServiceIdentity'
          audience: 'https://communication.azure.com'
        }
      }
    }
  }
  outputs: {}
}

resource workflow 'Microsoft.Logic/workflows@2019-05-01' = {
  name: workflowName
  location: location
  tags: tags
  identity: {
    type: 'SystemAssigned'
  }
  properties: {
    state: 'Enabled'
    definition: logicAppDefinition
  }
}

// The principalId of a freshly created identity cannot be used directly in
// the "name" (guid()) of another resource in the same file (BCP120) — that is why the
// role assignment lives in a separate module (local copy; this repo is
// self-contained and does not depend on iac-mr-woodgrove at deployment time).
module acsRbac 'modules/acs-rbac.bicep' = {
  name: 'deploy-logicapp-acs-rbac'
  params: {
    acsName: acsName
    principalId: workflow.identity.principalId
  }
}

output workflowId string = workflow.id
output triggerCallbackUrl string = listCallbackUrl('${workflow.id}/triggers/manual', '2019-05-01').value
