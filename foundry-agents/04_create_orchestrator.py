"""
Creates the orchestrator agent (orchestrator-aquaflow) in the target Foundry
project, from agents/orchestrator-aquaflow.json (generated once with
export_agents.py). Must run AFTER 02_create_specialist_agents.py
and 03_create_a2a_connections.py.

Usage:
  python 04_create_orchestrator.py <target_sub> <target_rg> <target_hub> <target_project>
"""
import sys
import json
import os
from foundry_common import agents_api, rewrite_project_refs

AGENT_NAME = "orchestrator-aquaflow"

PLACEHOLDER_SUB = "{{TARGET_SUBSCRIPTION_ID}}"
PLACEHOLDER_RG = "{{TARGET_RESOURCE_GROUP}}"
PLACEHOLDER_HUB = "{{TARGET_HUB}}"
PLACEHOLDER_PROJECT = "{{TARGET_PROJECT}}"


def main():
    if len(sys.argv) != 5:
        print("Usage: python 04_create_orchestrator.py <tgt_sub> <tgt_rg> <tgt_hub> <tgt_project>")
        sys.exit(1)

    tgt_sub, tgt_rg, tgt_hub, tgt_project = sys.argv[1:5]
    agents_dir = os.path.join(os.path.dirname(__file__), "agents")

    print(f"→ Creating {AGENT_NAME}...")
    with open(os.path.join(agents_dir, f"{AGENT_NAME}.json"), encoding="utf-8") as f:
        body = json.load(f)

    body = rewrite_project_refs(
        body, PLACEHOLDER_SUB, PLACEHOLDER_RG, PLACEHOLDER_HUB, PLACEHOLDER_PROJECT,
        tgt_sub, tgt_rg, tgt_hub, tgt_project,
    )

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
