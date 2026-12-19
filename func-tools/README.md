# func-tools — Woodgrove AQUAFLOW

Function App with tools exposed to the Foundry agents via OpenAPI
(`openapi.json`) — they proxy `func-data-woodgrove` with simplified parameters
for use by the agents (pressure, water quality, interruptions,
schedules).

## Prerequisites

- `iac-mr-woodgrove` already deployed (Function App shell + Flex Consumption plan).
- `func-data-woodgrove` already deployed (these tools call its API).

## Usage

```bash
./deploy.sh <resource_group>
```

## `tests/`

Manual test notebook against the already deployed Function App — not part
of the deployment.
