// =============================================================================
// MODULE: Storage Account + Blob Container
// =============================================================================
// This module creates an Azure storage account. It supports two modes:
//
//   isHnsEnabled = true  → ADLS Gen2 (Azure Data Lake Storage Generation 2)
//     Enables Hierarchical Namespace: real directories and subdirectories.
//     Ideal for Data Lake, Big Data, Analytics and ML pipelines.
//     LIMITATION: AI Foundry Hub CANNOT use storage with HNS enabled.
//
//   isHnsEnabled = false → classic Blob Storage
//     Standard object storage. Required by AI Foundry Hub
//     to store experiment artifacts (datasets, models, outputs).
//
// RESOURCES CREATED:
//   1. Storage Account    — the main storage account
//   2. Blob Service       — the blob service inside the account (always "default")
//   3. Container          — logical data container (equivalent to a "bucket")
//
// SCOPE: 'resourceGroup'
//   This module is deployed inside an existing Resource Group.
//   The RG is created in main.bicep before this module is called.
// =============================================================================

targetScope = 'resourceGroup'


// =============================================================================
// PARAMETERS
// =============================================================================
// These parameters are injected by main.bicep when invoking the module.
// The module knows nothing about the environment or project: it only receives values and creates resources.
// This makes it fully reusable in any project.
// =============================================================================

param storageAccountName string  // Account name, e.g.: stsbsagnrmpocdev001
param location string            // Region where it is created, e.g.: eastus2
param tags object                // Tags inherited from the parent deployment

@description('List of containers to create. Each item has name and publicAccess (None | Blob | Container).')
param containers array  // E.g.: [{name: \'landing\', publicAccess: \'None\'}, {name: \'public\', publicAccess: \'Blob\'}]

@description('Enables ADLS Gen2 (Hierarchical Namespace). true = Data Lake. false = classic Blob Storage (required by AI Foundry Hub).')
param isHnsEnabled bool = true   // true for Data Lake; false for AI Foundry Hub storage

@description('Allows anonymous public access at account level. Must be true if any container uses publicAccess Blob or Container.')
param allowBlobPublicAccess bool = false  // false by default (secure). true only if there are public containers.

@description('Enables Change Feed on the Blob Service. Required for blob trigger with Event Grid on HNS (ADLS Gen2) accounts. Without it, Event Grid does not detect new blobs in containers with Hierarchical Namespace enabled.')
param enableChangeFeed bool = false


// =============================================================================
// RESOURCES
// =============================================================================

// --- Storage Account ----------------------------------------------------------
// 'StorageV2' is the modern kind that supports all Azure Storage features:
//   Blobs, Files, Queues, Tables and ADLS Gen2.
//
// Key security properties configured:
//   isHnsEnabled          : true  → enables ADLS Gen2 (Hierarchical Namespace)
//                                   WITHOUT it, it is a classic Blob Storage.
//   minimumTlsVersion     : TLS1_2 → only accepts connections with TLS 1.2+ encryption
//                                    rejects TLS 1.0 and 1.1 (vulnerable).
//   allowBlobPublicAccess : false → no container can be public even if
//                                   configured individually. Secure by default.
//
// SKU 'Standard_LRS' (Locally Redundant Storage):
//   Keeps 3 copies of the data within the same datacenter zone.
//   It is the lowest-cost option. For critical production, ZRS or GRS would be used.
resource sa 'Microsoft.Storage/storageAccounts@2023-05-01' = {
  name: storageAccountName
  location: location
  tags: tags
  sku: {
    name: 'Standard_LRS'
  }
  kind: 'StorageV2'
  properties: {
    isHnsEnabled: isHnsEnabled   // true = ADLS Gen2 (Data Lake) | false = classic Blob Storage
    minimumTlsVersion: 'TLS1_2' // only TLS 1.2 or higher (security best practice)
    allowBlobPublicAccess: allowBlobPublicAccess  // true if there are containers with public access
  }
}

// --- Blob Service -------------------------------------------------------------
// The Blob Service is the object storage service inside the Storage Account.
// It is always named "default" — the only valid name in Azure.
//
// changeFeed: records an ordered, durable log of all blob changes.
//   Event Grid needs this feed to detect new blobs in HNS (ADLS Gen2) accounts.
//   Without Change Feed enabled, the blob trigger with source=EventGrid does not fire
//   on Storage Accounts with Hierarchical Namespace (isHnsEnabled=true).
resource blobService 'Microsoft.Storage/storageAccounts/blobServices@2023-05-01' = {
  parent: sa
  name: 'default'
  properties: {
    changeFeed: {
      enabled: enableChangeFeed
    }
  }
}

// --- Blob Containers ----------------------------------------------------------
// All containers defined in the 'containers' parameter are created using
// a for loop. Each container can have its own public access level:
//   'None'      → private (authenticated access only)
//   'Blob'      → anonymous read of blobs (not of the container listing)
//   'Container' → anonymous read of blobs and container listing
resource blobContainers 'Microsoft.Storage/storageAccounts/blobServices/containers@2023-05-01' = [for c in containers: {
  parent: blobService
  name: c.name
  properties: {
    publicAccess: c.publicAccess  // 'None' | 'Blob' | 'Container'
  }
}]


// =============================================================================
// OUTPUTS
// =============================================================================
// The Storage Account ID is exposed so main.bicep can propagate it
// as an output of the full deployment or pass it to other modules that need it
// (e.g.: a permissions module that assigns roles on this storage account).
// =============================================================================

output storageAccountId string = sa.id
