#!/bin/bash
# =============================================================================
# Logic App — Woodgrove AQUAFLOW
# =============================================================================
# iac-mr-woodgrove leaves the Logic App with a placeholder definition (manual
# trigger + 200 OK). This step replaces it with the real one (sending email via
# ACS) and grants the required role on ACS to its Managed Identity.
#
# Usage: ./deploy.sh <resource_group>
# =============================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
RG="${1:?Error: The resource group is required as the first argument}"

LOGICAPP_NAME=$(az resource list -g "${RG}" --resource-type Microsoft.Logic/workflows --query "[?starts_with(name,'logic-')].name | [0]" -o tsv)
ACS_NAME=$(az resource list -g "${RG}" --resource-type Microsoft.Communication/communicationServices --query "[0].name" -o tsv)
LOCATION=$(az group show -n "${RG}" --query location -o tsv)

if [[ -z "${LOGICAPP_NAME}" || -z "${ACS_NAME}" ]]; then
  echo "ERROR: Could not resolve the Logic App or the ACS resource in RG '${RG}'."
  echo "       Check that the base IaC has already run successfully."
  exit 1
fi

# Preserve the tags already on the resource (a PUT with tags={} would delete them).
TAGS_JSON=$(az resource show -g "${RG}" --resource-type Microsoft.Logic/workflows --name "${LOGICAPP_NAME}" --query "tags" -o json)

echo "========================================"
echo " Logic App"
echo "========================================"
echo " RG:       ${RG}"
echo " LogicApp: ${LOGICAPP_NAME}"
echo " ACS:      ${ACS_NAME}"
echo "========================================"

az deployment group create \
  --resource-group "${RG}" \
  --template-file "${SCRIPT_DIR}/main.bicep" \
  --parameters \
    workflowName="${LOGICAPP_NAME}" \
    location="${LOCATION}" \
    tags="${TAGS_JSON}" \
    acsName="${ACS_NAME}" \
  --query "properties.provisioningState" -o tsv

echo "✓ Logic App with real definition deployed"
