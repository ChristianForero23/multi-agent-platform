# =============================================================================
# CU03 - AQUAFLOW - Connect a specialist agent to the orchestrator via A2A
# =============================================================================
# Enables the inbound A2A protocol on a specialist agent (e.g. MOREA),
# creates an A2A connection in the Foundry project, and gets the current definition
# of the orchestrator agent so the A2A tool can be added to it in a new version.
#
# Usage:
#   .\connect_agente_a2a.ps1 -TargetAgent agente-morea-aquaflow -ConnectionName conn-a2a-morea
#
# References:
#   https://learn.microsoft.com/en-us/azure/foundry/agents/how-to/enable-agent-to-agent-endpoint
#   https://learn.microsoft.com/en-us/azure/foundry/agents/how-to/tools/agent-to-agent
# =============================================================================

param(
    [Parameter(Mandatory = $true)]
    [string]$TargetAgent,

    [Parameter(Mandatory = $true)]
    [string]$ConnectionName,

    [string]$CallerAgent = "orchestrator-aquaflow",

    [string]$AgentCardDescription = "",
    [string]$SkillId = "",
    [string]$SkillName = "",
    [string]$SkillDescription = "",

    # Text appended to the orchestrator's instructions to tell it
    # when it should use the A2A tool towards this sub-agent.
    [string]$RoutingInstructions = "",

    # If set, creates a new version of the caller agent (orchestrator)
    # adding the a2a_preview tool pointing to the connection created in Step 2.
    [switch]$CreateCallerVersion
)

$ErrorActionPreference = "Stop"

# --- Environment configuration (CU03 dev-003) -------------------------------
$SubscriptionId = "00000000-0000-0000-0000-000000000005"
$ResourceGroup  = "rg-woodgrove-aquaflow-poc-dev-003"
$FoundryAccount = "hub-woodgrove-aquaflow-poc-dev-003"
$ProjectName    = "proj-woodgrove-aquaflow-poc-dev-003"
$BaseUrl        = "https://$FoundryAccount.cognitiveservices.azure.com/api/projects/$ProjectName"

Write-Host "========================================"
Write-Host " CU03 - Connect agent via A2A"
Write-Host "========================================"
Write-Host " Target agent (sub-agent)    : $TargetAgent"
Write-Host " Caller agent (orchestrator) : $CallerAgent"
Write-Host " A2A connection              : $ConnectionName"
Write-Host "========================================"

# --- Step 1: enable inbound A2A on the target agent -------------------------
Write-Host "`n[1/3] Enabling inbound A2A on '$TargetAgent'..."

$tokenAI = az account get-access-token --resource https://ai.azure.com --query accessToken -o tsv
$headersAI = @{
    Authorization  = "Bearer $tokenAI"
    "Content-Type" = "application/json; charset=utf-8"
}

# Helper: converts an object to JSON and encodes it as UTF-8 (required by the
# Foundry API so that accented characters are not corrupted).
function ConvertTo-Utf8JsonBytes {
    param($Object, $Depth = 20)
    $json = $Object | ConvertTo-Json -Depth $Depth
    return [System.Text.Encoding]::UTF8.GetBytes($json)
}

$agentCard = @{
    description = $AgentCardDescription
    version     = "1.0"
    skills      = @(
        @{
            id          = $SkillId
            name        = $SkillName
            description = $SkillDescription
        }
    )
}

$enableA2ABody = ConvertTo-Utf8JsonBytes @{
    agent_card     = $agentCard
    agent_endpoint = @{ protocols = @("responses", "a2a") }
} -Depth 6

$patchUri = "$BaseUrl/agents/$TargetAgent`?api-version=v1"
$patchResult = Invoke-RestMethod -Method Patch -Uri $patchUri -Headers $headersAI -Body $enableA2ABody
Write-Host "OK. agent_endpoint.protocols = $($patchResult.agent_endpoint.protocols -join ', ')"

# --- Step 2: create the A2A connection in the project -----------------------
Write-Host "`n[2/3] Creating A2A connection '$ConnectionName' -> '$TargetAgent'..."

$tokenARM = az account get-access-token --scope https://management.azure.com/.default --query accessToken -o tsv
$headersARM = @{
    Authorization  = "Bearer $tokenARM"
    "Content-Type" = "application/json; charset=utf-8"
}

$targetA2AUrl = "$BaseUrl/agents/$TargetAgent/endpoint/protocols/a2a"

$connectionBody = ConvertTo-Utf8JsonBytes @{
    properties = @{
        authType    = "AgenticIdentityToken"
        category    = "RemoteA2A"
        target      = $targetA2AUrl
        audience    = "https://ai.azure.com"
        Credentials = @{}
        metadata    = @{ AgentCardPath = "/agentCard/v1.0" }
    }
} -Depth 6

$connectionUri = "https://management.azure.com/subscriptions/$SubscriptionId/resourceGroups/$ResourceGroup/providers/Microsoft.CognitiveServices/accounts/$FoundryAccount/projects/$ProjectName/connections/$ConnectionName`?api-version=2025-04-01-preview"

$connectionResult = Invoke-RestMethod -Method Put -Uri $connectionUri -Headers $headersARM -Body $connectionBody
$connectionId = $connectionResult.id
Write-Host "OK. Connection ID: $connectionId"

# --- Step 3: get the current definition of the orchestrator agent ----------
Write-Host "`n[3/3] Getting the current definition of '$CallerAgent'..."

$orchestratorUri = "$BaseUrl/agents/$CallerAgent`?api-version=v1"
$orchestrator = Invoke-RestMethod -Method Get -Uri $orchestratorUri -Headers $headersAI

$outFile = Join-Path $PSScriptRoot "_orchestrator_current.json"
$orchestrator | ConvertTo-Json -Depth 20 | Out-File -FilePath $outFile -Encoding utf8

Write-Host "OK. Current definition saved to: $outFile"
Write-Host "`n========================================"
Write-Host " Result"
Write-Host "========================================"
Write-Host " Connection ID (use as project_connection_id of the a2a_preview tool):"
Write-Host "   $connectionId"
Write-Host "========================================"

# --- Step 4 (optional): create a new version of the caller agent -----------
if ($CreateCallerVersion) {
    Write-Host "`n[4/4] Creating a new version of '$CallerAgent' with the a2a_preview tool..."

    $currentDef = $orchestrator.versions.latest.definition

    $newInstructions = $currentDef.instructions
    if ($RoutingInstructions) {
        $newInstructions = "$newInstructions`n`n$RoutingInstructions"
    }

    $existingTools = @()
    if ($currentDef.tools) {
        $existingTools = @($currentDef.tools)
    }

    $a2aTool = @{
        type                  = "a2a_preview"
        project_connection_id = $connectionId
    }

    $newTools = $existingTools + @($a2aTool)

    $newDefinition = @{
        kind         = "prompt"
        model        = $currentDef.model
        instructions = $newInstructions
        tools        = $newTools
    }
    if ($currentDef.reasoning) {
        $newDefinition.reasoning = @{ effort = $currentDef.reasoning.effort }
    }

    $newVersionBody = ConvertTo-Utf8JsonBytes @{
        definition = $newDefinition
    } -Depth 20

    $versionsUri = "$BaseUrl/agents/$CallerAgent/versions`?api-version=v1"
    $newVersion = Invoke-RestMethod -Method Post -Uri $versionsUri -Headers $headersAI -Body $newVersionBody

    Write-Host "OK. New version created: $($newVersion.name):$($newVersion.version) (status: $($newVersion.status))"
    Write-Host "`nNext step: update AGENT_VERSION=$($newVersion.version) in .env and in the"
    Write-Host "App Service, and restart the app."
}
