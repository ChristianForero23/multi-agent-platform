targetScope = 'resourceGroup'

@description('Azure Communication Services resource name (letters and numbers only, 1-63 chars).')
param acsName string

@description('Azure region for all ACS resources. Use "global" (required by Communication and Email Services).')
param location string

@description('Resource tags to apply to ACS.')
param tags object

@description('Data location for ACS (e.g., "United States", "Europe"). Defaults to match region family.')
param dataLocation string = 'United States'

resource emailService 'Microsoft.Communication/emailServices@2023-04-01' = {
  name: '${acsName}-email'
  location: location
  tags: tags
  properties: {
    dataLocation: dataLocation
  }
}

// Azure-managed domain: free subdomain under azurecomm.net, no DNS verification required
resource emailDomain 'Microsoft.Communication/emailServices/domains@2023-04-01' = {
  parent: emailService
  name: 'AzureManagedDomain'
  location: location
  tags: tags
  properties: {
    domainManagement: 'AzureManaged'
    userEngagementTracking: 'Disabled'
  }
}

resource acs 'Microsoft.Communication/communicationServices@2023-04-01' = {
  name: acsName
  location: location
  tags: tags
  properties: {
    dataLocation: dataLocation
    linkedDomains: [emailDomain.id]
  }
}

output acsId string = acs.id
output acsName string = acs.name
output hostName string = acs.properties.hostName
output emailServiceId string = emailService.id
output senderDomain string = emailDomain.properties.mailFromSenderDomain
output senderAddress string = 'DoNotReply@${emailDomain.properties.mailFromSenderDomain}'
