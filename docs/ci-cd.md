# CI/CD Pipeline

## Workflows

| Workflow            | Trigger                          | Runners                      | Purpose                              |
| ------------------- | -------------------------------- | ---------------------------- | ------------------------------------ |
| `ci.yml`            | PR + push to `main`             | self-hosted                  | Lint, type-check, test, Helm lint    |
| `terraform.yml`     | PR + push (infra changes) + manual | self-hosted                  | Init → Validate → Plan → Apply       |
| `docker-build.yml`  | After Terraform succeeds + manual | self-hosted                  | Build & push images to ACR           |
| `deploy.yml`        | Manual dispatch                  | self-hosted                  | Helm upgrade to AKS                  |
| `retrain.yml`       | Weekly cron (Sun 2AM) + manual   | self-hosted                  | Train models → rebuild image → deploy |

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

## Model Retrain Pipeline

| Workflow         | Trigger                              | Runners      | Purpose                               |
| ---------------- | ------------------------------------ | ------------ | ------------------------------------- |
| `retrain.yml`    | Weekly cron (Sun 2AM UTC) + manual   | self-hosted  | Train models → rebuild image → deploy |

### Flow

```
┌──────────────────────────────────────────────────────────────┐
│  Trigger: cron (Sunday 02:00 UTC) or manual dispatch        │
│           Inputs: domain (all/manufacturing/finance)         │
│                   network_mode (public/private)              │
└────────────────────────┬─────────────────────────────────────┘
                         │
              ┌──────────▼──────────┐
              │  Preflight check    │  Verifies AKS cluster exists.
              │  (az aks show)      │  If infra is down → skip with
              └──────────┬──────────┘  warning (no failure).
                         │
              ┌──────────▼──────────┐
              │  Train models       │  Runs train_models.py on runner.
              │  (Isolation Forest) │  Outputs .joblib + feature_names.
              └──────────┬──────────┘  Uploads versioned copy to Blob.
                         │
              ┌──────────▼──────────┐
              │  Build & push       │  Rebuilds anomaly-inference-api
              │  Docker images      │  image with new models baked in
              └──────────┬──────────┘  (COPY models /app/models).
                         │
              ┌──────────▼──────────┐
              │  Restart pods       │  kubectl rollout restart (public)
              │                     │  or az aks command invoke (private)
              └──────────┬──────────┘
                         │
              ┌──────────▼──────────┐
              │  Pods pull new      │  imagePullPolicy: Always on :latest
              │  image from ACR     │  → FastAPI loads models at startup
              └─────────────────────┘
```

### Prerequisites

The retrain pipeline requires **running infrastructure** (AKS, ACR, Storage).
A preflight job checks that AKS exists before proceeding. If infrastructure is
torn down (e.g. after `terraform destroy`), the cron trigger will:

1. The self-hosted runner VM must be running — if stopped, the job **queues
   indefinitely** in GitHub Actions (it will never time out).
2. If the runner is up but infra is destroyed, the preflight check detects it
   and **skips the retrain** with a warning annotation — no failure, no noise.

> **Tip:** If you're not running the platform and don't want the cron to fire,
> either stop the runner VM (`create-runner-vm.ps1 -Action stop`) or comment
> out the `schedule:` block in `retrain.yml`.

### Manual Dispatch

Go to **Actions → Model Retrain → Run workflow** and select:
- **domain**: `all`, `manufacturing`, or `finance`
- **network_mode**: `public` or `private`

### Model Storage

| Location | Purpose |
| -------- | ------- |
| `models/` (git) | Default models shipped with the repo |
| Docker image (`/app/models/`) | Models baked into the inference API at build time |
| Azure Blob Storage (`models/<domain>/<version>/`) | Versioned archive for audit trail |

The running service loads models from the **Docker image filesystem** — it does
**not** download from Blob Storage at runtime. Blob is purely for versioning.

### Fallback Behavior

If models are missing from the image (e.g. first deploy before any training),
the inference API falls back to **rules-based scoring** using threshold logic
defined in `shared/python/common/model_interfaces/__init__.py`.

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
