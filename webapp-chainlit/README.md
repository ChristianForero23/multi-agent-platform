# Web App — Woodgrove AQUAFLOW

Chat frontend (Chainlit) for the AQUAFLOW assistant. It builds the Docker
image in ACR and publishes it to the Web App.

## Security — before you start

The `.env` of this repo contains real secrets (`CHAINLIT_AUTH_SECRET`,
`USERS_JSON` with user credentials) and is **gitignored** — it must never
end up in the git history. Use `src/.env.example` as a template to
generate a new one in each environment; do not reuse the same secret/passwords
across environments.

## Prerequisites

- `iac-mr-woodgrove` already deployed (existing Web App + ACR).
- Docker is not needed locally — the build runs in ACR (`az acr build`).

## Usage

```bash
bash deploy.sh <resource_group>            # full build + deploy
bash deploy.sh <resource_group> --dry-run  # shows the commands without running them
```

Resolves the Web App and ACR directly from the Resource Group — it does not depend on
any other repo at deployment time.

## Notes

- If `iac-mr-woodgrove` is redeployed after this step, the Web App goes back to
  the placeholder image (the base bicep always writes the parameter
  value). You have to run `deploy.sh` here again to restore the real
  image — same pattern as `logicapp-woodgrove`.
- `configure_identity` repairs any orphaned role assignment if the Web App's
  MSI is regenerated — safe to run several times.
- `scripts/` are development utilities (user management, A2A connection,
  etc.); they are not part of the deployment.
