#!/usr/bin/env python3
"""
Creates (or updates) a CustomKeys project connection in Azure AI Foundry
so the agent can call FunctionAgentToolsCu01 with function key
authentication (x-functions-key header).

The connection is created at the HUB level (ML workspace) via the ARM API and can
then be referenced from the Foundry project.

Usage:
    python scripts/create_foundry_connection.py

Required environment variables (or in src/.env):
    PROJECT_ENDPOINT   - https://<hub>.cognitiveservices.azure.com/api/projects/<proj>
    AGENT_TOOLS_BASE_URL - https://func-woodgrove-nwsrag-poc-dev-01-retriever.azurewebsites.net

Output:
    Prints CONNECTION_ID=<arm-resource-id> to copy into AGENT_TOOLS_CONNECTION_ID in .env
"""

import json
import os
import re
import sys
from pathlib import Path

# ---------------------------------------------------------------------------
# Load .env
# ---------------------------------------------------------------------------
_SCRIPT_DIR = Path(__file__).parent
_ENV_FILE = _SCRIPT_DIR.parent / "src" / ".env"

def _load_env_file(path: Path) -> None:
    if not path.exists():
        return
    for line in path.read_text(encoding="utf-8").splitlines():
        line = line.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        key, _, value = line.partition("=")
        key = key.strip()
        value = value.strip().strip('"').strip("'")
        if key and key not in os.environ:
            os.environ[key] = value

_load_env_file(_ENV_FILE)

# ---------------------------------------------------------------------------
# Imports (azure-identity, azure-mgmt-machinelearningservices)
# ---------------------------------------------------------------------------
try:
    from azure.identity import DefaultAzureCredential
except ImportError:
    print("ERROR: pip install azure-identity", file=sys.stderr)
    sys.exit(1)

try:
    import requests
except ImportError:
    print("ERROR: pip install requests", file=sys.stderr)
    sys.exit(1)

# ---------------------------------------------------------------------------
# Config
# ---------------------------------------------------------------------------
PROJECT_ENDPOINT = os.environ.get("PROJECT_ENDPOINT", "")
TOOLS_BASE_URL   = os.environ.get("AGENT_TOOLS_BASE_URL", "")

# Default function key of func-woodgrove-nwsrag-poc-dev-01-retriever
FUNCTION_KEY = os.environ.get(
    "AGENT_TOOLS_FUNCTION_KEY",
    "mAyL1AvUXIWnbiQrwWlboR5VKARTruq2QXdOGZSvg4jPAzFuW0tlpw=="
)

CONN_NAME = "func-woodgrove-retriever-tools"

# Subscription / RG / hub name derived from the Foundry PROJECT_ENDPOINT
# Example: https://hub-woodgrove-nwsrag-poc-dev-01.cognitiveservices.azure.com/api/projects/proj-...
_hub_match = re.match(r"https://([^.]+)\.cognitiveservices\.azure\.com", PROJECT_ENDPOINT)
HUB_NAME = _hub_match.group(1) if _hub_match else ""

# We derive sub/RG/hub/project from FOUNDRY_SEARCH_CONNECTION_ID, which already contains the full ARM path:
# /subscriptions/{sub}/resourceGroups/{rg}/providers/Microsoft.CognitiveServices/accounts/{hub}/projects/{proj}/connections/...
SEARCH_CONN_ID = os.environ.get("FOUNDRY_SEARCH_CONNECTION_ID", "")
_sub_match     = re.search(r"/subscriptions/([^/]+)", SEARCH_CONN_ID)
_rg_match      = re.search(r"/resourceGroups/([^/]+)", SEARCH_CONN_ID)
_proj_match    = re.search(r"/projects/([^/]+)", SEARCH_CONN_ID)
SUBSCRIPTION_ID = _sub_match.group(1)  if _sub_match  else ""
RESOURCE_GROUP  = _rg_match.group(1)   if _rg_match   else ""
PROJECT_NAME    = _proj_match.group(1) if _proj_match  else ""

if not all([PROJECT_ENDPOINT, TOOLS_BASE_URL, HUB_NAME, SUBSCRIPTION_ID, RESOURCE_GROUP, PROJECT_NAME]):
    print("ERROR: missing variables. Check src/.env.", file=sys.stderr)
    print(f"  PROJECT_ENDPOINT      : {PROJECT_ENDPOINT!r}", file=sys.stderr)
    print(f"  AGENT_TOOLS_BASE_URL  : {TOOLS_BASE_URL!r}", file=sys.stderr)
    print(f"  HUB_NAME (derived)    : {HUB_NAME!r}", file=sys.stderr)
    print(f"  SUBSCRIPTION_ID       : {SUBSCRIPTION_ID!r}", file=sys.stderr)
    print(f"  RESOURCE_GROUP        : {RESOURCE_GROUP!r}", file=sys.stderr)
    print(f"  PROJECT_NAME          : {PROJECT_NAME!r}", file=sys.stderr)
    sys.exit(1)

print(f"Hub workspace : {HUB_NAME}")
print(f"Project       : {PROJECT_NAME}")
print(f"Subscription  : {SUBSCRIPTION_ID}")
print(f"Resource group: {RESOURCE_GROUP}")
print(f"Tools base URL: {TOOLS_BASE_URL}")
print(f"Connection name: {CONN_NAME}")
print()

# ---------------------------------------------------------------------------
# Get ARM token
# ---------------------------------------------------------------------------
credential = DefaultAzureCredential()
token = credential.get_token("https://management.azure.com/.default")
headers = {
    "Authorization": f"Bearer {token.token}",
    "Content-Type": "application/json",
}

# ---------------------------------------------------------------------------
# Create via the Azure CognitiveServices ARM API (the hub is Microsoft.CognitiveServices)
# The correct ARM path is derived from the existing FOUNDRY_SEARCH_CONNECTION_ID:
#   .../providers/Microsoft.CognitiveServices/accounts/{hub}/projects/{proj}/connections/{name}
# ---------------------------------------------------------------------------
ARM_BASE = "https://management.azure.com"
WS_PATH  = (
    f"/subscriptions/{SUBSCRIPTION_ID}"
    f"/resourceGroups/{RESOURCE_GROUP}"
    f"/providers/Microsoft.CognitiveServices"
    f"/accounts/{HUB_NAME}"
    f"/projects/{PROJECT_NAME}"
    f"/connections/{CONN_NAME}"
)

payload = {
    "properties": {
        "category": "CustomKeys",
        "target": TOOLS_BASE_URL,
        "authType": "CustomKeys",
        "credentials": {
            "keys": {
                "x-functions-key": FUNCTION_KEY
            }
        },
        "metadata": {
            "description": "Function key for FunctionAgentToolsCu01 (RAG tools)"
        }
    }
}

api_versions = [
    "2025-04-01-preview",
    "2025-01-01-preview",
    "2024-12-01-preview",
    "2024-10-01",
]

success = False
result_url = ""

for api_version in api_versions:
    url = f"{ARM_BASE}{WS_PATH}?api-version={api_version}"
    print(f"Trying PUT {url}")
    resp = requests.put(url, headers=headers, json=payload, timeout=30)
    print(f"  HTTP {resp.status_code}")

    if resp.status_code in (200, 201):
        data = resp.json()
        arm_id = data.get("id", WS_PATH)
        print()
        print("=== CONNECTION CREATED ===")
        print(f"ARM ID: {arm_id}")
        print()
        print(f"CONNECTION_ID={arm_id}")
        print()
        print(f"Add this line to src/.env:")
        print(f"AGENT_TOOLS_CONNECTION_ID={arm_id}")
        success = True
        break
    else:
        try:
            err = resp.json()
        except Exception:
            err = resp.text
        print(f"  Error: {json.dumps(err) if isinstance(err, dict) else err}")

if not success:
    print()
    print("=== FALLBACK: instructions to create it manually in the portal ===")
    print()
    print("1. Open https://ai.azure.com")
    print(f"2. Go to the project proj-woodgrove-nwsrag-poc-dev-01")
    print("3. Settings (gear icon) -> Connected resources -> + New connection")
    print("4. Type: Custom keys")
    print(f"   - Name        : {CONN_NAME}")
    print(f"   - Target URL  : {TOOLS_BASE_URL}")
    print(f"   - Key name    : x-functions-key")
    print(f"   - Key value   : {FUNCTION_KEY}")
    print("5. Save → copy the ARM resource ID shown in the URL or in the connection")
    print("6. Add to src/.env:  AGENT_TOOLS_CONNECTION_ID=<arm-id>")
    sys.exit(1)
