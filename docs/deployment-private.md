# Private Deployment Guide

Private deployment uses the same Terraform modules with `network_mode = "private"`, which enables:
- Private AKS API server (no public FQDN)
- Private endpoints for Event Hubs, Key Vault, and Storage (`modules/private_endpoints/`)
- ACR Premium SKU (publicly accessible — AKS pulls images over the internet)
- AKS cluster identity gets **Network Contributor** on the VNet (required for internal LB provisioning)
- Helm-managed **internal Azure Load Balancer** services for dashboard and API (ingress is disabled)
- Network policies open dashboard/API ports from any source (safe because the VNet is isolated)

## Prerequisites

Same as public deployment, **plus**:
- DNS resolution for private endpoints (automatic if runner is in the same VNet or peered)

> **Note:** A self-hosted runner is already required for all modes (GitHub-hosted
> runners are disabled for this enterprise repository). For private mode, the deploy
> workflow uses `az aks command invoke` to tunnel Helm commands through ARM — the
> runner does **not** need direct VNet connectivity to the private API server.

## Step 1: Ensure the Self-Hosted Runner Is Available

The runner VM is already provisioned for CI/CD (see [GitHub Runner](github-runner.md)).
For private mode, the runner does **not** need to be inside the VNet — the deploy
workflow uses `az aks command invoke` which tunnels through ARM.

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

The Terraform `private_endpoints` module automatically creates Private DNS zones
(`privatelink.servicebus.windows.net`, `privatelink.blob.core.windows.net`,
`privatelink.vaultcore.azure.net`) and links them to the VNet. DNS resolution
works automatically for any resource within the VNet.

## Step 5: Deploy via GitHub Actions

Use the **Deploy** workflow dispatch:
- `environment`: dev
- `network_mode`: private
- `domain_mode`: manufacturing (or finance)

The deploy workflow uses `az aks command invoke` to tunnel Helm commands through
ARM — no direct access to the private API server is needed from the runner.

The Helm chart automatically:
- Creates **internal Azure Load Balancer** services (`dashboard-internal:80`, `api-internal:8000`)
- Disables ingress (no NGINX ingress controller needed)
- Opens network policies to allow VNet traffic to dashboard and API pods

## Step 6: Access the Dashboard

Since there is no public ingress, access the dashboard via Azure Bastion + jumpbox:

### Option A: Azure Bastion (recommended for ad-hoc access)

Provision the Bastion + jumpbox (one-time, not Terraform-managed):
```powershell
.\scripts\create-bastion.ps1
```

This creates:
- `AzureBastionSubnet` (10.0.5.0/26) with Azure Bastion (Basic SKU)
- `snet-jumpbox` (10.0.6.0/24) with a Windows 11 VM

Connect via Azure Portal → Bastion → RDP to the jumpbox, then browse:
- **Dashboard**: `http://10.0.0.63`
- **API health**: `http://10.0.0.64:8000/health`
- **API status**: `http://10.0.0.64:8000/status`

> **Note:** The internal LB IPs are assigned dynamically by AKS. To find the current
> IPs after deployment:
> ```bash
> az aks command invoke \
>   --resource-group <RG> --name <AKS> \
>   --command "kubectl get svc dashboard-internal api-internal -n aks-stream"
> ```

### Option B: kubectl port-forward (via `az aks command invoke`)

```bash
az aks command invoke \
  --resource-group <RG> --name <AKS> \
  --command "kubectl -n aks-stream port-forward svc/dashboard 8080:80"
```

### Option C: Cleanup Bastion when done

The Bastion and jumpbox are **not** managed by Terraform. Delete them manually to save costs:
```powershell
$RG = "rg-aks-stream-dev-weu-001"
$VNET = "vnet-aks-stream-dev-weu"
az network bastion delete --name bas-aks-stream-dev-weu --resource-group $RG --yes
az vm delete --name vm-jumpbox-aks-weu --resource-group $RG --yes
az network nic delete --name vm-jumpbox-aks-weuVMNic --resource-group $RG
az network public-ip delete --name pip-bas-aks-stream-dev-weu --resource-group $RG
az disk delete --name "<OS-DISK-NAME>" --resource-group $RG --yes
az network vnet subnet delete --name AzureBastionSubnet --vnet-name $VNET --resource-group $RG
az network vnet subnet delete --name snet-jumpbox --vnet-name $VNET --resource-group $RG
```

> **Important:** Delete Bastion/jumpbox subnets before running `terraform destroy`,
> otherwise VNet deletion will fail due to subnets not in Terraform state.

## Network Topology

```
VNet (10.0.0.0/16)
├── snet-aks (10.0.0.0/22)          — AKS node pool + internal LB IPs
├── snet-pe (10.0.4.0/24)           — Private endpoints (Event Hubs, KV, Storage)
├── AzureBastionSubnet (10.0.5.0/26) — Azure Bastion (optional, manual)
└── snet-jumpbox (10.0.6.0/24)       — Jumpbox VM (optional, manual)
```

## Terraform Modules (private-specific)

| Module | Purpose |
|--------|---------|
| `modules/private_endpoints/` | Creates Private DNS zones, VNet links, and Private Endpoints for Event Hubs (namespace), Storage (blob), Key Vault (vault). Gated by `count = is_private ? 1 : 0`. |
| `modules/aks/` | Sets `private_cluster_enabled = true`, disables public FQDN |
| `modules/acr/` | Upgrades to Premium SKU (required for private networking features) |
| `modules/networking/` | Creates `snet-pe` subnet for private endpoints |

## CI/CD Differences (private vs public)

| Aspect | Public | Private |
|--------|--------|---------|
| AKS credentials | `az aks get-credentials` | N/A (not reachable) |
| Deploy method | Direct `helm upgrade` | `az aks command invoke` with `--file .` |
| Working directory | repo root | `k8s/` (avoids 1MB secret limit) |
| Ingress created | Yes (Web App Routing) | No (internal LB services instead) |
| Network policies | Allow from `app-routing-system` | Allow from any (VNet-isolated) |
