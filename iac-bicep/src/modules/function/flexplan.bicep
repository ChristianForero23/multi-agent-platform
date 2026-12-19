// =============================================================================
// MODULE: Azure Functions Flex Consumption Plan (FC1)
// =============================================================================
// The Flex Consumption Plan (FC1) is an Azure Functions pricing plan
// that combines features of the Consumption and Premium plans:
//   - Flexible billing: pay only per execution (like Consumption)
//   - More control: configurable memory per instance + scale
//   - Better performance: runs without an initial cold start
//
// DIFFERENCES vs Consumption (Y1):
//   - Y1 Consumption: non-configurable plan, pure serverless, no minimum cost
//   - FC1 Flex: configurable memory, guaranteed scale, minimum cost (~$0.25 USD/day)
//
// RESOURCES CREATED BY THIS MODULE:
//   1. App Service Plan with SKU FC1 (Flex Consumption)
//
// SCOPE: 'resourceGroup'
// =============================================================================

targetScope = 'resourceGroup'


// =============================================================================
// PARAMETERS
// =============================================================================

param planName string
param location string
param tags object


// =============================================================================
// RESOURCES
// =============================================================================

// --- Flex Consumption Plan (FC1) ------------------------------------------
// SKU: FC1 — Flex Consumption 1 (the only one available for Flex Consumption)
// kind: 'functionapp' — indicates a plan for Functions (not App Service)
// reserved: true — required for Linux. Without it, the plan is configured as Windows.
resource flexPlan 'Microsoft.Web/serverfarms@2023-12-01' = {
  name: planName
  location: location
  tags: tags
  sku: {
    name: 'FC1'
    tier: 'FlexConsumption'
  }
  kind: 'functionapp'
  properties: {
    reserved: true  // REQUIRED for Linux. Without it, the plan would be Windows.
  }
}


// =============================================================================
// OUTPUTS
// =============================================================================

output planId string = flexPlan.id
output planName string = flexPlan.name
