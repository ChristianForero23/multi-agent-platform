// =============================================================================
// MODULE: Application Insights (workspace-based)
// =============================================================================
// Application Insights is Azure's APM (Application Performance Monitoring)
// service. It monitors applications in real time: requests, exceptions,
// dependencies, response times, availability and usage.
//
// WORKSPACE-BASED vs CLASSIC:
//   - Classic (legacy): stores data in its own backend. No longer recommended.
//   - Workspace-based (modern): sends all data to a Log Analytics Workspace.
//     This unifies application logs with infrastructure logs in a single place,
//     allows cross-resource queries and is the model recommended by Microsoft.
//
// HOW IT CONNECTS TO THE APPS:
//   The app receives the 'connectionString' (or 'instrumentationKey' for legacy SDKs)
//   and configures it as an environment variable. The App Insights SDK in the app
//   uses that value to send telemetry automatically.
//
// DEPENDENCY: this module REQUIRES the Log Analytics Workspace to exist first.
//   In main.bicep, the 'appi' module receives the 'workspaceId' output of the 'log' module,
//   which creates an implicit dependency (Bicep guarantees the correct order).
//
// SCOPE: 'resourceGroup'
// =============================================================================

targetScope = 'resourceGroup'


// =============================================================================
// PARAMETERS
// =============================================================================

param appInsightsName string      // resource name, e.g.: appi-acme-aciac-poc-dev-001
param location string             // Azure region
param tags object                 // tags inherited from the parent deployment
param workspaceResourceId string  // ID of the Log Analytics Workspace (output of the log module)


// =============================================================================
// RESOURCES
// =============================================================================

// --- Application Insights (workspace-based) -----------------------------------
// kind: 'web' — type of application being monitored.
//   Common options: 'web', 'ios', 'phone', 'store', 'java', 'other'.
//   'web' is correct for web apps, REST APIs and Function Apps.
//
// Application_Type: same logic as 'kind', but in the resource properties.
//   Both settings must be consistent.
//
// WorkspaceResourceId: ID of the Log Analytics Workspace the telemetry is sent to.
//   Makes this App Insights "workspace-based".
resource appi 'Microsoft.Insights/components@2020-02-02' = {
  name: appInsightsName
  location: location
  kind: 'web'
  tags: tags
  properties: {
    Application_Type: 'web'
    WorkspaceResourceId: workspaceResourceId  // links to the Log Analytics Workspace
  }
}


// =============================================================================
// OUTPUTS
// =============================================================================
// These values are passed as App Settings to the Function App and Web App so
// the App Insights SDK knows where to send telemetry.
//
// connectionString: modern, recommended method (replaces instrumentationKey).
//   Contains the endpoint and key in a single string.
// instrumentationKey: legacy method, still supported but deprecated.
// =============================================================================

output connectionString string = appi.properties.ConnectionString
output instrumentationKey string = appi.properties.InstrumentationKey
output appInsightsId string = appi.id
