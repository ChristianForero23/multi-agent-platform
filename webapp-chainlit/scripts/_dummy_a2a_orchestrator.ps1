$ErrorActionPreference = "Stop"

$tokenAI = az account get-access-token --resource https://ai.azure.com --query accessToken -o tsv
$headersAI = @{ Authorization = "Bearer $tokenAI"; "Content-Type" = "application/json; charset=utf-8" }
$BaseUrl = "https://hub-woodgrove-aquaflow-poc-dev-003.cognitiveservices.azure.com/api/projects/proj-woodgrove-aquaflow-poc-dev-003"

$connectionId = "/subscriptions/00000000-0000-0000-0000-000000000005/resourceGroups/rg-woodgrove-aquaflow-poc-dev-003/providers/Microsoft.CognitiveServices/accounts/hub-woodgrove-aquaflow-poc-dev-003/projects/proj-woodgrove-aquaflow-poc-dev-003/connections/conn-a2a-morea"

$orchInstructions = @'
You are AGENT A (dummy A2A test orchestrator).

MANDATORY RULE: for ANY message you receive from the user, you MUST ALWAYS:
1. Use the available A2A tool to send the user's message to AGENT B.
2. Wait for AGENT B's response.
3. Reply to the user EXACTLY in this format (nothing else):

"AGENT A called AGENT B. Response received: <agent_b_text_response>"

Do not reply anything to the user without first calling the A2A tool.
This applies even to greetings or simple messages such as "hello".
'@

$orchDef = @{
    kind = "prompt"
    model = "o4-mini"
    instructions = $orchInstructions
    tools = @(
        @{ type = "a2a_preview"; project_connection_id = $connectionId }
    )
}
$json = @{ definition = $orchDef } | ConvertTo-Json -Depth 10
$bodyBytes = [System.Text.Encoding]::UTF8.GetBytes($json)

$orchVersion = Invoke-RestMethod -Method Post -Uri "$BaseUrl/agents/orchestrator-aquaflow/versions?api-version=v1" -Headers $headersAI -Body $bodyBytes
Write-Host "OK. Dummy orchestrator (o4-mini) -> $($orchVersion.name):$($orchVersion.version)"
