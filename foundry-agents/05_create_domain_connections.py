"""
Creates the three domain connections (aquaflow_morea, aquaflow_dataloggers,
aquaflow_interrupciones) in the target Hub/Project. All of them use the same
func-tools-woodgrove function key — the separation is only conceptual so
that the direct orchestrator agent has three OpenAPI tools named
by domain instead of a single one.

Usage:
  python 05_create_domain_connections.py <subscription_id> <resource_group> <hub_name> <project_name> <function_key>
"""
import sys
from foundry_common import arm_connections_url, arm_put

CONNECTIONS = [
    ("aquaflow_morea",         "openapi"),
    ("aquaflow_dataloggers",   "openapi"),
    ("aquaflow_interrupciones","openapi"),
]


def main():
    if len(sys.argv) != 6:
        print("Usage: python 05_create_domain_connections.py <sub_id> <rg> <hub_name> <project_name> <function_key>")
        sys.exit(1)

    sub_id, rg, hub_name, project_name, function_key = sys.argv[1:6]

    for conn_name, conn_type in CONNECTIONS:
        url = arm_connections_url(sub_id, rg, hub_name, project_name, conn_name)
        body = {
            "properties": {
                "category": "CustomKeys",
                "authType": "CustomKeys",
                "target": "-",
                "credentials": {"keys": {"code": function_key}},
                "metadata": {"type": conn_type}
            }
        }
        result = arm_put(url, body)
        print(f"OK: connection '{result.get('name', conn_name)}' created/updated")


if __name__ == "__main__":
    main()
