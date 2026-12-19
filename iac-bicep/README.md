# IAC MR — Woodgrove AQUAFLOW

Base infrastructure (IaC) for the AQUAFLOW multi-agent assistant. It only creates
empty/shell Azure resources — no application content.

## What it creates

Resource Group, Storage (Data Lake + Ops), Key Vault, Cosmos DB for
PostgreSQL (cluster, no schema), Data Factory (no objects), AI Foundry
hub/project (no agents), App Service Plan + Web App (placeholder image),
Function App plans/shells (no code), Container Registry, ACS, Logic App
(placeholder definition), budget.

## Prerequisites

- Azure CLI authenticated (`az login`) against the target subscription.
- Bicep enabled (`az bicep upgrade`).

## Usage

The target environment and the Postgres password live in
`params/dev.bicepparam` (`enumerador`, `postgresAdminPassword`); they are not passed
on the command line. Before deploying to a new environment, edit there:
`enumerador`, `postgresAdminPassword`, `developerObjectId` (your Azure AD
Object ID), `costAlertEmails`.

```bash
./deploy.sh
```

To deploy once to another environment without touching the file, you can
pass the Resource Group as an argument (its `<enumerador>` overrides the one in
the file for that run only):

```bash
./deploy.sh rg-woodgrove-aquaflow-poc-dev-<enumerador>
```

`deploy.sh` also forces the real password on the Postgres cluster and in the
`postgres-password` Key Vault secret after the deployment, and verifies that
both are in sync before finishing.

## After this deployment

Each component lives in its own repo and is deployed separately against the
same Resource Group (each `deploy.sh` there resolves its resources by name and
does not depend on this repo):

1. `adf-woodgrove` — RBAC + ADF linked services/datasets/pipelines/triggers.
2. `postgres-woodgrove` — PostgreSQL schema and tables.
3. `func-data-woodgrove` and `func-tools-woodgrove` — Function App code.
4. `webapp-woodgrove` — Web App image (chat).
5. `foundry-woodgrove` — AI Foundry agents.
6. `logicapp-woodgrove` — real definition of the alerts Logic App.
