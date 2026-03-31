# CI/CD Pipeline

## Workflows

| Workflow            | Trigger                          | Runners                      | Purpose                              |
| ------------------- | -------------------------------- | ---------------------------- | ------------------------------------ |
| `ci.yml`            | PR + push to `main`             | self-hosted                  | Lint, type-check, test, Helm lint    |
| `terraform.yml`     | PR + push (infra changes) + manual | self-hosted                  | Init → Validate → Plan → Apply       |
| `docker-build.yml`  | After Terraform succeeds + manual | self-hosted                  | Build & push images to ACR           |
| `deploy.yml`        | Manual dispatch                  | self-hosted                  | Helm upgrade to AKS                  |

## Branch Protection

The `main` branch requires:
- **Status checks**: `Init`, `Validate`, `Plan` (from terraform.yml)
- **1 approving review** with dismiss stale reviews
- No force pushes or deletions

## OIDC Authentication

All workflows authenticate to Azure via OIDC federated credentials:
- `github-actions-main` — for push to `main`
- `github-actions-pr` — for pull requests
- `github-actions-environment-production` — for the `production` environment (terraform apply)

No client secrets are stored. The `id-token: write` permission enables OIDC.

## Terraform Pipeline

```
PR opened → Init → Validate (fmt + validate) → Plan → Post plan to PR comment
PR merged → Init → Validate → Plan → Apply (requires 'production' environment approval)
Manual dispatch → Init → Validate → Plan → Apply (allows network_mode / domain_mode selection)
```

## Docker Build Pipeline

```
Terraform workflow succeeds → Docker Build triggers → Detect changed services → Build & push changed images
```

The Docker Build workflow uses `workflow_run` to wait for Terraform to complete
(ensuring ACR exists before pushing images). If Terraform fails, Docker Build is
skipped. Can also be triggered manually via `workflow_dispatch`.

If `shared/python` changes, all service images are rebuilt.

## Deploy Pipeline

Manual dispatch with inputs:
- `environment`: dev | demo
- `network_mode`: public | private
- `domain_mode`: manufacturing | finance
- `location`: westeurope | northeurope | eastus | eastus2 | westus2
- `image_tag`: defaults to `latest`
- `event_generator_rate`: events/sec (default: 10)
- `anomaly_profile`: normal | burst | drift | noisy | incident-replay

Resource names (AKS, ACR, Event Hubs, Storage) and workload identity client IDs
are auto-derived from the naming convention — no additional secrets required.

Runs `helm upgrade --install` with the appropriate values overlays.

## Required GitHub Secrets

| Secret                          | Source                         |
| ------------------------------- | ------------------------------ |
| `AZURE_CLIENT_ID`              | `bootstrap.ps1`               |
| `AZURE_TENANT_ID`              | `bootstrap.ps1`               |
| `AZURE_SUBSCRIPTION_ID`        | `bootstrap.ps1`               |
| `TF_STATE_RG`                  | `bootstrap.ps1`               |
| `TF_STATE_SA`                  | `bootstrap.ps1`               |
| `TF_STATE_CONTAINER`           | `bootstrap.ps1`               |
| `ACR_NAME`                     | Terraform output (set manually after first apply) |

> All other resource names and workload identity client IDs are auto-derived by
> the Deploy workflow from the project naming convention (`{project}-{env}-{location_short}`).
