"""Shared helpers for the Foundry agent cloning scripts."""
import json
import subprocess
import sys
import urllib.request
import urllib.error


def az_token(resource="https://ai.azure.com"):
    return subprocess.check_output(
        ["az.cmd", "account", "get-access-token", "--resource", resource, "--query", "accessToken", "-o", "tsv"],
        text=True
    ).strip()


def az_token_arm():
    return az_token("https://management.azure.com")


def project_endpoint(hub_name, project_name):
    return f"https://{hub_name}.services.ai.azure.com/api/projects/{project_name}"


def agents_api(method, hub_name, project_name, path, body=None, ok_statuses=(200, 201)):
    token = az_token()
    endpoint = project_endpoint(hub_name, project_name)
    data = json.dumps(body, ensure_ascii=False).encode("utf-8") if body is not None else None
    req = urllib.request.Request(
        f"{endpoint}{path}?api-version=2025-05-15-preview",
        data=data,
        headers={"Authorization": f"Bearer {token}", "Content-Type": "application/json; charset=utf-8"},
        method=method
    )
    try:
        with urllib.request.urlopen(req) as resp:
            if resp.status not in ok_statuses:
                print(f"WARN {resp.status} on {method} {path}")
            return json.loads(resp.read())
    except urllib.error.HTTPError as e:
        body_text = e.read().decode()
        print(f"ERROR {e.code} on {method} {path}: {body_text}")
        raise


def arm_connections_url(subscription_id, resource_group, hub_name, project_name, connection_name, api_version="2025-04-01-preview"):
    return (
        f"https://management.azure.com/subscriptions/{subscription_id}/resourceGroups/{resource_group}"
        f"/providers/Microsoft.CognitiveServices/accounts/{hub_name}/projects/{project_name}"
        f"/connections/{connection_name}?api-version={api_version}"
    )


def arm_put(url, body):
    token = az_token_arm()
    data = json.dumps(body).encode("utf-8")
    req = urllib.request.Request(url, data=data, headers={
        "Authorization": f"Bearer {token}",
        "Content-Type": "application/json"
    }, method="PUT")
    try:
        with urllib.request.urlopen(req) as resp:
            return json.loads(resp.read())
    except urllib.error.HTTPError as e:
        body_text = e.read().decode()
        print(f"ERROR {e.code}: {body_text}")
        raise


def rewrite_project_refs(obj, source_sub, source_rg, source_hub, source_project, target_sub, target_rg, target_hub, target_project):
    """Replaces ARM references (subscription/RG/hub/project) embedded as
    text inside a JSON object (project_connection_id, A2A URLs, etc.)."""
    text = json.dumps(obj, ensure_ascii=False)
    text = text.replace(source_sub, target_sub)
    text = text.replace(source_rg, target_rg)
    text = text.replace(source_hub, target_hub)
    text = text.replace(source_project, target_project)
    return json.loads(text)
