# AKS Streaming Anomaly Detection

[![CI](https://img.shields.io/badge/CI-passing-brightgreen?logo=github-actions&logoColor=white)](https://github.com/robertovita_microsoft/Aks-Streaming-anomaly-detection/actions/workflows/ci.yml)
[![Terraform](https://img.shields.io/badge/Terraform-validated-844FBA?logo=terraform&logoColor=white)](https://github.com/robertovita_microsoft/Aks-Streaming-anomaly-detection/actions/workflows/terraform.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](LICENSE)
[![Python 3.12+](https://img.shields.io/badge/python-3.12+-blue.svg?logo=python&logoColor=white)](https://www.python.org/downloads/)

Real-time anomaly detection on Azure Kubernetes Service with Event Hubs, KEDA autoscaling, and Workload Identity — deployable in **public** or **private** network mode with a single toggle.

## Architecture

```mermaid
flowchart LR
    EG[Event Generator] -->|publish| EH[(Azure Event Hubs)]
    EH -->|consume| SC[Stream Consumer]
    SC -->|POST /score| API[Anomaly Inference API]
    SC -->|persist| BLOB[(Azure Storage<br/>ADLS Gen2)]
    API -->|scored event| SC
    SC -->|anomaly| ALERT[Alerting Service]
    ALERT -->|webhook / log| SINK[Alert Sinks]
    DASH[Dashboard<br/>React SPA] -->|GET /api| API
    subgraph AKS
        EG
        SC
        API
        ALERT
        DASH
    end
    API -.->|Workload Identity| KV[(Key Vault)]
    SC -.->|Workload Identity| EH
    SC -.->|Workload Identity| BLOB
```

## Key Features

- **Public / Private toggle** — `network_mode` variable drives AKS private cluster, private endpoints, internal LB, and runner requirements from a single parameter.
- **Multi-domain** — `domain_mode` switches between manufacturing sensor telemetry and financial transaction fraud detection.
- **Zero secrets** — Azure Workload Identity with federated OIDC credentials; no connection strings in the cluster.
- **KEDA autoscaling** — Stream consumer scales on Event Hubs consumer group lag.
- **HPA autoscaling** — Anomaly inference API and alerting service scale on CPU/memory to absorb throughput spikes.
- **Modular Terraform** — AVM-aligned custom modules with full `dev` and `demo` tfvars.
- **CI/CD** — GitHub Actions with OIDC auth, Terraform plan on PR, Docker build on push, manual deploy workflow.

## Repository Structure

```
├── .github/
│   ├── workflows/           # CI, Terraform, Docker Build, Deploy, Retrain
│   ├── ISSUE_TEMPLATE/      # Bug report, feature request templates
│   ├── PULL_REQUEST_TEMPLATE.md
│   ├── CODEOWNERS
│   └── dependabot.yml       # Automated dependency updates
├── docs/                    # Architecture, deployment guides, threat model, demo script
│   └── adr/                 # Architecture Decision Records
├── infra/terraform/         # Terraform root + modules + env tfvars
│   ├── modules/             # networking, aks, acr, eventhubs, storage, keyvault, monitoring,
│   │                        # workload_identity, private_endpoints
│   │                        # Each module: main.tf + variables.tf + outputs.tf
│   ├── envs/                # dev/, demo/ terraform.tfvars
│   └── bootstrap/state/     # Standalone state backend module
├── k8s/                     # Kubernetes / Helm
│   ├── base/                # Helm chart (Chart.yaml, templates/, values.yaml)
│   │   └── templates/       # Includes model-retrain CronJob template
│   └── values/              # Overlay values (public, private, manufacturing, finance)
├── models/                  # Trained model artefacts (.gitkeep + VERSION)
├── runner/                  # Self-hosted GitHub runner VM (cloud-init + PowerShell)
├── scripts/                 # Bootstrap, training, sample data, validation
│   └── Dockerfile.retrain   # Docker image for K8s model retraining CronJob
├── services/                # Application services
│   ├── event-generator/     # Synthetic telemetry producer
│   ├── stream-consumer/     # Event Hubs consumer + feature pipeline
│   ├── anomaly-inference-api/ # FastAPI scoring endpoint
│   ├── alerting-service/    # Alert routing with cooldown/dedup
│   └── dashboard/           # React + Vite operator dashboard
├── shared/python/           # Common library (config, schemas, telemetry, models)
├── LICENSE                  # MIT
├── CONTRIBUTING.md          # Contribution guidelines
├── CODE_OF_CONDUCT.md       # Contributor Covenant
└── SECURITY.md              # Security policy & vulnerability reporting
```

## Prerequisites

| Tool       | Version | Check                     |
| ---------- | ------- | ------------------------- |
| Azure CLI  | >= 2.60 | `az version`              |
| GitHub CLI | >= 2.40 | `gh --version`            |
| Terraform  | >= 1.9  | `terraform version`       |
| Python     | 3.12+   | `python --version`        |
| uv         | latest  | `uv --version`            |
| Docker     | >= 24   | `docker --version`        |
| kubectl    | >= 1.30 | `kubectl version --client`|
| Helm       | >= 3.14 | `helm version`            |
| Node.js    | >= 22   | `node --version`          |
| npm        | >= 10   | `npm --version`           |

Dev-only (not required on the runner):

| Tool        | Version | Check                |
| ----------- | ------- | -------------------- |
| ruff        | latest  | `ruff --version`     |
| mypy        | latest  | `mypy --version`     |
| pre-commit  | latest  | `pre-commit --version`|

You can validate all of these at once:
```bash
python scripts/validate_env.py
```

### Installation — macOS

```bash
# Homebrew (if not already installed)
/bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"

# Core tools
brew install azure-cli gh terraform python@3.12 kubectl helm node

# uv (Python package manager)
curl -LsSf https://astral.sh/uv/install.sh | sh

# Docker Desktop
brew install --cask docker

# Python dev tools (global via uv)
uv tool install ruff
uv tool install mypy
uv tool install pre-commit

# Verify everything
az version && gh --version && terraform version && python3 --version \
  && uv --version && docker --version && kubectl version --client \
  && helm version --short && node --version && npm --version \
  && ruff --version && mypy --version && pre-commit --version
```

### Installation — Windows

> **Note:** Run PowerShell as Administrator for `winget` installs. After installing
> tools via `winget`, restart your terminal so `PATH` changes take effect.

```powershell
# Core tools via winget
winget install Microsoft.AzureCLI --accept-package-agreements --accept-source-agreements
winget install GitHub.cli --accept-package-agreements --accept-source-agreements
winget install Hashicorp.Terraform --accept-package-agreements --accept-source-agreements
winget install Python.Python.3.12 --accept-package-agreements --accept-source-agreements
winget install Kubernetes.kubectl --accept-package-agreements --accept-source-agreements
winget install Helm.Helm --accept-package-agreements --accept-source-agreements
winget install OpenJS.NodeJS.LTS --accept-package-agreements --accept-source-agreements

# Docker Desktop (download from https://www.docker.com/products/docker-desktop or winget)
winget install Docker.DockerDesktop --accept-package-agreements --accept-source-agreements

# uv (Python package manager)
irm https://astral.sh/uv/install.ps1 | iex
# Add uv to PATH permanently (restart terminal after this)
$uvPath = "$env:USERPROFILE\.local\bin"
$currentPath = [System.Environment]::GetEnvironmentVariable("Path", "User")
if ($currentPath -notlike "*$uvPath*") {
    [System.Environment]::SetEnvironmentVariable("Path", "$uvPath;$currentPath", "User")
}

# Restart terminal, then install Python dev tools
uv tool install ruff
uv tool install mypy
uv tool install pre-commit

# Verify everything
az version; gh --version; terraform version; python --version
uv --version; docker --version; kubectl version --client
helm version --short; node --version; npm --version
ruff --version; mypy --version; pre-commit --version
```

### Install Python dependencies (all platforms)

From the repo root:

```bash
# Shared library
cd shared/python && uv sync && cd ../..

# Services
cd services/event-generator && uv sync && cd ../..
cd services/stream-consumer && uv sync && cd ../..
cd services/anomaly-inference-api && uv sync && cd ../..
cd services/alerting-service && uv sync && cd ../..

# Dashboard (Node.js)
cd services/dashboard && npm install && cd ../..

# Pre-commit hooks
pre-commit install
```

> **OneDrive users (Windows):** The `certifi` package installs a `cacert.pem` file
> inside `.venv/` which may trigger Defender/compliance flags in OneDrive-synced
> folders. The `.venv/` directories are already in `.gitignore` and never committed.
> To avoid the flag, either exclude your repo folder from OneDrive sync or set
> `UV_CACHE_DIR` to a path outside OneDrive:
> ```powershell
> [System.Environment]::SetEnvironmentVariable("UV_CACHE_DIR", "$env:LOCALAPPDATA\uv\cache", "User")
> ```

---

## First-Time Setup (step by step)

Follow these steps **in order** when setting up the repo for the first time on a new Azure subscription.

### Step 1 — Clone & authenticate

```bash
git clone https://github.com/robertovita_microsoft/Aks-Streaming-anomaly-detection.git
cd Aks-Streaming-anomaly-detection

# Azure & GitHub login
az login
gh auth login
```

### Step 2 — Bootstrap Terraform state + OIDC identity

This is a **one-time** operation. It creates the storage account, Entra ID app, service principal, federated OIDC credentials, RBAC role assignments, and GitHub repository secrets.

```powershell
.\scripts\bootstrap.ps1
```

What it creates:
| Resource                    | Name                                                |
| --------------------------- | --------------------------------------------------- |
| Resource Group (state)      | `rg-terraform-state`                               |
| Storage Account (state)     | `sttfstateaksstreamweu001`                         |
| Blob Container              | `tfstate`                                           |
| Entra ID App                | `sp-github-actions-aks-streaming-anomaly-detection` |
| Federated Credentials       | `main`, `pr`, `production`                         |
| RBAC                        | Contributor, Storage Blob Data Contributor, UAA     |
| GitHub Secrets              | 6 secrets (client/tenant/sub IDs, state info)      |
| File generated              | `infra/terraform/backend.tfbackend`                |

### Step 3 — Provision the self-hosted runner

Required for all CI/CD workflows (GitHub-hosted runners are disabled for this
enterprise repository):
```powershell
.\runner\create-runner-vm.ps1
```
Verify the runner appears at **Settings → Actions → Runners** in the GitHub repo.

### Step 4 — Deploy infrastructure with Terraform

```bash
cd infra/terraform

# Initialize with the generated backend config
terraform init -backend-config=backend.tfbackend

# Plan (choose your env: dev or demo)
terraform plan -var-file=envs/dev/terraform.tfvars -out=tfplan

# Apply
terraform apply tfplan
```

After apply, note the outputs — you'll need them for Helm and Docker:
```bash
terraform output
```

### Step 5 — Set ACR_NAME GitHub secret

The bootstrap script sets the 6 core secrets. After Terraform apply, set the one
additional secret needed by the Docker Build workflow:

```bash
# From infra/terraform directory
gh secret set ACR_NAME --body "$(terraform output -raw acr_login_server | cut -d. -f1)"
```

> **Note:** All other resource names (AKS cluster, Event Hub namespace, storage
> account) and workload identity client IDs are **auto-derived** by the Deploy
> workflow from the naming convention — no additional secrets needed.

### Step 6 — Train anomaly detection models

```bash
python scripts/train_models.py --domain=all
```

This creates versioned model artefacts under `models/manufacturing/` and `models/finance/` —
including `isolation_forest.joblib`, `feature_names.txt`, and a `VERSION` file containing
the model version tag (format: `v<YYYYMMDDTHHMMSS>-<short-git-sha>`, e.g. `v20260401T120000-abc1234`).

Optionally upload to Azure Blob Storage for centralized versioning:
```bash
python scripts/train_models.py --domain=all --upload \
  --storage-account $(terraform -chdir=infra/terraform output -raw storage_account_name)
```

### Step 7 — Build and push Docker images

> **Important:** Use `--platform linux/amd64 --provenance=false` to ensure images
> are built for the correct architecture (AKS nodes are AMD64) and produce standard
> Docker manifests. Without `--platform`, ARM-based machines (Apple Silicon, Windows
> on ARM) will produce ARM64 images that fail with `exec format error` on AKS.
> Without `--provenance=false`, Docker Desktop generates OCI attestation manifests
> that AKS containerd cannot resolve, causing `ImagePullBackOff` errors.

```bash
ACR=$(terraform -chdir=infra/terraform output -raw acr_login_server)
az acr login --name ${ACR%%.*}

for svc in event-generator stream-consumer anomaly-inference-api alerting-service dashboard; do
  docker build --platform linux/amd64 --provenance=false -t "$ACR/$svc:latest" -f "services/$svc/Dockerfile" .
  docker push "$ACR/$svc:latest"
done
```

On **Windows PowerShell**:

```powershell
$ACR = terraform -chdir=infra/terraform output -raw acr_login_server
az acr login --name ($ACR -split '\.')[0]

$services = @("event-generator","stream-consumer","anomaly-inference-api","alerting-service","dashboard")
foreach ($svc in $services) {
    docker build --platform linux/amd64 --provenance=false -t "$ACR/${svc}:latest" -f "services/$svc/Dockerfile" .
    docker push "$ACR/${svc}:latest"
}
```

### Step 8 — Deploy to AKS with Helm

The Helm chart requires workload identity client IDs and KEDA configuration from
Terraform outputs. The AKS cluster is provisioned with KEDA enabled
(`workload_autoscaler_profile.keda_enabled = true`), so the KEDA ScaledObject
works out of the box.

```bash
# Get kubectl credentials
az aks get-credentials \
  --resource-group $(terraform -chdir=infra/terraform output -raw resource_group_name) \
  --name $(terraform -chdir=infra/terraform output -raw aks_cluster_name)

# Deploy (public + manufacturing example)
helm upgrade --install aks-stream k8s/base \
  --namespace aks-stream --create-namespace \
  --values k8s/base/values.yaml \
  --values k8s/values/values-public.yaml \
  --values k8s/values/values-manufacturing.yaml \
  --set global.acrLoginServer=$(terraform -chdir=infra/terraform output -raw acr_login_server) \
  --set global.imageTag=latest \
  --set eventGenerator.workloadIdentity.clientId=$(terraform -chdir=infra/terraform output -json workload_identity_client_ids | jq -r '."event-generator"') \
  --set streamConsumer.workloadIdentity.clientId=$(terraform -chdir=infra/terraform output -json workload_identity_client_ids | jq -r '."stream-consumer"') \
  --set anomalyInferenceApi.workloadIdentity.clientId=$(terraform -chdir=infra/terraform output -json workload_identity_client_ids | jq -r '."anomaly-inference-api"') \
  --set alertingService.workloadIdentity.clientId=$(terraform -chdir=infra/terraform output -json workload_identity_client_ids | jq -r '."alerting-service"') \
  --set streamConsumer.keda.eventHubNamespace=$(terraform -chdir=infra/terraform output -raw eventhub_namespace) \
  --set streamConsumer.keda.checkpointStorageAccount=$(terraform -chdir=infra/terraform output -raw storage_account_name) \
  --wait --timeout 10m
```

On **Windows PowerShell**:

```powershell
$tfOut = terraform -chdir=infra/terraform output -json | ConvertFrom-Json
$wi = $tfOut.workload_identity_client_ids.value

az aks get-credentials `
  --resource-group $tfOut.resource_group_name.value `
  --name $tfOut.aks_cluster_name.value --overwrite-existing

helm upgrade --install aks-stream k8s/base `
  --namespace aks-stream --create-namespace `
  -f k8s/base/values.yaml `
  -f k8s/values/values-public.yaml `
  -f k8s/values/values-manufacturing.yaml `
  --set global.acrLoginServer=$($tfOut.acr_login_server.value) `
  --set global.imageTag=latest `
  --set eventGenerator.workloadIdentity.clientId=$($wi.'event-generator') `
  --set streamConsumer.workloadIdentity.clientId=$($wi.'stream-consumer') `
  --set anomalyInferenceApi.workloadIdentity.clientId=$($wi.'anomaly-inference-api') `
  --set alertingService.workloadIdentity.clientId=$($wi.'alerting-service') `
  --set streamConsumer.keda.eventHubNamespace=$($tfOut.eventhub_namespace.value) `
  --set streamConsumer.keda.checkpointStorageAccount=$($tfOut.storage_account_name.value) `
  --wait --timeout 10m
```

### Step 9 — Verify

The commands below apply to **public** mode. For **private** mode (private AKS cluster,
internal LBs, Bastion access), see [Private Deployment Guide](docs/deployment-private.md).

```bash
# All pods should be Running (KEDA may auto-scale stream-consumer beyond 1 replica)
kubectl -n aks-stream get pods

# Confirm HPA is active for anomaly-inference-api and alerting-service
kubectl -n aks-stream get hpa

# Confirm the anomaly-inference-api models loaded
kubectl -n aks-stream logs -l app.kubernetes.io/name=anomaly-inference-api --tail=20

# Get the ingress public IP (provisioned by Web App Routing)
kubectl -n aks-stream get ingress aks-stream-ingress -o jsonpath='{.status.loadBalancer.ingress[0].ip}'

# Health checks via ingress
curl http://<INGRESS-IP>/api/health     # → {"status":"ok"}
curl http://<INGRESS-IP>/api/status     # → live metrics JSON
```

### Step 10 — Access the Dashboard

The AKS cluster uses the **Web App Routing add-on** (managed NGINX ingress controller)
provisioned by Terraform. No manual ingress controller installation is needed.

The ingress routes:
- `http://<INGRESS-IP>/` → Dashboard (React SPA with real-time charts)
- `http://<INGRESS-IP>/api/*` → Anomaly Inference API (path rewritten: `/api/health` → `/health`)

```bash
# Get the external IP
INGRESS_IP=$(kubectl -n aks-stream get ingress aks-stream-ingress -o jsonpath='{.status.loadBalancer.ingress[0].ip}')
echo "Dashboard: http://$INGRESS_IP"
echo "API:       http://$INGRESS_IP/api/health"
```

Open `http://<INGRESS-IP>` in your browser to see the monitoring dashboard with
real-time throughput charts, anomaly rate trends, score distributions, and an alert table.

**Quick access (port-forward)** — useful if you cannot reach the ingress IP (VPN, firewall):
```bash
kubectl -n aks-stream port-forward svc/dashboard 8080:80
# Then open http://localhost:8080
```

---

## How Alerting Works

The **alerting-service** implements a lightweight alert pipeline:

1. **Input** — Receives scored events as JSON POST requests on port 8082.
   The stream-consumer automatically forwards anomalous events (where
   `anomaly_label != "normal"`) to the alerting service after scoring.

2. **Deduplication** — Alerts are deduplicated per entity (machine ID or account ID)
   with a 5-minute cooldown. If the same entity triggered an alert within the last
   5 minutes, subsequent alerts are suppressed.

3. **Severity classification** — Anomaly score > 0.7 → **high**, otherwise **medium**.

4. **Sinks** — Each alert is emitted to all configured sinks:
   | Sink | Behavior |
   |------|----------|
   | **Log sink** (always active) | Writes a structured JSON log line at `WARNING` level — visible in `kubectl logs` and Azure Monitor |
   | **Webhook sink** (optional) | POSTs the alert JSON to `ALERTING_WEBHOOK_URL` if the env var is set |

5. **Metrics** — Each alert increments the `anomalies_detected_total` Prometheus
   counter, labeled by `domain_mode` and `severity`.

**To view alerts in real time:**
```bash
kubectl -n aks-stream logs -f -l app.kubernetes.io/name=alerting-service | grep alert_triggered
```

**To configure the webhook sink**, set `ALERTING_WEBHOOK_URL` as an env var on the
alerting-service (e.g., a Slack incoming webhook, PagerDuty Events API, or Azure
Logic App HTTP trigger).

---

## Day-to-Day Workflow

Once the first-time setup is complete, the typical workflow is:

### Making changes

```bash
# 1. Create a feature branch
git checkout -b feature/my-change

# 2. Make your changes...

# 3. Commit and push
git add -A
git commit -m "feat: describe your change"
git push origin feature/my-change

# 4. Open a PR to main
gh pr create --fill
```

### What happens in CI (automatically)

| Event         | Workflows triggered                           |
| ------------- | --------------------------------------------- |
| PR opened     | `ci.yml` (lint, test, Helm lint), `terraform.yml` (init → validate → plan, posts plan to PR) |
| PR merged     | `ci.yml`, `terraform.yml` (init → validate → plan → **apply**) → then `docker-build.yml` (triggered after Terraform succeeds) |

### Deploying to AKS (manual)

After images are pushed, run the **Deploy** workflow from GitHub Actions:

```bash
gh workflow run deploy.yml \
  -f environment=dev \
  -f network_mode=public \
  -f domain_mode=manufacturing \
  -f image_tag=latest
```

Or from the GitHub UI: **Actions → Deploy → Run workflow** and select your inputs.

### Switching modes

**Network mode** (infra change — via GitHub Actions):
```bash
# Run the Terraform workflow with private mode
gh workflow run terraform.yml -f network_mode=private -f domain_mode=manufacturing
```
Or from the GitHub UI: **Actions → Terraform → Run workflow** and select `private`.

**Network mode** (local Terraform — alternative):
```bash
cd infra/terraform
terraform plan -var-file=envs/dev/terraform.tfvars -var="network_mode=private" -out=tfplan
terraform apply tfplan
```

**Domain mode** (Helm only, no infra change):
```bash
helm upgrade aks-stream k8s/base --reuse-values --set global.domainMode=finance
```

### Runner management

```powershell
.\runner\create-runner-vm.ps1 -Action stop    # Deallocate (saves cost)
.\runner\create-runner-vm.ps1 -Action start   # Restart
.\runner\create-runner-vm.ps1 -Action delete  # Remove entirely
```

### Retraining models

Models can be retrained **manually**, via **GitHub Actions**, or via a **K8s CronJob**.

**Local (manual):**
```bash
# Train and upload to Azure Blob Storage (versioned)
python scripts/train_models.py --domain=all --upload \
  --storage-account $(terraform -chdir=infra/terraform output -raw storage_account_name)

# Rebuild + push the inference-api image (it COPYs the model artifacts)
ACR=$(terraform -chdir=infra/terraform output -raw acr_login_server)
docker build --platform linux/amd64 --provenance=false -t "$ACR/anomaly-inference-api:latest" -f services/anomaly-inference-api/Dockerfile .
docker push "$ACR/anomaly-inference-api:latest"
```

**GitHub Actions (recommended):**
```bash
# Trigger the retrain workflow (works for both public and private modes)
gh workflow run retrain.yml -f domain=all -f network_mode=public
```

**K8s CronJob (automated):**

Enable the CronJob in your Helm values to retrain weekly on a schedule:
```yaml
modelRetrain:
  enabled: true
  schedule: "0 2 * * 0"   # Weekly at 02:00 UTC Sunday
  storageAccount: "stfabricdlzweu001"
```

Each training run produces a versioned model tag (`v<timestamp>-<git-sha>`) stored
in Azure Blob Storage under `models/<domain>/<version>/`.

---

## Network Modes

| Setting               | `public` (default)          | `private`                              |
| --------------------- | --------------------------- | -------------------------------------- |
| AKS API server        | Public                      | Private endpoint                       |
| ACR                   | Standard SKU, public        | Premium SKU, public                    |
| Key Vault             | Public                      | Private endpoint                       |
| Storage               | Public                      | Private endpoint                       |
| Event Hubs            | Public                      | Private endpoint                       |
| Service exposure       | Web App Routing ingress (external LB) | Internal Azure LB services (no ingress) |
| Dashboard access       | `http://<INGRESS-IP>/`      | `http://10.0.0.63` via Bastion/jumpbox |
| CI/CD deploy method    | Direct `helm upgrade`       | `az aks command invoke` (tunneled)     |
| Network policies       | Allow from app-routing-system | Allow from any source (VNet-isolated) |
| GitHub runner          | Self-hosted (enterprise)    | Self-hosted (enterprise)               |

## Domain Modes

- **manufacturing** — Sensor telemetry: temperature, pressure, vibration, flow rate, power, throughput.
- **finance** — Fraud detection: amount, velocity, distance, card-present, merchant category.

## Documentation

### Architecture Diagrams

The [Architecture Guide](docs/architecture.md) contains detailed Mermaid diagrams, each in its own section:

| Section | Diagram | Description |
|---------|---------|-------------|
| §1 | **Public Deployment** | Full Azure topology with public endpoints, external LB via Web App Routing, self-hosted runners |
| §2 | **Private Deployment** | VNet-locked topology with private endpoints, internal Azure LB services, Bastion/jumpbox access, `az aks command invoke` CI/CD |
| §3 | **Python Code Flow** | End-to-end data flow across all 4 Python services + shared library dependency graph |
| §4 | **Dashboard UI** | React SPA with Recharts, managed NGINX ingress proxy (public mode), and build pipeline |

### Guides

- [Architecture](docs/architecture.md)
- [Public Deployment](docs/deployment-public.md)
- [Private Deployment](docs/deployment-private.md)
- [Threat Model](docs/threat-model.md)
- [Demo Script](docs/demo-script.md)
- [CI/CD Pipeline](docs/ci-cd.md)
- [GitHub Runner](docs/github-runner.md)
- [Terraform State Bootstrap](docs/terraform-state-bootstrap.md)
- [Branch Protection](docs/branch-protection.md)
- [AVM Alignment](docs/avm-alignment.md)
- [ADR Decisions](docs/adr/decisions.md)

## License

This project is licensed under the [MIT License](LICENSE).

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md) for guidelines on submitting PRs,
coding standards, and local setup instructions.

## Security

See [SECURITY.md](SECURITY.md) for vulnerability reporting and our security
practices.
