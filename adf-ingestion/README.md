# ADF — Woodgrove AQUAFLOW

Azure Data Factory linked services, datasets, pipelines and triggers for
ingesting the 4 sources (dataloggers, morea-mediciones, morea-horarios,
interrupciones). The flow of each pipeline is:

**Copy_Bronze_To_Gold → Copy_To_Staging → Insert_New_Rows → Alert_On_Failure**

The manual entry point for the source files is `bronze/ingest/<table>/`
in the Resource Group's storage account (not `gold` — that is filled by the first step of the
pipeline).

## Prerequisites

- `iac-mr-woodgrove` already deployed in the target Resource Group.
- `postgres-woodgrove` already deployed (the `aquaflow_data.*` tables must exist
  before running the pipelines).

## Usage

```bash
./deploy.sh <resource_group>
```

It resolves ADF, storage, Key Vault, Logic App and the Postgres password (from
the RG's Key Vault) directly from the Resource Group — it does not depend on
any other repo, and the password is not taken as an argument (this avoids writing one
that differs from the cluster's real password).

## Notes

- The 4 triggers are left `Started` after the deployment (they run daily at
  05:00 UTC). The script stops them before updating their definition (ARM does not
  allow editing an enabled trigger) and restarts them at the end.
- `Alert_On_Failure` depends only on `Insert_New_Rows: [Failed, Skipped]` —
  a single condition covers any failure point in the whole chain, because
  `Skipped` propagates backwards if an earlier activity fails.
