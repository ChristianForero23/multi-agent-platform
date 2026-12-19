"""
Creates the 'aquaflow_herramientas' project connection (CustomKeys, openapi type)
in the target Hub/Project, required by the specialist agents to
invoke the tools Function Apps.

Usage:
  python 01_create_tools_connection.py <subscription_id> <resource_group> <hub_name> <project_name> <function_key>
"""
import sys
from foundry_common import arm_connections_url, arm_put


def main():
    if len(sys.argv) != 6:
        print("Usage: python 01_create_tools_connection.py <sub_id> <rg> <hub_name> <project_name> <function_key>")
        sys.exit(1)

    sub_id, rg, hub_name, project_name, function_key = sys.argv[1:6]

    url = arm_connections_url(sub_id, rg, hub_name, project_name, "aquaflow_herramientas")
    body = {
        "properties": {
            "category": "CustomKeys",
            "authType": "CustomKeys",
            "target": "-",
            # The security scheme of the OpenAPI spec (func-tools-woodgrove/openapi.json)
            # declares the query param as "code" (that is how Azure Functions
            # expects the function key, ?code=...) -- the credential key
            # in the connection MUST have the same name, or the Foundry tool runtime
            # fails with ValidationError "required key 'code' not present".
            "credentials": {"keys": {"code": function_key}},
            "metadata": {"type": "openapi"}
        }
    }
    result = arm_put(url, body)
    print(f"OK: connection '{result.get('name', 'aquaflow_herramientas')}' created/updated")


if __name__ == "__main__":
    main()
