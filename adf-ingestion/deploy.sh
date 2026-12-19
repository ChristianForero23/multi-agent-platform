#!/bin/bash
# =============================================================================
# ADF — Woodgrove AQUAFLOW
# =============================================================================
# Deploys, on a Resource Group already created by iac-mr-woodgrove:
#   1. RBAC: Storage Blob Data Contributor for the ADF MSI.
#   2. Objects: linked services, datasets, 4 pipelines, 4 triggers (daily
#      schedule at 05:00 UTC).
#
# Resolves all resources (ADF, storage, Logic App) and the Postgres password
# directly from the target Resource Group (Key Vault) -- it is not
# taken as an argument, to remove the risk of passing a password different from the
# one the cluster really has (this caused a real mismatch while testing -001: the
# Linked Service ended up with a password that did not match the cluster's).
#
# Usage:
#   ./deploy.sh <resource_group>
# =============================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
RG="${1:?Error: The resource group is required as the first argument}"

FACTORY_NAME=$(az resource list -g "${RG}" --resource-type Microsoft.DataFactory/factories --query "[0].name" -o tsv)
STORAGE_NAME=$(az resource list -g "${RG}" --resource-type Microsoft.Storage/storageAccounts --query "[?starts_with(name,'dls')].name | [0]" -o tsv)
KV_NAME=$(az resource list -g "${RG}" --resource-type Microsoft.KeyVault/vaults --query "[0].name" -o tsv)
LOGICAPP_NAME=$(az resource list -g "${RG}" --resource-type Microsoft.Logic/workflows --query "[?starts_with(name,'logic-')].name | [0]" -o tsv)

if [[ -z "${FACTORY_NAME}" || -z "${STORAGE_NAME}" || -z "${KV_NAME}" || -z "${LOGICAPP_NAME}" ]]; then
  echo "ERROR: Could not resolve the resources (ADF/storage/KV/LogicApp) in RG '${RG}'."
  echo "       Check that iac-mr-woodgrove has already been deployed in that RG."
  exit 1
fi

POSTGRES_HOST=$(az keyvault secret show --vault-name "${KV_NAME}" --name postgres-host --query value -o tsv)
PG_PASSWORD=$(az keyvault secret show --vault-name "${KV_NAME}" --name postgres-password --query value -o tsv)
if [[ -z "${POSTGRES_HOST}" || -z "${PG_PASSWORD}" ]]; then
  echo "ERROR: Could not resolve postgres-host/postgres-password from Key Vault '${KV_NAME}'."
  exit 1
fi

echo "========================================"
echo " [1/2] RBAC ADF -> Storage"
echo "========================================"
echo " RG:      ${RG}"
echo " Storage: ${STORAGE_NAME}"
echo " ADF:     ${FACTORY_NAME}"
echo "========================================"

az deployment group create \
  --resource-group "${RG}" \
  --template-file "${SCRIPT_DIR}/rbac/main.bicep" \
  --parameters storageAccountName="${STORAGE_NAME}" factoryName="${FACTORY_NAME}"
echo "✓ RBAC ADF -> Storage configured"

echo ""
echo "========================================"
echo " [2/2] ADF objects"
echo "========================================"

# If triggers from a previous run already exist, ARM does not allow updating them
# while enabled -- they are stopped first (no-op if they do not exist yet).
for t in tr_schedule_dataloggers tr_schedule_morea_mediciones tr_schedule_interrupciones tr_schedule_morea_horarios; do
  az datafactory trigger stop --factory-name "${FACTORY_NAME}" --resource-group "${RG}" --name "${t}" >/dev/null 2>&1 || true
done

TRIGGERS_START_TIME=$(date -u -d "tomorrow 05:00" +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || date -u -v+1d -v5H -v0M -v0S +%Y-%m-%dT%H:%M:%SZ)

az deployment group create \
  --resource-group "${RG}" \
  --template-file "${SCRIPT_DIR}/objects/main.bicep" \
  --parameters \
    factoryName="${FACTORY_NAME}" \
    storageAccountName="${STORAGE_NAME}" \
    postgresHost="${POSTGRES_HOST}" \
    postgresPassword="${PG_PASSWORD}" \
    logicAppName="${LOGICAPP_NAME}" \
    triggersStartTime="${TRIGGERS_START_TIME}"

echo "→ Starting triggers..."
for t in tr_schedule_dataloggers tr_schedule_morea_mediciones tr_schedule_interrupciones tr_schedule_morea_horarios; do
  az datafactory trigger start --factory-name "${FACTORY_NAME}" --resource-group "${RG}" --name "${t}" \
    && echo "  ✓ ${t} started" \
    || echo "  [WARN] Could not start ${t}"
done

echo "✓ ADF objects created and triggers active"
