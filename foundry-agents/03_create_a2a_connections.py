"""
Creates the 3 RemoteA2A connections (Morea, Dataloggers, Interrupciones) in the
target Hub/Project, pointing to the specialist agents already cloned
(02_clone_specialist_agents.py must run before this script).

Usage:
  python 03_create_a2a_connections.py <sub_id> <rg> <hub_name> <project_name>
"""
import sys
from foundry_common import arm_connections_url, arm_put

# The current orchestrator in -003 actually references these names (a mix of
# singular/plural from previous iterations) — they are replicated as-is so that
# the cloning in 04_clone_orchestrator.py (which rewrites references as text)
# finds the correct connections in the target.
AGENTS = {
    "A2A-Morea": "agente-morea-aquaflow",
    "A2A-Datalogger": "agente-dataloggers-aquaflow",
    "A2A-Interrupcion": "agente-interrupciones-aquaflow",
}


def main():
    if len(sys.argv) != 5:
        print("Usage: python 03_create_a2a_connections.py <sub_id> <rg> <hub_name> <project_name>")
        sys.exit(1)

    sub_id, rg, hub_name, project_name = sys.argv[1:5]

    for conn_name, agent_name in AGENTS.items():
        agent_card_path = (
            f"https://{hub_name}.services.ai.azure.com/api/projects/{project_name}"
            f"/agents/{agent_name}/endpoint/protocols/a2a/agentCard/v0.3"
        )
        # -003 includes ?audience=... both in target and in the separate
        # 'audience' property -- it is replicated the same way so as not to depend on the
        # backend deriving it from the property alone.
        target_url = (
            f"https://{hub_name}.services.ai.azure.com/api/projects/{project_name}"
            f"/agents/{agent_name}/endpoint/protocols/a2a?audience=https://ai.azure.com"
        )
        url = arm_connections_url(sub_id, rg, hub_name, project_name, conn_name)
        body = {
            "properties": {
                "category": "RemoteA2A",
                "authType": "ProjectManagedIdentity",
                "audience": "https://ai.azure.com",
                "target": target_url,
                "metadata": {"type": "custom_A2A", "AgentCardPath": agent_card_path}
            }
        }
        arm_put(url, body)
        print(f"✓ {conn_name} -> {agent_name}")


if __name__ == "__main__":
    main()
