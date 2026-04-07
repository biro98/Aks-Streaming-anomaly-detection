# Public Deployment Guide

## Prerequisites

- Azure CLI (`az`) authenticated
- GitHub CLI (`gh`) authenticated
- Terraform >= 1.9
- Docker
- kubectl
- Helm 3
- Python 3.12 + uv

## Step 1: Bootstrap Terraform State & OIDC

```powershell
.\scripts\bootstrap.ps1
```

This creates:
- Storage account for Terraform state
- Entra ID app + service principal with OIDC federated credentials
- RBAC role assignments (Contributor, Storage Blob Data Contributor, User Access Administrator)
- GitHub repository secrets

## Step 2: Terraform Init + Plan + Apply

> **Note:** The azurerm provider is configured with `storage_use_azuread = true` to
> support storage accounts where shared key access is disabled (enforced by Azure
> policy in many subscriptions). This means your user/SP must have **Storage Blob
> Data Contributor** on the storage account — the bootstrap script assigns this
> automatically.

> **AKS version:** The default Kubernetes version is `1.33`. If your region requires
> a different version, update `aks_kubernetes_version` in your tfvars file. Check
> available versions with `az aks get-versions --location <region> -o table`.

```bash
cd infra/terraform
terraform init -backend-config=backend.tfbackend
terraform plan -var-file=envs/dev/terraform.tfvars -out=tfplan
terraform apply tfplan
```

## Step 3: Train Models

```bash
python scripts/train_models.py --domain=all
```

## Step 4: Build & Push Docker Images

> **Important:** Use `--platform linux/amd64 --provenance=false` to ensure images
> are built for the correct architecture (AKS nodes are AMD64) and produce standard
> Docker manifests. Without these flags, ARM-based build machines will produce images
> that fail with `exec format error`, and Docker Desktop BuildKit will generate OCI
> attestation manifests causing `ImagePullBackOff`.

```bash
ACR_NAME=$(terraform -chdir=infra/terraform output -raw acr_login_server | cut -d. -f1)
az acr login --name $ACR_NAME

for svc in event-generator stream-consumer anomaly-inference-api alerting-service dashboard; do
  docker build --platform linux/amd64 --provenance=false -t "${ACR_NAME}.azurecr.io/${svc}:latest" -f "services/${svc}/Dockerfile" .
  docker push "${ACR_NAME}.azurecr.io/${svc}:latest"
done
```

## Step 5: Deploy to AKS

The Helm chart requires workload identity client IDs and KEDA event-driven
autoscaling configuration from Terraform outputs. KEDA is enabled on the AKS
cluster via Terraform (`workload_autoscaler_profile.keda_enabled = true`).

```bash
AKS_RG=$(terraform -chdir=infra/terraform output -raw resource_group_name)
AKS_NAME=$(terraform -chdir=infra/terraform output -raw aks_cluster_name)
az aks get-credentials --resource-group $AKS_RG --name $AKS_NAME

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

## Step 6: Verify

```bash
# All pods should be Running (KEDA auto-scales stream-consumer based on EventHub lag)
kubectl -n aks-stream get pods

# Confirm HPA is active for anomaly-inference-api and alerting-service
kubectl -n aks-stream get hpa

# Confirm model loading
kubectl -n aks-stream logs -l app.kubernetes.io/name=anomaly-inference-api --tail=20

# Get the ingress public IP (provisioned by the Web App Routing add-on)
kubectl -n aks-stream get ingress aks-stream-ingress -o jsonpath='{.status.loadBalancer.ingress[0].ip}'

# Health checks via ingress
curl http://<INGRESS-IP>/api/health     # → {"status":"ok"}
curl http://<INGRESS-IP>/api/status     # → live metrics JSON
```

## Step 7: Access the Dashboard

The AKS cluster uses the **Web App Routing add-on** (managed NGINX ingress controller)
provisioned by Terraform. No manual ingress controller installation is needed.

The ingress routes:
- `http://<INGRESS-IP>/` → Dashboard (React SPA with real-time monitoring charts)
- `http://<INGRESS-IP>/api/*` → Anomaly Inference API (path rewritten: `/api/health` → `/health`)

```bash
# Get the external IP
INGRESS_IP=$(kubectl -n aks-stream get ingress aks-stream-ingress -o jsonpath='{.status.loadBalancer.ingress[0].ip}')
echo "Dashboard: http://$INGRESS_IP"
echo "API:       http://$INGRESS_IP/api/health"
```

Open `http://<INGRESS-IP>` in your browser to see the monitoring dashboard.

**Fallback (port-forward)** — useful if the ingress IP is not reachable (VPN, firewall):
```bash
kubectl -n aks-stream port-forward svc/dashboard 8080:80
# Then open http://localhost:8080
```

## CI/CD

Once the PR merges to `main`:
1. **Terraform** workflow runs automatically (init → validate → plan → apply) — creates all Azure resources
2. **Docker Build** workflow triggers after Terraform succeeds — builds and pushes all 5 service images to ACR
3. **Deploy** workflow (manual dispatch) — run it from GitHub Actions to deploy to AKS with your chosen `network_mode` and `domain_mode`

> **Note:** All workflows run on a self-hosted runner. Ensure the runner VM is
> started before merging (`.\runner\create-runner-vm.ps1 -Action start`).
