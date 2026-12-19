// =============================================================================
// MODULE: App Service Plan (Linux)
// =============================================================================
// The App Service Plan is the underlying compute resource for App Service and
// Azure Functions on dedicated plans. It defines:
//   - How many VMs (workers) are used
//   - The size (CPU, RAM) of each VM
//   - The operating system (Windows or Linux)
//   - The billing model
//
// ANALOGY: if a Web App is a "process", the App Service Plan is the "server"
// where that process runs. Multiple apps can share the same plan
// (and the same cost), which is efficient for dev/poc.
//
// MOST COMMON SKUS:
//   F1  — Free tier. Limited (60 CPU min/day, no custom domain). Only for quick tests.
//   B1  — Basic. ~$13/month. Good for dev/poc without autoscale.
//   B2  — Larger Basic. ~$26/month.
//   S1  — Standard. ~$70/month. Adds autoscale, deployment slots, custom domains with SSL.
//   P1v3 — Premium v3. ~$138/month. Better performance, VNet integration. Recommended for prod.
//   Y1  — Consumption plan for Azure Functions (pay per execution, no fixed cost).
//
// LINUX vs WINDOWS:
//   kind: 'linux' + reserved: true → Linux (required for Python, Node, containers)
//   kind: 'app'   + reserved: false → Windows (required for .NET Framework, Classic ASP)
//
// SCOPE: 'resourceGroup'
// =============================================================================

targetScope = 'resourceGroup'


// =============================================================================
// PARAMETERS
// =============================================================================

param planName string    // plan name, e.g.: asp-acme-aciac-poc-dev-001
param location string
param tags object

@description('Plan SKU. Determines capacity and cost. E.g.: B1 (dev), P1v3 (prod).')
param skuName string = 'B1'  // Basic 1 core: enough for dev/poc


// =============================================================================
// RESOURCES
// =============================================================================

// --- App Service Plan (Linux) ------------------------------------------------
// kind: 'linux' — indicates a Linux plan.
//   IMPORTANT: for Linux plans, 'reserved' MUST be true.
//   This is not optional: without reserved: true the plan is created as Windows
//   even if kind: 'linux' is specified.
//
// sku.name: the compute tier. Only the name is specified here;
//   Azure infers the tier (Basic, Standard, etc.) from the SKU name.
resource asp 'Microsoft.Web/serverfarms@2023-12-01' = {
  name: planName
  location: location
  tags: tags
  kind: 'linux'
  sku: {
    name: skuName
  }
  properties: {
    reserved: true  // REQUIRED for Linux. Without it, the plan would be Windows.
  }
}


// =============================================================================
// OUTPUTS
// =============================================================================
// The plan ID is passed to the Web App and Function App modules so they
// can be "mounted" on this compute plan.
// =============================================================================

output planId string = asp.id
output planName string = asp.name
