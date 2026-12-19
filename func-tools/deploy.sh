#!/bin/bash
# =============================================================================
# func-tools — Woodgrove AQUAFLOW
# =============================================================================
# Publishes the code of the tools Function App (used by the
# Foundry agents via OpenAPI) to the Function App already created by
# iac-mr-woodgrove. Uses zip deploy via 'az functionapp deploy' -- does not require
# Azure Functions Core Tools. It also configures DATA_FUNCTION_URL/KEY, which
# func-tools needs to call func-data internally -- without them, every
# tool fails with "tool_server_error" / "missing http(s) protocol" (this was not
# automated anywhere; it was discovered while testing -001 end to end).
#
# Resolves the names of the Function App and func-data directly from the
# target Resource Group -- it does not depend on any other repo at
# deployment time (beyond requiring func-data-woodgrove to have been run already).
#
# Usage:
#   ./deploy.sh <resource_group>
# =============================================================================
set -euo pipefail

RG="${1:?Error: The resource group is required as the first argument}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TMP_DIR="${SCRIPT_DIR}/.tmp_zip"
rm -rf "${TMP_DIR}"
mkdir -p "${TMP_DIR}"

APP_NAME=$(az resource list -g "${RG}" --resource-type Microsoft.Web/sites --query "[?ends_with(name,'-tools')].name | [0]" -o tsv)
if [[ -z "${APP_NAME}" ]]; then
  echo "ERROR: The '*-tools' Function App was not found in RG '${RG}'."
  echo "       Check that iac-mr-woodgrove has already been deployed there."
  exit 1
fi

DATA_APP_NAME=$(az resource list -g "${RG}" --resource-type Microsoft.Web/sites --query "[?ends_with(name,'-data')].name | [0]" -o tsv)
if [[ -z "${DATA_APP_NAME}" ]]; then
  echo "ERROR: The '*-data' Function App was not found in RG '${RG}'."
  echo "       Check that func-data-woodgrove has already been deployed there."
  exit 1
fi

echo "========================================"
echo " func-tools"
echo "========================================"
echo " RG:  ${RG}"
echo " App: ${APP_NAME}"
echo "========================================"

ZIP_PATH="${TMP_DIR}/func-tools.zip"
echo "→ Packaging ${SCRIPT_DIR}..."
WIN_SRC_DIR=$(cygpath -w "${SCRIPT_DIR}" 2>/dev/null || echo "${SCRIPT_DIR}")
WIN_ZIP_PATH=$(cygpath -w "${ZIP_PATH}" 2>/dev/null || echo "${ZIP_PATH}")
python -c "
import zipfile, os
src = r'${WIN_SRC_DIR}'
out = r'${WIN_ZIP_PATH}'
with zipfile.ZipFile(out, 'w', zipfile.ZIP_DEFLATED) as zf:
    for root, dirs, files in os.walk(src):
        dirs[:] = [d for d in dirs if d not in ('.venv', '__pycache__', '.git', 'tests', '.tmp_zip')]
        for f in files:
            full = os.path.join(root, f)
            rel = os.path.relpath(full, src)
            zf.write(full, rel)
"

echo "→ Publishing ${APP_NAME}..."
az functionapp deployment source config-zip --resource-group "${RG}" --name "${APP_NAME}" \
  --src "${WIN_ZIP_PATH}"

echo "→ Configuring DATA_FUNCTION_URL/KEY pointing to ${DATA_APP_NAME}..."
DATA_URL="https://${DATA_APP_NAME}.azurewebsites.net"
DATA_KEY=$(az functionapp keys list --name "${DATA_APP_NAME}" --resource-group "${RG}" --query "functionKeys.default" -o tsv 2>/dev/null || true)
if [[ -z "${DATA_KEY}" ]]; then
  DATA_KEY=$(az functionapp keys list --name "${DATA_APP_NAME}" --resource-group "${RG}" --query "masterKey" -o tsv)
fi
az functionapp config appsettings set --resource-group "${RG}" --name "${APP_NAME}" \
  --settings "DATA_FUNCTION_URL=${DATA_URL}" "DATA_FUNCTION_KEY=${DATA_KEY}" -o none

# 'config appsettings set' does not always restart the host in time for the
# already running process to pick up the new variables -- confirmed manually against
# -001 (without this restart, calls kept failing with "missing http(s)
# protocol" even though the app settings were already saved correctly).
echo "→ Restarting ${APP_NAME}..."
az functionapp restart --resource-group "${RG}" --name "${APP_NAME}"

rm -rf "${TMP_DIR}"
echo "✓ func-tools published"
