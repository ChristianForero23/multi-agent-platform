// =============================================================================
// MODULE: Log Analytics Workspace
// =============================================================================
// Log Analytics is Azure's centralized observability service.
// It acts as the monitoring "brain": it receives logs and metrics from all
// the other services and stores them in tables that can be queried with KQL
// (Kusto Query Language).
//
// It is the BASE monitoring resource because:
//   - Application Insights (workspace-based) needs it as a backend.
//   - Azure Monitor, Defender for Cloud and Sentinel write here.
//   - It allows cross-service queries from a single place.
//
// DATA FLOW:
//   Service (App, Function, etc.)
//     --> sends logs/metrics
//     --> Log Analytics Workspace
//     --> queryable via KQL or dashboards (Azure Workbooks, Grafana, etc.)
//
// SCOPE: 'resourceGroup' — deployed inside the RG created in main.bicep
// =============================================================================

targetScope = 'resourceGroup'


// =============================================================================
// PARAMETROS
// PARAMETERS

param workspaceName string    // workspace name, e.g.: log-acme-aciac-poc-dev-001
param location string         // Azure region
param tags object             // tags inherited from the parent deployment

@description('Log retention days. Minimum 30, maximum 730. More days = higher cost.')
@minValue(30)
@maxValue(730)
param retentionInDays int = 30  // default value: 30 days (minimum and cheapest)


// =============================================================================
// RESOURCES
// =============================================================================

// --- Log Analytics Workspace --------------------------------------------------
// SKU 'PerGB2018': pay-as-you-go model (pay per GB ingested).
//   It is the modern, recommended SKU. Legacy SKUs (Free, Standard, Premium)
//   should no longer be used for new resources.
//
// retentionInDays: how many days logs are kept before being deleted
//   automatically. For PoC/dev, 30 days is enough.
//   For prod with compliance requirements, 90-365 days is usually required.
resource law 'Microsoft.OperationalInsights/workspaces@2023-09-01' = {
  name: workspaceName
  location: location
  tags: tags
  properties: {
    retentionInDays: retentionInDays
    sku: {
      name: 'PerGB2018'  // only SKU recommended for new workspaces
    }
  }
}


// =============================================================================
// OUTPUTS
// =============================================================================
// The workspace ID is passed to the Application Insights module to link them.
// Without this ID, App Insights cannot be "workspace-based".
// =============================================================================

output workspaceId string = law.id
output workspaceName string = law.name
