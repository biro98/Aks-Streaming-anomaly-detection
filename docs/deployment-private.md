# Private Deployment Guide

Private deployment uses the same Terraform modules with `network_mode = "private"`, which enables:
- Private AKS API server
- Private endpoints for ACR, Key Vault, Storage
- VNet service endpoints for Event Hubs
- Internal NGINX Ingress load balancer

## Prerequisites

Same as public deployment, **plus**:
- DNS resolution for private endpoints (automatic if runner is in the same VNet or peered)

> **Note:** A self-hosted runner is already required for all modes (GitHub-hosted
> runners are disabled for this enterprise repository). For private mode, the runner
> must additionally have VNet connectivity to reach the private AKS API server.

## Step 1: Ensure the Self-Hosted Runner Has VNet Access

The runner VM is already provisioned for CI/CD (see [GitHub Runner](github-runner.md)).
For private mode, ensure the runner VM is in the same VNet or a peered VNet so it
can reach the private AKS API server.

```powershell
.\runner\create-runner-vm.ps1 -Action start
```

Verify the runner appears at `https://github.com/<owner>/<repo>/settings/actions/runners`.

## Step 2: Bootstrap (same as public)

```powershell
.\scripts\bootstrap.ps1
```

## Step 3: Terraform Plan + Apply (private mode)

> **Note:** The azurerm provider is configured with `storage_use_azuread = true` to
> support storage accounts where shared key access is disabled. The bootstrap script
> assigns the required **Storage Blob Data Contributor** role automatically.

> **AKS version:** The default Kubernetes version is `1.33`. Check available versions
> with `az aks get-versions --location <region> -o table`.

**Option A — Via GitHub Actions (recommended):**
```bash
gh workflow run terraform.yml -f network_mode=private -f domain_mode=manufacturing
```

**Option B — Local CLI:**
```bash
cd infra/terraform
terraform init -backend-config=backend.tfbackend
terraform plan \
  -var-file=envs/dev/terraform.tfvars \
  -var="network_mode=private" \
  -out=tfplan
terraform apply tfplan
```

## Step 4: Configure Private DNS

The private AKS cluster creates a private DNS zone. If the runner VM is in the same VNet or peered VNet, DNS resolution works automatically. Otherwise, configure a DNS forwarder.

## Step 5: Deploy via GitHub Actions

Use the **Deploy** workflow dispatch:
- `environment`: dev
- `network_mode`: private
- `domain_mode`: manufacturing (or finance)

The self-hosted runner has VNet access and can reach the private AKS API server.

## Step 6: Access the Dashboard

Since the Ingress uses an internal load balancer, access the dashboard via:
- VPN / ExpressRoute to the VNet
- Azure Bastion to a jump box
- `kubectl port-forward` from the runner VM

```bash
kubectl -n aks-stream port-forward svc/dashboard 8080:80
```

## Network Topology

```
VNet (10.0.0.0/16)
├── aks-subnet (10.0.0.0/22)     — AKS node pool
├── endpoints-subnet (10.0.4.0/24) — Private endpoints (ACR, KV, Storage)
└── runner-subnet (optional)       — Self-hosted runner VM
```
