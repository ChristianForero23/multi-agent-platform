#!/bin/bash
# =============================================================================
# func-data — Woodgrove AQUAFLOW
# =============================================================================
# Publishes the code of the raw table-read Function App
# (dataloggers, morea_mediciones, morea_horarios, interrupciones) to the
# Function App already created by iac-mr-woodgrove. Uses zip deploy via
# 'az functionapp deploy' -- does not require Azure Functions Core Tools.
#
# Resolves the Function App name directly from the target Resource Group
# (looks it up by the -data suffix) -- it does not depend on any other repo at
# deployment time.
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

APP_NAME=$(az resource list -g "${RG}" --resource-type Microsoft.Web/sites --query "[?ends_with(name,'-data')].name | [0]" -o tsv)
if [[ -z "${APP_NAME}" ]]; then
  echo "ERROR: The '*-data' Function App was not found in RG '${RG}'."
  echo "       Check that iac-mr-woodgrove has already been deployed there."
  exit 1
fi

echo "========================================"
echo " func-data"
echo "========================================"
echo " RG:  ${RG}"
echo " App: ${APP_NAME}"
echo "========================================"

ZIP_PATH="${TMP_DIR}/func-data.zip"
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

rm -rf "${TMP_DIR}"
echo "✓ func-data published"
