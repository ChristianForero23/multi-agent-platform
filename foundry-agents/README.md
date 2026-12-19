# Foundry — Woodgrove AQUAFLOW

Orchestrator + 3 specialist AI Foundry agents (DataLoggers, Morea, Interrupciones),
their A2A connections and the tools connection to
`func-tools-woodgrove`.

## Portability across subscriptions

The agents are **not cloned live from another environment** — they are created from
the versioned definitions in `agents/*.json`. This makes it possible to deploy to
any subscription without depending on another accessible reference
environment.

Those JSON files have 5 placeholders (`{{TARGET_SUBSCRIPTION_ID}}`,
`{{TARGET_RESOURCE_GROUP}}`, `{{TARGET_HUB}}`, `{{TARGET_PROJECT}}`,
`{{TARGET_FUNC_TOOLS_HOST}}`) that `deploy.sh` resolves and substitutes when
each agent is created.

## Prerequisites

- `iac-mr-woodgrove` already deployed (existing Foundry Hub/Project).
- `func-tools-woodgrove` already deployed (its function key is needed).

## Usage

```bash
./deploy.sh <resource_group>
```

## If the reference agents change

To regenerate `agents/*.json` from a reference environment (an edited
prompt, a new tool), run once from a machine with
access to that environment:

```bash
python export_agents.py <ref_sub> <ref_rg> <ref_hub> <ref_project> <ref_func_tools_host>
```

This overwrites `agents/*.json` — review the diff and commit.
