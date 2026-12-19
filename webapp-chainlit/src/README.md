# WebAppAgentChatCu01 — src

Source code of the Chainlit application for the **WOODGROVE News Assistant**.

## Local environment setup

### 1. Install dependencies

```bash
cd WebAppAgentChatCu01/src
uv sync
```

### 2. Configure environment variables

```bash
cp .env.example .env
```

Edit `.env` with the values of the WOODGROVE Azure AI Foundry project:

| Required variable | Description |
|---|---|
| `PROJECT_ENDPOINT` | Foundry project endpoint (`hub-woodgrove-nwsrag-poc-dev-001`) |
| `AGENT_NAME` | Agent name in Foundry (default: `woodgrove-rag-agent-01`) |
| `AUTH_ENABLED` | `true` to enable password login |
| `CHAINLIT_AUTH_SECRET` | JWT secret for Chainlit sessions |
| `USERS_JSON` | User credentials `{"email@domain.pe": "pass"}` |

See `.env.example` for the full reference.

### 3. Run locally

```bash
uv run chainlit run app.py --port 8000
```

The application is available at `http://localhost:8000`.

## Structure

```
src/
├── app.py                    ← Main Chainlit handler (on_message, on_chat_start)
├── dockerfile                ← Docker image (build context for deploy.sh)
├── pyproject.toml
├── agents/
│   ├── agent_bootstrap_service.py  ← Agent upsert service in Foundry
│   ├── prompt_loader.py            ← Loads the system prompt from .md
│   └── woodgrove_rag_agent.py         ← Alternative agent bootstrap via SDK
├── config/
│   └── settings.py           ← Configuration singleton (Key Vault + env)
├── models/
│   └── __init__.py           ← Data models (users, sessions)
├── prompts/
│   └── agente_noticias_woodgrove_v1.md  ← Agent system prompt
├── public/                   ← Images and assets for the Chainlit UI
├── services/
│   ├── cosmos_data_layer.py  ← History persistence (Cosmos DB)
│   ├── foundry_service.py    ← Communication with Azure AI Foundry Agent Service
│   ├── key_vault_service.py  ← Secret resolution from Key Vault
│   └── ...
├── chainlit.md               ← Welcome message (English, default)
├── chainlit_es.md            ← Welcome message (Spanish)
├── chainlit_es-ES.md         ← Welcome message (es-ES)
└── chainlit_en-US.md         ← Welcome message (en-US)
```

## Azure resources (dev)

| Resource | Name |
|---|---|
| Web App | `app-woodgrove-nwsrag-poc-dev-001` |
| ACR | `crwoodgrovenwsragpocdev001` |
| Key Vault | `kv-sn-nwsrag-poc-dev-001` |
| AI Foundry Hub | `hub-woodgrove-nwsrag-poc-dev-001` |
| Agent | `woodgrove-rag-agent-01` |
| AI Search index | `newsrag-index-v1` |
