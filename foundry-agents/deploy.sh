#!/bin/bash
# =============================================================================
# Foundry — Woodgrove AQUAFLOW
# =============================================================================
# Creates the tools connection, the 3 specialist agents, the
# A2A connections, the A2A orchestrator and the direct orchestrator (without A2A)
# in the target project.
#
# It does not depend on any live "source" environment: the agents are created from the
# versioned definitions in agents/*.json (generated once with
# export_agents.py). The target can be in any subscription.
#
# Requires iac-mr-woodgrove and func-tools-woodgrove to have been deployed already
# (it needs the target Hub/Project and the function key of the target func-tools).
#
# Usage: ./deploy.sh <target_resource_group>
# =============================================================================
set -euo pipefail
export PYTHONUTF8=1
export PYTHONIOENCODING=utf-8

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TARGET_RG="${1:?Error: The target resource group is required as the first argument}"

SUBSCRIPTION_ID=$(az account show --query id -o tsv)

# Direct resolution of the Foundry Hub/Project in the target RG (does not depend on
# 00-base/.last_deployment_name, which is shared across RGs).
TARGET_HUB=$(az resource list -g "${TARGET_RG}" --resource-type Microsoft.CognitiveServices/accounts --query "[?starts_with(name,'hub-')].name | [0]" -o tsv)
TARGET_PROJECT=$(az resource list -g "${TARGET_RG}" --query "[?type=='Microsoft.CognitiveServices/accounts/projects'].name | [0]" -o tsv | awk -F/ '{print $NF}')

if [[ -z "${TARGET_HUB}" || -z "${TARGET_PROJECT}" ]]; then
  echo "ERROR: Could not resolve the Foundry Hub/Project in RG '${TARGET_RG}'."
  exit 1
fi

FUNC_TOOLS_NAME=$(az resource list -g "${TARGET_RG}" --resource-type Microsoft.Web/sites --query "[?ends_with(name,'-tools')].name | [0]" -o tsv)
if [[ -z "${FUNC_TOOLS_NAME}" ]]; then
  echo "ERROR: The '*-tools' Function App was not found in RG '${TARGET_RG}'."
  exit 1
fi
FUNC_TOOLS_HOST="${FUNC_TOOLS_NAME}.azurewebsites.net"

echo "→ Getting the function key of ${FUNC_TOOLS_NAME}..."
FUNCTION_KEY=$(az functionapp keys list --name "${FUNC_TOOLS_NAME}" --resource-group "${TARGET_RG}" --query "functionKeys.default" -o tsv 2>/dev/null || true)
if [[ -z "${FUNCTION_KEY}" ]]; then
  FUNCTION_KEY=$(az functionapp keys list --name "${FUNC_TOOLS_NAME}" --resource-group "${TARGET_RG}" --query "masterKey" -o tsv)
fi

echo "========================================"
echo " 06-foundry-agents"
echo "========================================"
echo " Subscription: ${SUBSCRIPTION_ID}"
echo " Target:        ${TARGET_HUB} / ${TARGET_PROJECT}"
echo " Func tools:    ${FUNC_TOOLS_HOST}"
echo "========================================"

# RBAC: Azure AI User for each agent's/the project's own identity.
# Foundry automatically creates a Service Principal ("...-AgentIdentity") for
# each agent and for the project itself. Without the "Azure AI User" role on the hub
# for those identities, Foundry cannot validate the a2a_preview connections
# when creating an agent that references them -- it discards them SILENTLY (the agent
# is created "fine", but without those tools). This was not automated anywhere
# (it was done manually, only for the orchestrator and morea, in the reference
# environment). Each time an agent is recreated a NEW AgentIdentity is generated,
# so this step always runs again -- and it MUST run on the specialists
# BEFORE creating the orchestrator, or its a2a_preview tools are lost.
HUB_ID=$(az cognitiveservices account show -g "${TARGET_RG}" -n "${TARGET_HUB}" --query id -o tsv)
AZURE_AI_USER_ROLE_ID="53ca6127-db72-4b80-b1b0-d745d6d5456d"

grant_agent_identity_role() {
  local sp_display_name="$1"
  local principal_id
  # The AgentIdentity is created together with the agent, but it takes a few seconds to
  # become queryable via Microsoft Graph (az ad sp list) -- retry before
  # giving up.
  for attempt in 1 2 3 4 5; do
    principal_id=$(az ad sp list --filter "displayName eq '${sp_display_name}'" --query "[0].id" -o tsv 2>/dev/null || true)
    [[ -n "${principal_id}" ]] && break
    sleep 5
  done
  if [[ -z "${principal_id}" ]]; then
    echo "  [WARN] Identity '${sp_display_name}' not found after several attempts, skipped"
    return
  fi
  local role_def="/subscriptions/${SUBSCRIPTION_ID}/providers/Microsoft.Authorization/roleDefinitions/${AZURE_AI_USER_ROLE_ID}"
  local assignment_name
  assignment_name=$(python -c "import uuid; print(uuid.uuid5(uuid.NAMESPACE_URL, '${HUB_ID}|${principal_id}|${AZURE_AI_USER_ROLE_ID}'))")
  local err
  if err=$(az rest --method put \
    --url "https://management.azure.com${HUB_ID}/providers/Microsoft.Authorization/roleAssignments/${assignment_name}?api-version=2022-04-01" \
    --body "{\"properties\":{\"roleDefinitionId\":\"${role_def}\",\"principalId\":\"${principal_id}\",\"principalType\":\"ServicePrincipal\"}}" \
    2>&1); then
    echo "  ✓ ${sp_display_name}"
  elif [[ "${err}" == *"RoleAssignmentExists"* ]]; then
    echo "  [INFO] ${sp_display_name} already had the role"
  else
    echo "  [ERROR] Could not grant the role to '${sp_display_name}':"
    echo "${err}" | sed 's/^/    /'
  fi
}

echo "[1/6] Tools connection (aquaflow_herramientas)..."
python "${SCRIPT_DIR}/01_create_tools_connection.py" \
  "${SUBSCRIPTION_ID}" "${TARGET_RG}" "${TARGET_HUB}" "${TARGET_PROJECT}" "${FUNCTION_KEY}"

echo "[2/6] Specialist agents (MOREA, DataLoggers, Interrupciones)..."
python "${SCRIPT_DIR}/02_create_specialist_agents.py" \
  "${SUBSCRIPTION_ID}" "${TARGET_RG}" "${TARGET_HUB}" "${TARGET_PROJECT}" "${FUNC_TOOLS_HOST}"

echo "[3/6] A2A connections (for the specialists)..."
python "${SCRIPT_DIR}/03_create_a2a_connections.py" \
  "${SUBSCRIPTION_ID}" "${TARGET_RG}" "${TARGET_HUB}" "${TARGET_PROJECT}"

echo "[4/6] RBAC for the specialists and the project..."
for agent_name in agente-dataloggers-aquaflow agente-morea-aquaflow agente-interrupciones-aquaflow; do
  grant_agent_identity_role "${TARGET_HUB}-${TARGET_PROJECT}-${agent_name}-AgentIdentity"
done
grant_agent_identity_role "${TARGET_HUB}/projects/${TARGET_PROJECT}"

echo "[5/6] Domain connections (aquaflow_morea / aquaflow_dataloggers / aquaflow_interrupciones)..."
python "${SCRIPT_DIR}/05_create_domain_connections.py" \
  "${SUBSCRIPTION_ID}" "${TARGET_RG}" "${TARGET_HUB}" "${TARGET_PROJECT}" "${FUNCTION_KEY}"

echo "[6/6] Orchestrator (orchestrator-aquaflow, direct tools without A2A)..."
python "${SCRIPT_DIR}/06_create_orchestrator_tools.py" \
  "${SUBSCRIPTION_ID}" "${TARGET_RG}" "${TARGET_HUB}" "${TARGET_PROJECT}" "${FUNC_TOOLS_HOST}"

echo "✓ Foundry agents created in ${TARGET_RG}"
