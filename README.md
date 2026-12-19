# Multi-Agent Platform on Azure AI Foundry

An end-to-end **multi-agent assistant** for a water utility regulator (here, the fictional *Woodgrove*). Analysts chat with an orchestrator agent that delegates to specialist agents. Those agents query operational data (network pressure dataloggers, water-quality stations and service interruptions) through Azure Functions exposed as OpenAPI tools. A separate news-monitoring agent classifies sector news.

The platform covers the full lifecycle: infrastructure as code, daily data ingestion, a relational serving layer, agents defined as versioned JSON, failure alerting and a chat web app.

> **Note:** this is an anonymized portfolio version of a real proof of concept. Client names, resource names, identifiers and credentials were replaced with fictitious values, and the project codename was replaced with *Aquaflow*.

---

## Highlights

- **Agent-to-agent (A2A) orchestration** on Azure AI Foundry: one orchestrator and three specialist agents (DataLoggers, Morea water quality and Interruptions), each with its own OpenAPI toolset.
- **Agents as code.** Agent definitions live in `foundry-agents/agents/*.json` with placeholders, so they can be recreated in any subscription without cloning from a live environment.
- **Tool layer on Azure Functions (Flex Consumption).** `func-tools` exposes simplified, agent-friendly operations and proxies `func-data`, which owns the SQL against PostgreSQL.
- **Daily ingestion with Azure Data Factory:** bronze → gold → staging → idempotent insert of new rows, with a single failure condition that covers the whole chain.
- **Keyless alerting.** A Logic App sends email through Azure Communication Services using Managed Identity, with no interactive OAuth.
- **Chainlit chat frontend** built in ACR and deployed to App Service, with password auth, conversation persistence and document extraction.
- **Self-contained deployments.** Each component has its own `deploy.sh`, resolves its resources by name from the Resource Group and repairs RBAC drift on every run.

---

## Architecture

```mermaid
flowchart LR
    subgraph Sources
        F[Source files<br/>dataloggers · water quality · schedules · interruptions]
    end

    subgraph Ingestion
        ST[(ADLS Gen2<br/>bronze / gold)]
        ADF[Azure Data Factory<br/>4 pipelines · daily triggers]
        LA[Logic App<br/>failure alerts via ACS]
    end

    subgraph Serving
        PG[(Cosmos DB for PostgreSQL<br/>aquaflow_data schema)]
        FD[func-data<br/>raw reads + aggregations]
        FT[func-tools<br/>OpenAPI tools for agents]
    end

    subgraph Agents["Azure AI Foundry"]
        OR[Orchestrator agent]
        A1[DataLoggers agent]
        A2[Water-quality agent]
        A3[Interruptions agent]
    end

    subgraph Frontend
        WEB[Chainlit web app<br/>App Service · ACR image]
        U((Analyst))
    end

    F --> ST --> ADF --> PG
    ADF -. on failure .-> LA
    PG --> FD --> FT
    FT --> A1 & A2 & A3
    OR -- A2A --> A1 & A2 & A3
    U --> WEB --> OR
```

---

## Components

| Folder | What it does | Main tech |
|---|---|---|
| [`iac-bicep`](./iac-bicep) | Base infrastructure: Resource Group, Storage (Data Lake + ops), Key Vault, Cosmos DB for PostgreSQL, Data Factory, AI Foundry hub/project, App Service, Function App shells, ACR, ACS, Logic App placeholder and budget | Bicep, Azure CLI |
| [`postgres-schema`](./postgres-schema) | `aquaflow_data` schema with 4 staging and 4 target tables. Idempotent DDL | Python, PostgreSQL |
| [`adf-ingestion`](./adf-ingestion) | Linked services, datasets, pipelines and triggers for the 4 sources, plus RBAC | Bicep, Data Factory |
| [`func-data`](./func-data) | HTTP API for raw reads and summaries (pressure, continuity, quality, interruptions) | Azure Functions (Python) |
| [`func-tools`](./func-tools) | Agent tools described in `openapi.json`. They proxy `func-data` with simplified parameters | Azure Functions (Python), OpenAPI |
| [`foundry-agents`](./foundry-agents) | Creates the specialist agents, A2A connections, the orchestrator and its tools from versioned JSON | Azure AI Foundry SDK |
| [`logicapp-email`](./logicapp-email) | Real definition of the alert Logic App (email through ACS with Managed Identity) | Bicep, Logic Apps |
| [`webapp-chainlit`](./webapp-chainlit) | Chat UI: auth, history in PostgreSQL/Cosmos DB, file extraction, Foundry bridge and prompts | Chainlit, Docker, App Service |

> The component READMEs refer to each other by their original repository names (`iac-mr-woodgrove`, `postgres-woodgrove`, `adf-woodgrove`, `func-data-woodgrove`, …). In this monorepo they map one-to-one to the folders above.

---

## Tech stack

**Azure:** AI Foundry (agents, A2A, OpenAPI tools), Azure OpenAI, Functions (Flex Consumption), Data Factory, Data Lake Storage Gen2, Cosmos DB for PostgreSQL, Cosmos DB, Key Vault, App Service, Container Registry, Communication Services, Logic Apps, Application Insights, Log Analytics and Cost Management budgets.

**Languages and tools:** Python, Bicep, Bash and PowerShell, Chainlit, Docker, OpenAPI 3 and the Azure CLI.

---

## Deployment order

Every component is deployed against the **same Resource Group** and finds its dependencies by name, so no component imports another's outputs.

```bash
# 1. Base infrastructure (environment values live in params/dev.bicepparam)
cd iac-bicep && ./deploy.sh

# 2. Database schema (run before ADF)
cd ../postgres-schema && ./deploy.sh <resource_group>

# 3. Ingestion pipelines + RBAC
cd ../adf-ingestion && ./deploy.sh <resource_group>

# 4. Function Apps
cd ../func-data  && ./deploy.sh <resource_group>
cd ../func-tools && ./deploy.sh <resource_group>

# 5. Agents (needs the func-tools key)
cd ../foundry-agents && ./deploy.sh <resource_group>

# 6. Alerts and chat UI
cd ../logicapp-email  && ./deploy.sh <resource_group>
cd ../webapp-chainlit && bash deploy.sh <resource_group>
```

**Prerequisites:**
- Azure CLI, authenticated with `az login` and Bicep enabled.
- Python 3.11 or later.
- Permission to create role assignments on the target subscription.

Secrets are never passed on the command line. They are generated during the infrastructure step, stored in Key Vault and read from there by each component.

---

## Design decisions worth noting

- **Per-component repos, one Resource Group.** Components can be redeployed independently. If the base IaC is redeployed and resets a placeholder (Web App image or Logic App definition), rerunning that component's `deploy.sh` restores it.
- **Idempotency everywhere:**
  - `CREATE … IF NOT EXISTS` for the schema.
  - Staged inserts that only add new rows.
  - Deterministic role-assignment names (`uuid5`, the same idea as Bicep's `guid()`).
  - ADF triggers stopped and restarted around updates, because ARM rejects edits to running triggers.
- **Workaround for an Azure CLI bug.** In `az` 2.85, `az role assignment create` failed with `MissingSubscription`. Role assignments are created with a direct PUT to the ARM REST API instead.
- **Correct metric definitions.** For example, average pressure counts only readings at or above 5 mca (active service), while continuity is measured over all readings.

---

## Repository layout

```
multi-agent-platform/
├── iac-bicep/          # base infrastructure (Bicep modules + params)
├── postgres-schema/    # schema and tables
├── adf-ingestion/      # ADF objects + RBAC
├── func-data/          # data API (Functions)
├── func-tools/         # agent tools (Functions + OpenAPI)
├── foundry-agents/     # agent definitions and creation scripts
├── logicapp-email/     # alerting Logic App
└── webapp-chainlit/    # chat frontend
```
