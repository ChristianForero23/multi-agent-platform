# func-data — Woodgrove AQUAFLOW

Function App for raw reads of the 4 tables (`dataloggers`,
`morea_mediciones`, `morea_horarios`, `interrupciones`) + summaries/
aggregations (`*_resumen`, `morea_mediciones_por_mes`).

## Prerequisites

- `iac-mr-woodgrove` already deployed (Function App shell + Flex Consumption plan).
- `postgres-woodgrove` already deployed (the tables must exist).

## Usage

```bash
./deploy.sh <resource_group>
```

## Note on `dataloggers_resumen`

`promedio_presion` and `min_presion` are calculated **only over readings with
pressure ≥ 5 mca** (active service) — this is the correct definition, not a bug:
service outages are measured separately via `horas_continuidad`/
`pct_continuidad`, which do consider all readings. `total_registros`
always reflects the full count for the period.

## `tests/`

Manual test notebook and script against the already deployed Function App — they are
not part of the deployment.
