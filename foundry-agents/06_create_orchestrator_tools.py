"""
Creates the direct orchestrator agent (orchestrator-tools-aquaflow) in the
target Foundry project. This agent calls the OpenAPI tools of the
three domains (MOREA, DATALOGGERS, INTERRUPCIONES) directly without
going through A2A.

Must run AFTER 05_create_domain_connections.py.

Usage:
  python 06_create_orchestrator_tools.py <target_sub> <target_rg> <target_hub> <target_project> <func_tools_host>
"""
import sys
import json
import os
from foundry_common import agents_api, rewrite_project_refs

AGENT_NAME = "orchestrator-aquaflow"

PLACEHOLDER_SUB     = "{{TARGET_SUBSCRIPTION_ID}}"
PLACEHOLDER_RG      = "{{TARGET_RESOURCE_GROUP}}"
PLACEHOLDER_HUB     = "{{TARGET_HUB}}"
PLACEHOLDER_PROJECT = "{{TARGET_PROJECT}}"
PLACEHOLDER_HOST    = "{{TARGET_FUNC_TOOLS_HOST}}"


def main():
    if len(sys.argv) != 6:
        print("Usage: python 06_create_orchestrator_tools.py <tgt_sub> <tgt_rg> <tgt_hub> <tgt_project> <func_tools_host>")
        sys.exit(1)

    tgt_sub, tgt_rg, tgt_hub, tgt_project, func_tools_host = sys.argv[1:6]
    agents_dir = os.path.join(os.path.dirname(__file__), "agents")

    print(f"→ Creating {AGENT_NAME}...")
    with open(os.path.join(agents_dir, f"{AGENT_NAME}.json"), encoding="utf-8") as f:
        body = json.load(f)

    body = rewrite_project_refs(
        body,
        PLACEHOLDER_SUB, PLACEHOLDER_RG, PLACEHOLDER_HUB, PLACEHOLDER_PROJECT,
        tgt_sub, tgt_rg, tgt_hub, tgt_project,
    )

    text = json.dumps(body, ensure_ascii=False)
    text = text.replace(PLACEHOLDER_HOST, func_tools_host)
    body = json.loads(text)

    try:
        agents_api("DELETE", tgt_hub, tgt_project, f"/agents/{AGENT_NAME}")
        print("  (existing one deleted)")
    except Exception:
        pass

    result = agents_api("POST", tgt_hub, tgt_project, "/agents", body)
    version = result.get("versions", {}).get("latest", {}).get("version", "?")
    print(f"  ✓ {AGENT_NAME} created (version {version})")


if __name__ == "__main__":
    main()
