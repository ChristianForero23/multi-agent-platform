#!/bin/bash
# =============================================================================
# Postgres — Woodgrove AQUAFLOW
# =============================================================================
# Creates the aquaflow_data schema and the 8 tables (4 staging + 4 target, empty)
# in the Cosmos DB for PostgreSQL cluster of the target Resource Group.
# Idempotent (CREATE SCHEMA/TABLE IF NOT EXISTS) -- running it several times does not
# duplicate or delete data.
#
# Resolves the Postgres host and password from the Resource Group's Key Vault
# -- they are not taken as arguments, to remove the risk of writing a
# password different from the cluster's real one.
#
# Usage:
#   ./deploy.sh <resource_group>
#
# Prerequisite: iac-mr-woodgrove already deployed in the target Resource Group.
# =============================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
RG="${1:?Error: The resource group is required as the first argument}"

KV_NAME=$(az resource list -g "${RG}" --resource-type Microsoft.KeyVault/vaults --query "[0].name" -o tsv)
if [[ -z "${KV_NAME}" ]]; then
  echo "ERROR: No Key Vault was found in RG '${RG}'. Deploy iac-mr-woodgrove first."
  exit 1
fi

POSTGRES_HOST=$(az keyvault secret show --vault-name "${KV_NAME}" --name postgres-host --query value -o tsv)
PG_PASSWORD=$(az keyvault secret show --vault-name "${KV_NAME}" --name postgres-password --query value -o tsv)
if [[ -z "${POSTGRES_HOST}" || -z "${PG_PASSWORD}" ]]; then
  echo "ERROR: Could not resolve postgres-host/postgres-password from Key Vault '${KV_NAME}'."
  exit 1
fi

CLUSTER_NAME=$(az resource list -g "${RG}" --resource-type Microsoft.DBforPostgreSQL/serverGroupsv2 --query "[0].name" -o tsv)
MY_IP=$(curl -s https://api.ipify.org)
if [[ -n "${MY_IP}" ]]; then
  echo "→ Ensuring a firewall rule for this machine's IP (${MY_IP})..."
  az cosmosdb postgres firewall-rule create -g "${RG}" --cluster-name "${CLUSTER_NAME}" \
    -n "deploy-client-ip" --start-ip-address "${MY_IP}" --end-ip-address "${MY_IP}" -o none
fi

echo "========================================"
echo " Postgres — schema and tables"
echo "========================================"
echo " Postgres host: ${POSTGRES_HOST}"
echo "========================================"

python "${SCRIPT_DIR}/create_schema.py" "${POSTGRES_HOST}" "${PG_PASSWORD}"

echo "✓ Schema and tables created"
