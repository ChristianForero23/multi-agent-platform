"""
Exports the 4 Foundry agents from a reference project to versioned JSON files
in agents/, with the ARM references (subscription/RG/hub/project)
replaced by generic placeholders.

It is run ONLY ONCE (or when the reference agents change) -- it is not
part of redeploy_all.sh or deploy.sh. The rest of the repo (02/04) creates the
agents by reading these files, without depending on the reference environment
existing or being accessible (it may be in another subscription).

Usage:
  python export_agents.py <source_sub> <source_rg> <source_hub> <source_project>
"""
import sys
import json
import os
from foundry_common import agents_api, rewrite_project_refs

AGENT_NAMES = [
    "orchestrator-aquaflow",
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
        print("Usage: python export_agents.py <source_sub> <source_rg> <source_hub> <source_project> <source_func_tools_host>")
        print("  <source_func_tools_host>: e.g. func-woodgrove-aquaflow-poc-dev-003-tools.azurewebsites.net")
        sys.exit(1)

    src_sub, src_rg, src_hub, src_project, src_func_tools_host = sys.argv[1:6]
    out_dir = os.path.join(os.path.dirname(__file__), "agents")
    os.makedirs(out_dir, exist_ok=True)

    for name in AGENT_NAMES:
        print(f"→ Exporting {name}...")
        source_def = agents_api("GET", src_hub, src_project, f"/agents/{name}")
        latest = source_def["versions"]["latest"]

        body = {"name": source_def["name"], "definition": latest["definition"]}
        # agent_endpoint.protocols and agent_card live at the agent's root level
        # (NOT inside versions.latest) -- without this, the agent is created but
        # Foundry rechaza llamadas A2A con 400 "Missing protocols: [a2a]".
        # version_selector is omitted on purpose: the API autocompletes it with
        # "@latest" if not specified, avoiding pinning a version number
        # that will not exist in the target environment (agents there are always
        # created starting at version 1).
        agent_endpoint = source_def.get("agent_endpoint")
        if agent_endpoint:
            body["agent_endpoint"] = {
                "protocols": agent_endpoint.get("protocols", []),
                "authorization_schemes": agent_endpoint.get("authorization_schemes", []),
            }
        if source_def.get("agent_card"):
            body["agent_card"] = source_def["agent_card"]

        body = rewrite_project_refs(
            body, src_sub, src_rg, src_hub, src_project,
            PLACEHOLDER_SUB, PLACEHOLDER_RG, PLACEHOLDER_HUB, PLACEHOLDER_PROJECT,
        )
        # rewrite_project_refs does not cover the Function App URL embedded in each
        # tool's OpenAPI spec (servers[].url) -- it is replaced separately.
        body = json.loads(json.dumps(body).replace(src_func_tools_host, PLACEHOLDER_FUNC_TOOLS_HOST))

        out_path = os.path.join(out_dir, f"{name}.json")
        with open(out_path, "w", encoding="utf-8") as f:
            json.dump(body, f, ensure_ascii=False, indent=2)
        print(f"  ✓ saved to agents/{name}.json")


if __name__ == "__main__":
    main()
