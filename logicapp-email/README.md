# Logic App — Woodgrove AQUAFLOW

Real definition of the alerts Logic App: it sends an email via Azure
Communication Services (Managed Identity, no interactive OAuth) when
any activity of the ADF pipelines fails.

## Prerequisites

- `iac-mr-woodgrove` already deployed (placeholder Logic App + existing ACS
  resource).

## Usage

```bash
./deploy.sh <resource_group>
```

It resolves the Logic App and the ACS resource directly from the Resource Group
— it does not depend on any other repo at deployment time. It preserves the
resource's existing tags (a PUT with empty tags would delete them).

## Notes

- If `iac-mr-woodgrove` is redeployed after this step, the Logic App reverts
  to the generic placeholder — you must run this `deploy.sh` again to
  restore the real definition.
- `modules/acs-rbac.bicep` is a local copy (not a cross-reference to
  another repo) — it grants the Contributor role on ACS to the Logic App's
  Managed Identity. Putting it in the same file that creates the identity fails with
  BCP120 (the `principalId` of a freshly created identity cannot be used in
  the `name`/`guid()` of another resource in the same file).
