// =============================================================================
// MODULE: Azure Container Registry (ACR)
// =============================================================================
// Azure Container Registry is Azure's private container image registry
// service. It stores and manages Docker images and OCI artifacts.
//
// ROLE IN THIS ARCHITECTURE:
//   The ACR is the source of truth for images for the Container App.
//   The typical flow is:
//     1. CI/CD (GitHub Actions, Azure DevOps) builds the image and pushes it to the ACR.
//     2. The Container App pulls the image from the ACR using Managed Identity.
//     3. No credentials (user/password) are needed: authorization is via the AcrPull role.
//
// CREDENTIAL-FREE AUTHENTICATION:
//   adminUserEnabled: false → disables the registry admin user.
//   Instead, access is controlled with Azure roles:
//     - AcrPull  : allows docker pull (the Container App needs it)
//     - AcrPush  : allows docker push (the CI/CD pipeline needs it)
//     - AcrDelete: allows deleting images
//   The AcrPull role is assigned in the containerapps/app.bicep module.
//
// AVAILABLE SKUS:
//   Basic   : for dev/poc. Limited storage (10 GB), no geo-replication.
//   Standard: for teams. 100 GB, webhooks, higher throughput.
//   Premium : for prod. Geo-replication, Private Endpoints, content trust.
//
// GLOBALLY UNIQUE NAME:
//   The name is part of the login server: <name>.azurecr.io
//   Alphanumeric only, 5-50 characters, no hyphens.
//
// SCOPE: 'resourceGroup'
// =============================================================================

targetScope = 'resourceGroup'


// =============================================================================
// PARAMETERS
// =============================================================================

param registryName string  // alphanumeric only, globally unique. E.g.: cracmeaciacpocdev001

param location string
param tags object

@description('Registry SKU. Basic for dev/poc, Standard for teams, Premium for prod.')
@allowed([
  'Basic'    // dev/poc: 10 GB storage, no geo-replication or private endpoints
  'Standard' // teams: 100 GB, webhooks, higher push/pull throughput
  'Premium'  // prod: geo-replication, private endpoints, content trust
])
param skuName string = 'Basic'


// =============================================================================
// RESOURCES
// =============================================================================

// --- Azure Container Registry -------------------------------------------------
// adminUserEnabled: false → security best practice.
//   The admin user is a single shared credential pair for the whole registry.
//   With Managed Identity + Azure roles (AcrPull, AcrPush) access is
//   per individual identity, auditable and without secrets to rotate.
//
// publicNetworkAccess: 'Enabled' → reachable from the internet.
//   For prod with the Premium SKU, consider 'Disabled' + Private Endpoint.
resource acr 'Microsoft.ContainerRegistry/registries@2023-07-01' = {
  name: registryName
  location: location
  tags: tags
  sku: {
    name: skuName
  }
  properties: {
    adminUserEnabled: false          // no admin user; authentication via Managed Identity + roles
    publicNetworkAccess: 'Enabled'   // public access (acceptable for dev/poc)
  }
}


// =============================================================================
// OUTPUTS
// =============================================================================
// loginServer: the registry endpoint, e.g.: cracmeaciacpocdev001.azurecr.io
//   Passed to the Container App so it knows where to pull from.
// acrName: needed in containerapps/app.bicep to create the 'existing' reference
//   and assign the AcrPull role.
// =============================================================================

output acrId string = acr.id
output acrLoginServer string = acr.properties.loginServer  // <name>.azurecr.io
output acrName string = acr.name
