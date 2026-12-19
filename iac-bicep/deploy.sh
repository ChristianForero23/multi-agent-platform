#!/bin/bash
# =============================================================================
# CU03 — AQUAFLOW Multi-Agent Assistant — base IaC (pure infrastructure)
# =============================================================================
# Creates, at subscription level, the empty/shell resources: Resource Group,
# storage (Data Lake + Ops), Key Vault, Cosmos DB for PostgreSQL (cluster without
# schema), Data Factory (no objects), AI Foundry hub/project (no agents),
# App Service Plan + Web App (placeholder image), Function App plans/shells
# (no code), Container Registry, ACS, Logic App (placeholder definition),
# budget.
#
# The content of each component (ADF, Postgres, Functions, Web App, Foundry,
# Logic App) is deployed from its own repo, after this step.
#
# Usage:
#   ./deploy.sh                          # uses the environment set in params/dev.bicepparam
#   ./deploy.sh <resource_group_name>     # optional: deploys to a specific other environment
#
# Both the 'enumerador' (environment suffix, e.g. 001/005/009) and the Postgres
# administrator password live in params/dev.bicepparam -- edit that
# file to change environment or password; nothing needs to be passed on the
# command line. (In this environment, passing the password as a CLI argument
# appended an invisible \r\n (CRLF) at the end, which stored in Key Vault
# a password different from the real one and silently broke authentication against
# Postgres -- that is why it is no longer received that way.)
#
# If a Resource Group is passed as an argument, its <enumerador> overrides the
# one in params/dev.bicepparam for that run only (without touching the file).
#
# Prerequisites:
#   - Azure CLI installed and authenticated (az login)
#   - Bicep CLI installed/updated (az bicep upgrade)
#   - Correct subscription selected (az account set -s <subscription_id>)
# =============================================================================

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

LOCATION="eastus2"
# Same value as params/dev.bicepparam (postgresAdminPassword) -- repeated
# here, instead of reading it from the file, because the steps below need the
# variable to force the password on the real cluster and in Key Vault.
PG_ADMIN_PASSWORD='<REPLACE_SECRET>'

if [[ -n "${1:-}" ]]; then
  RG_NAME="$1"
  if [[ ! "$RG_NAME" =~ ^rg-woodgrove-aquaflow-poc-dev-[a-zA-Z0-9]+$ ]]; then
    echo "ERROR: '${RG_NAME}' does not have the expected format rg-woodgrove-aquaflow-poc-dev-<enumerador>." >&2
    exit 1
  fi
  ENUMERADOR="${RG_NAME##*-}"
else
  ENUMERADOR=$(sed -n "s/^param enumerador *= *'\([^']*\)'.*/\1/p" "${SCRIPT_DIR}/params/dev.bicepparam")
  RG_NAME="rg-woodgrove-aquaflow-poc-dev-${ENUMERADOR}"
fi
DEPLOYMENT_NAME="cu03-deploy-$(date +%Y%m%d-%H%M%S)"

echo "========================================"
echo " CU03 — IaC deployment (infrastructure)"
echo "========================================"
echo " Location:    ${LOCATION}"
echo " Deployment:  ${DEPLOYMENT_NAME}"
echo " Enumerator:  ${ENUMERADOR}"
echo " Target RG:   ${RG_NAME}"
echo "========================================"

az deployment sub create \
  --location "${LOCATION}" \
  --name "${DEPLOYMENT_NAME}" \
  --template-file "${SCRIPT_DIR}/src/main.bicep" \
  --parameters "${SCRIPT_DIR}/params/dev.bicepparam" \
  --parameters enumerador="${ENUMERADOR}"

echo ""
echo "[Outputs]"
az deployment sub show \
  --name "${DEPLOYMENT_NAME}" \
  --query properties.outputs \
  --output table

echo "${DEPLOYMENT_NAME}" > "${SCRIPT_DIR}/.last_deployment_name"

# ── Force the real password on the Postgres cluster ──────────────────────────
# Microsoft.DBforPostgreSQL/serverGroupsv2 does not always re-apply
# administratorLoginPassword via Bicep in an incremental deployment over an
# existing cluster (ARM cannot diff a secure string against the current
# value, and in practice the provider sometimes ignores it on updates). Without this
# step, the password stored in Key Vault may not match the cluster's real
# one -- forcing it here guarantees both always stay in sync,
# without depending on the ARM provider's behavior.
COSMOS_NAME=$(az resource list -g "${RG_NAME}" --resource-type Microsoft.DBforPostgreSQL/serverGroupsv2 --query "[0].name" -o tsv)
KV_NAME=$(az resource list -g "${RG_NAME}" --resource-type Microsoft.KeyVault/vaults --query "[0].name" -o tsv)
if [[ -n "${COSMOS_NAME}" ]]; then
  echo "→ Forcing the real password on cluster ${COSMOS_NAME}..."
  az cosmosdb postgres cluster update -g "${RG_NAME}" -n "${COSMOS_NAME}" \
    --administrator-login-password "${PG_ADMIN_PASSWORD}" -o none
  # The password change is asynchronous: the previous call returns before
  # the cluster finishes applying it (provisioningState stays "InProgress").
  # Without this wait, the following steps (postgres-woodgrove, func-data-woodgrove)
  # may connect with the old password and fail with "password
  # authentication failed".
  echo "  → Waiting for the cluster to finish applying the change..."
  for i in $(seq 1 30); do
    STATE=$(az cosmosdb postgres cluster show -g "${RG_NAME}" -n "${COSMOS_NAME}" --query provisioningState -o tsv)
    if [[ "${STATE}" == "Succeeded" ]]; then
      break
    fi
    sleep 10
  done
  if [[ "${STATE}" != "Succeeded" ]]; then
    echo "  ERROR: the cluster did not reach 'Succeeded' after waiting 5 minutes (current state: ${STATE})." >&2
    exit 1
  fi
  echo "  ✓ Cluster password synchronized"

  # Rewrite the secret directly via CLI with the same already-sanitized value
  # used above -- the Bicep Key Vault module is not reliable for
  # this (in practice it has been seen to store a value with an extra \r\n that
  # never matches the cluster's real password).
  if [[ -n "${KV_NAME}" ]]; then
    az keyvault secret set --vault-name "${KV_NAME}" --name postgres-password \
      --value "${PG_ADMIN_PASSWORD}" -o none
    # Mandatory check: read the freshly written secret and compare it
    # byte by byte against the sanitized password. If they do not match (for example,
    # because of a \r\n added somewhere in the CLI chain), the deploy must
    # fail loudly instead of silently leaving a corrupt secret.
    STORED_PASSWORD=$(az keyvault secret show --vault-name "${KV_NAME}" --name postgres-password --query value -o tsv)
    if [[ "${STORED_PASSWORD}" != "${PG_ADMIN_PASSWORD}" ]]; then
      echo "  ERROR: the postgres-password secret in ${KV_NAME} does not match the real password after writing it." >&2
      echo "  Expected (${#PG_ADMIN_PASSWORD} chars) vs stored (${#STORED_PASSWORD} chars)." >&2
      exit 1
    fi
    echo "  ✓ postgres-password secret in ${KV_NAME} verified; it matches the real password"
  fi
fi

echo ""
echo "========================================"
echo " Infrastructure deployed."
echo " Next: deploy adf-woodgrove, postgres-woodgrove, func-data-woodgrove, func-tools-woodgrove,"
echo " webapp-woodgrove, foundry-woodgrove, logicapp-woodgrove (each one resolves its"
echo " resources by Resource Group name and does not depend on this script)."
echo "========================================"
