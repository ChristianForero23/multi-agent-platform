"""
Adds the AzureOpenAI integrated vectorizer to newsrag-index-v1.
Run only once; idempotent (it only updates if the vectorizer does not exist).
"""
import json
import os
import urllib.error
import urllib.request

SEARCH_ENDPOINT = "https://srch-woodgrove-nwsrag-poc-dev-01.search.windows.net"
SEARCH_KEY      = os.environ.get("SEARCH_KEY", "mo8pABn1L0N9xLD1hLzpS3sUWjH3sNURvHYK6mR0THAzSeBNFWSw")
AOAI_ENDPOINT   = "https://hub-woodgrove-nwsrag-poc-dev-01.cognitiveservices.azure.com/"
AOAI_KEY        = os.environ.get("AOAI_KEY", "<REPLACE_SECRET>")
INDEX_NAME      = "newsrag-index-v1"
API_VER         = "2024-07-01"

HEADERS = {"api-key": SEARCH_KEY, "Content-Type": "application/json"}
BASE_URL = f"{SEARCH_ENDPOINT}/indexes/{INDEX_NAME}?api-version={API_VER}"

# GET current schema
req = urllib.request.Request(BASE_URL, headers=HEADERS)
with urllib.request.urlopen(req) as r:
    schema = json.loads(r.read())

existing_vz = schema["vectorSearch"].get("vectorizers", [])
if any(v["name"] == "aoai-vectorizer" for v in existing_vz):
    print("The vectorizer 'aoai-vectorizer' already exists — no changes.")
else:
    schema["vectorSearch"]["vectorizers"] = [{
        "name": "aoai-vectorizer",
        "kind": "azureOpenAI",
        "azureOpenAIParameters": {
            "resourceUri":  AOAI_ENDPOINT,
            "deploymentId": "text-embedding-3-large",
            "modelName":    "text-embedding-3-large",
            "apiKey":       AOAI_KEY,
        },
    }]
    for p in schema["vectorSearch"].get("profiles", []):
        if p["name"] == "hnsw-cosine":
            p["vectorizer"] = "aoai-vectorizer"

    body = json.dumps(schema, ensure_ascii=False).encode("utf-8")
    req2 = urllib.request.Request(
        BASE_URL + "&allowIndexDowntime=false",
        data=body,
        headers=HEADERS,
        method="PUT",
    )
    try:
        with urllib.request.urlopen(req2) as r:
            result = json.loads(r.read())
            vz = result["vectorSearch"]["vectorizers"]
            pv = result["vectorSearch"]["profiles"][0].get("vectorizer")
            print(f"OK — vectorizers: {len(vz)}, profile.vectorizer: {pv}")
    except urllib.error.HTTPError as e:
        print(f"ERROR {e.code}: {e.read().decode()}")
