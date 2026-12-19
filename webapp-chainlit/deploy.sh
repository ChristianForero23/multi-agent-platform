#!/usr/bin/env bash
#
# deploy.sh — Azure Web App containerizada (Chainlit)
# Builds the image in ACR, configures Managed Identity and publishes to the Web App.
# The component identity is read from deploy.conf.
#
# Resolves the Web App and ACR directly from the target Resource Group -- it does not
# depend on any other repo at deployment time.
#
# Uso:
#   bash deploy.sh <resource_group>              # build + deploy completo
#   bash deploy.sh <resource_group> --dry-run     # prints the commands without running them
#
# Prerequisite: iac-mr-woodgrove already deployed in the target Resource Group.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
RESOURCE_GROUP="${1:?Error: the resource group is required as the first argument}"
DRY_RUN=false
[[ "${2:-}" == "--dry-run" ]] && DRY_RUN=true

# ── Read component identity from deploy.conf ──────────────────────────
CONF_FILE="${SCRIPT_DIR}/deploy.conf"
if [[ ! -f "${CONF_FILE}" ]]; then
  echo "ERROR: deploy.conf not found in ${SCRIPT_DIR}"
  exit 1
fi
# shellcheck source=/dev/null
source <(tr -d '\r' < "${CONF_FILE}")

if [[ -z "${ROLE:-}" ]]; then
  echo "ERROR: deploy.conf debe definir ROLE."
  exit 1
fi
: "${IMAGE_PREFIX:=${ROLE}}"
: "${WEBSITES_PORT:=8000}"

if ! az account show &>/dev/null; then
  echo ""
  echo "ERROR: No active Azure session. Run: az login"
  exit 1
fi
SUBSCRIPTION_ID=$(az account show --query id -o tsv 2>/dev/null)

# ── Direct resolution of Web App and ACR in the target RG ─────────────────────
WEBAPP_NAME=$(az resource list --resource-group "${RESOURCE_GROUP}" --resource-type Microsoft.Web/sites --subscription "${SUBSCRIPTION_ID}" --query "[?starts_with(name,'app-')].name | [0]" -o tsv)
ACR_NAME=$(az resource list --resource-group "${RESOURCE_GROUP}" --resource-type Microsoft.ContainerRegistry/registries --subscription "${SUBSCRIPTION_ID}" --query "[0].name" -o tsv)

if [[ -z "${WEBAPP_NAME}" || -z "${ACR_NAME}" ]]; then
  echo "ERROR: Could not resolve the Web App or the ACR in RG '${RESOURCE_GROUP}'."
  echo "       Check that iac-mr-woodgrove has already been deployed there."
  exit 1
fi
IMAGE_NAME="${IMAGE_PREFIX}:$(date +%Y%m%d%H%M%S)"

echo "======================================================="
echo "  WebApp   : ${ROLE}"
echo "  App name : ${WEBAPP_NAME}"
echo "  ACR      : ${ACR_NAME}"
echo "  Image    : ${IMAGE_NAME}"
echo "  RG       : ${RESOURCE_GROUP}"
echo "  Subscription: $(az account show --query name -o tsv 2>/dev/null) (${SUBSCRIPTION_ID})"
echo "======================================================="
echo ""

cd "${SCRIPT_DIR}"

# ── App Settings desde deploy-appsettings.conf ───────────────────────────────
resolve_app_settings() {
  local settings_file="${SCRIPT_DIR}/deploy-appsettings.conf"
  if [[ ! -f "${settings_file}" ]]; then
    echo "[WARN] deploy-appsettings.conf not found — only WEBSITES_PORT will be configured"
    APP_SETTINGS=("WEBSITES_PORT=${WEBSITES_PORT}")
    return
  fi

  echo "→ Leyendo app settings desde deploy-appsettings.conf..."

  APP_SETTINGS=("WEBSITES_PORT=${WEBSITES_PORT}")
  while IFS= read -r line; do
    line="${line//$'\r'/}"
    [[ -z "${line}" || "${line}" == \#* ]] && continue

    local setting_name="${line%%=*}"
    local spec="${line#*=}"

    if [[ "${spec}" == iac:* ]]; then
      # Resolve from a resource in the RG (App Insights connection string, etc.)
      local iac_key="${spec#iac:}"
      local resolved
      case "${iac_key}" in
        appInsightsConnString)
          local appi_name
          appi_name=$(az resource list --resource-group "${RESOURCE_GROUP}" --resource-type microsoft.insights/components --subscription "${SUBSCRIPTION_ID}" --query "[0].name" -o tsv)
          resolved=$(az monitor app-insights component show --app "${appi_name}" --resource-group "${RESOURCE_GROUP}" --subscription "${SUBSCRIPTION_ID}" --query connectionString -o tsv 2>/dev/null || true)
          ;;
        keyVaultUri)
          # key_vault_service.py reads KEY_VAULT_URL -- it must ALWAYS be the KV of the
          # target RG. Resolving by name via 'env:' never works (nobody
          # defines that local environment variable); it left a stale value
          # orphaned from another environment without anyone noticing.
          local kv_name
          kv_name=$(az resource list --resource-group "${RESOURCE_GROUP}" --resource-type Microsoft.KeyVault/vaults --subscription "${SUBSCRIPTION_ID}" --query "[0].name" -o tsv)
          if [[ -n "${kv_name}" ]]; then
            resolved="https://${kv_name}.vault.azure.net/"
          fi
          ;;
        *)
          echo "  [WARN] Clave iac: desconocida '${iac_key}', omitido"
          ;;
      esac
      if [[ -z "${resolved:-}" ]]; then
        echo "  [WARN] Skipped ${setting_name}: could not resolve '${iac_key}'"
        continue
      fi
      APP_SETTINGS+=("${setting_name}=${resolved}")
    elif [[ "${spec}" == env:* ]]; then
      # Resolve from an environment variable (optional — skipped if not defined)
      local env_key="${spec#env:}"
      local env_val="${!env_key:-}"
      if [[ -z "${env_val}" ]]; then
        echo "  [WARN] Skipped ${setting_name}: environment variable '${env_key}' not defined"
        continue
      fi
      APP_SETTINGS+=("${setting_name}=${env_val}")
    else
      # Valor literal
      APP_SETTINGS+=("${setting_name}=${spec}")
    fi
  done < "${settings_file}"
}

# ── Image build in ACR ───────────────────────────────────────────────────
build_image() {
  echo "→ Building image in ACR: ${ACR_NAME}/${IMAGE_NAME}..."

  if $DRY_RUN; then
    echo "[dry-run] az acr build -t \"${IMAGE_NAME}\" -r \"${ACR_NAME}\" \"${SCRIPT_DIR}/src\""
    return
  fi

  set +o pipefail
  echo "  → Building image in ACR (logs suppressed to avoid encoding issues on Windows)..."
  PYTHONUTF8=1 az acr build \
    -t "${IMAGE_NAME}" \
    -r "${ACR_NAME}" \
    --subscription "${SUBSCRIPTION_ID}" \
    --no-logs \
    "${SCRIPT_DIR}/src"
  local exit_code=$?
  set -o pipefail

  if [[ ${exit_code} -ne 0 ]]; then
    echo "ERROR: az acr build failed with code ${exit_code}" >&2
    exit "${exit_code}"
  fi
  echo "  ✓ Imagen construida: ${ACR_NAME}.azurecr.io/${IMAGE_NAME}"
}

# ── Configurar Managed Identity + RBAC (AcrPull, Key Vault, Foundry) ─────────
# IMPORTANT: the Web App MSI can be regenerated (portal, CLI, resource
# re-creation) after the initial Bicep deployment, orphaning the role
# assignments Bicep created for the original principalId. This function
# re-grants ALL required roles to the CURRENT principalId on every run,
# so a plain `deploy.sh` repairs any drift without manual steps.
configure_identity() {
  echo "→ Ensuring Managed Identity and RBAC on the Web App..."

  if $DRY_RUN; then
    echo "[dry-run] az webapp identity assign + role assignments (AcrPull, KV Secrets User, Foundry User x2)"
    return
  fi

  az webapp identity assign \
    --name "${WEBAPP_NAME}" \
    --resource-group "${RESOURCE_GROUP}" \
    --subscription "${SUBSCRIPTION_ID}" \
    >/dev/null

  local principal_id
  principal_id=$(az webapp identity show \
    --name "${WEBAPP_NAME}" \
    --resource-group "${RESOURCE_GROUP}" \
    --subscription "${SUBSCRIPTION_ID}" \
    --query principalId -o tsv)
  echo "  Principal actual: ${principal_id}"

  local acr_id
  acr_id=$(az acr show \
    --name "${ACR_NAME}" \
    --subscription "${SUBSCRIPTION_ID}" \
    --query id -o tsv)

  local kv_id kv_name
  kv_name=$(az keyvault list --resource-group "${RESOURCE_GROUP}" --subscription "${SUBSCRIPTION_ID}" --query "[0].name" -o tsv)
  kv_id=$(az keyvault show --name "${kv_name}" --subscription "${SUBSCRIPTION_ID}" --query id -o tsv)

  local foundry_id foundry_account_name foundry_project_id
  foundry_account_name=$(az resource list --resource-group "${RESOURCE_GROUP}" --resource-type "Microsoft.CognitiveServices/accounts" --subscription "${SUBSCRIPTION_ID}" --query "[0].name" -o tsv)
  foundry_id=$(az resource show --resource-group "${RESOURCE_GROUP}" --resource-type "Microsoft.CognitiveServices/accounts" --name "${foundry_account_name}" --subscription "${SUBSCRIPTION_ID}" --query id -o tsv)
  foundry_project_id=$(az resource list --resource-group "${RESOURCE_GROUP}" --resource-type "Microsoft.CognitiveServices/accounts/projects" --subscription "${SUBSCRIPTION_ID}" --query "[0].id" -o tsv)

  # NOTE: 'az role assignment create' fails with (MissingSubscription) in this
  # az cli version (2.85.0), even at full resource group scope --
  # it is a bug in the command, not in the scope or permissions (confirmed: the
  # same role assignments via 'az deployment group create' with a
  # Microsoft.Authorization/roleAssignments resource in Bicep work fine). Workaround:
  # direct PUT to the ARM REST API, with a deterministic name via uuid5 so
  # it is idempotent, like Bicep's guid() pattern.
  grant_role() {
    local role_id="$1" scope="$2"
    local role_def="/subscriptions/${SUBSCRIPTION_ID}/providers/Microsoft.Authorization/roleDefinitions/${role_id}"
    local assignment_name
    assignment_name=$(python -c "import uuid; print(uuid.uuid5(uuid.NAMESPACE_URL, '${scope}|${principal_id}|${role_id}'))")
    local err
    if err=$(az rest --method put \
      --url "https://management.azure.com${scope}/providers/Microsoft.Authorization/roleAssignments/${assignment_name}?api-version=2022-04-01" \
      --body "{\"properties\":{\"roleDefinitionId\":\"${role_def}\",\"principalId\":\"${principal_id}\",\"principalType\":\"ServicePrincipal\"}}" \
      2>&1); then
      echo "  ✓ rol ${role_id} otorgado sobre $(basename "${scope}")"
    elif [[ "${err}" == *"RoleAssignmentExists"* ]]; then
      echo "  [INFO] rol ${role_id} already existed on $(basename "${scope}")"
    else
      echo "  [ERROR] Could not grant role ${role_id} on $(basename "${scope}"):"
      echo "${err}" | sed 's/^/    /'
      FAILED_ROLE_GRANTS=1
    fi
  }
  FAILED_ROLE_GRANTS=0

  grant_role "7f951dda-4ed3-4680-a7ca-43fe172d538d" "${acr_id}"             # AcrPull
  grant_role "4633458b-17de-408a-b874-0445c86b69e6" "${kv_id}"              # Key Vault Secrets User
  grant_role "53ca6127-db72-4b80-b1b0-d745d6d5456d" "${foundry_id}"          # Azure AI User / Foundry User
  grant_role "53ca6127-db72-4b80-b1b0-d745d6d5456d" "${foundry_project_id}"  # idem, scope proyecto

  if [[ "${FAILED_ROLE_GRANTS}" == "1" ]]; then
    echo "ERROR: uno o mas role assignments fallaron (ver detalle arriba). Abortando." >&2
    exit 1
  fi
  echo "  ✓ Managed Identity y RBAC verificados/reparados"
}

# ── Configure container on the Web App ─────────────────────────────────────────
configure_container() {
  echo "→ Configuring the Web App to use the image from ACR..."

  if $DRY_RUN; then
    echo "[dry-run] az webapp config container set + az webapp update (acrUseManagedIdentityCreds)"
    return
  fi

  az webapp config container set \
    --name "${WEBAPP_NAME}" \
    --resource-group "${RESOURCE_GROUP}" \
    --subscription "${SUBSCRIPTION_ID}" \
    --container-image-name "${ACR_NAME}.azurecr.io/${IMAGE_NAME}" \
    --container-registry-url "https://${ACR_NAME}.azurecr.io"

  az webapp update \
    --name "${WEBAPP_NAME}" \
    --resource-group "${RESOURCE_GROUP}" \
    --subscription "${SUBSCRIPTION_ID}" \
    --set siteConfig.acrUseManagedIdentityCreds=true \
    --output none

  echo "  ✓ Contenedor configurado"
}

# ── Aplicar App Settings ─────────────────────────────────────────────────────
push_app_settings() {
  echo "→ Aplicando app settings..."

  if $DRY_RUN; then
    echo "[dry-run] az webapp config appsettings set --settings \\"
    printf '    "%s" \\\n' "${APP_SETTINGS[@]}"
    return
  fi

  az webapp config appsettings set \
    --name "${WEBAPP_NAME}" \
    --resource-group "${RESOURCE_GROUP}" \
    --subscription "${SUBSCRIPTION_ID}" \
    --settings "${APP_SETTINGS[@]}" \
    >/dev/null

  echo "  ✓ ${#APP_SETTINGS[@]} app settings configurados"
}

# ── Reiniciar Web App ────────────────────────────────────────────────────────
restart_webapp() {
  echo "→ Reiniciando Web App..."

  if $DRY_RUN; then
    echo "[dry-run] az webapp restart"
    return
  fi

  az webapp restart \
    --name "${WEBAPP_NAME}" \
    --resource-group "${RESOURCE_GROUP}" \
    --subscription "${SUBSCRIPTION_ID}"

  echo "  ✓ Web App reiniciada"
}

# ── Load .env (source of env: vars in deploy-appsettings.conf) ─────────────
if [[ -f "${SCRIPT_DIR}/.env" ]]; then
  set -a
  # shellcheck source=/dev/null
  source <(grep -v '^[[:space:]]*#' "${SCRIPT_DIR}/.env" | grep -v '^[[:space:]]*$')
  set +a
fi

# ── Deploy ────────────────────────────────────────────────────────────────────
resolve_app_settings
build_image
configure_identity
configure_container
push_app_settings
restart_webapp

echo ""
echo "✓ ${ROLE} desplegado correctamente."
