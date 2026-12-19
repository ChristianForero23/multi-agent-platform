"""
Creates the 3 specialist agents (dataloggers, morea, interrupciones) in the
target Foundry project, from the versioned definitions in
agents/*.json (generated once with export_agents.py). It does not depend on any
live "source" environment -- the target can be in any subscription.

Usage:
  python 02_create_specialist_agents.py <target_sub> <target_rg> <target_hub> <target_project> <target_func_tools_host>
"""
import sys
import json
import os
from foundry_common import agents_api, rewrite_project_refs

AGENT_NAMES = [
    "agente-dataloggers-aquaflow",
    "agente-morea-aquaflow",
    "agente-interrupciones-aquaflow",
]

PLACEHOLDER_SUB = "{{TARGET_SUBSCRIPTION_ID}}"
PLACEHOLDER_RG = "{{TARGET_RESOURCE_GROUP}}"
PLACEHOLDER_HUB = "{{TARGET_HUB}}"
PLACEHOLDER_PROJECT = "{{TARGET_PROJECT}}"
PLACEHOLDER_FUNC_TOOLS_HOST = "{{TARGET_FUNC_TOOLS_HOST}}"


def main():
    if len(sys.argv) != 6:
        print("Usage: python 02_create_specialist_agents.py <tgt_sub> <tgt_rg> <tgt_hub> <tgt_project> <tgt_func_tools_host>")
        sys.exit(1)

    tgt_sub, tgt_rg, tgt_hub, tgt_project, tgt_func_tools_host = sys.argv[1:6]
    agents_dir = os.path.join(os.path.dirname(__file__), "agents")

    for name in AGENT_NAMES:
        print(f"→ Creating {name}...")
        with open(os.path.join(agents_dir, f"{name}.json"), encoding="utf-8") as f:
            body = json.load(f)

        body = rewrite_project_refs(
            body, PLACEHOLDER_SUB, PLACEHOLDER_RG, PLACEHOLDER_HUB, PLACEHOLDER_PROJECT,
            tgt_sub, tgt_rg, tgt_hub, tgt_project,
        )
        body = json.loads(json.dumps(body).replace(PLACEHOLDER_FUNC_TOOLS_HOST, tgt_func_tools_host))

        try:
            agents_api("DELETE", tgt_hub, tgt_project, f"/agents/{name}")
            print("  (existing one deleted)")
        except Exception:
            pass

        result = agents_api("POST", tgt_hub, tgt_project, "/agents", body)
        version = result.get("versions", {}).get("latest", {}).get("version", "?")
        print(f"  ✓ {name} created (version {version})")


if __name__ == "__main__":
    main()
