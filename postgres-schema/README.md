# Postgres — Woodgrove AQUAFLOW

`aquaflow_data` schema and 8 tables (4 staging + 4 target) in the
Cosmos DB for PostgreSQL cluster.

## Prerequisites

- `iac-mr-woodgrove` already deployed (the Key Vault with the
  `postgres-host` and `postgres-password` secrets is required).

## Usage

```bash
./deploy.sh <resource_group>
```

The password is not taken as an argument — it is resolved from the RG's Key Vault, to
avoid writing one that differs from the cluster's real password.

Idempotent — running it several times does not duplicate or delete data
(`CREATE SCHEMA`/`TABLE IF NOT EXISTS`).

## Notes

- The target tables require the staging tables loaded by `adf-woodgrove`
  to be meaningful — run this repo **before** `adf-woodgrove`.
- The DDL of the target tables was captured by introspection of the reference
  cluster (`-003`); there is no "source of truth" schema anywhere else.
