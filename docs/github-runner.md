# GitHub Self-Hosted Runner

## Purpose

A self-hosted GitHub Actions runner is **required for all deployment modes** because
GitHub-hosted runners are disabled for this enterprise repository. The runner handles:
- Terraform operations that need Azure RBAC and network access
- Docker builds that push to ACR
- `kubectl`/`helm` commands to deploy to AKS

For **private mode** specifically, the runner must also have VNet connectivity to
reach the private AKS API server and private endpoints.

## VM Specification

| Property     | Value                               |
| ------------ | ----------------------------------- |
| Name         | `vm-gh-runner-aks-stream-001`      |
| Size         | `Standard_D2s_v5`                  |
| OS           | Ubuntu 24.04 LTS                    |
| Location     | West Europe                         |
| Admin user   | `runner`                            |
| Resource group | `rg-gh-runner-aks-streaming-anomaly-detection` |

## Installed Tools (via cloud-init)

- Terraform 1.14.5
- Azure CLI
- Docker CE
- kubectl 1.31
- Helm 3
- Node.js / npm
- GitHub Actions Runner 2.323.0

## Create / Manage

```powershell
# Create the runner VM
.\runner\create-runner-vm.ps1

# Stop (deallocate) — saves compute cost
.\runner\create-runner-vm.ps1 -Action stop

# Start again
.\runner\create-runner-vm.ps1 -Action start

# Delete entirely
.\runner\create-runner-vm.ps1 -Action delete
```

## Labels

The runner registers with labels: `self-hosted, linux, x64, aks-streaming-anomaly-detection`

Workflows target these labels:
```yaml
runs-on: [self-hosted, linux, x64, aks-streaming-anomaly-detection]
```

## Troubleshooting

```bash
# SSH into the runner VM
ssh runner@<VM_PUBLIC_IP>

# Check runner service status
sudo systemctl status actions.runner.*

# View runner logs
journalctl -u actions.runner.* --since "1 hour ago"

# Re-register (get new token first)
cd /home/runner/actions-runner
./config.sh remove --token <REMOVE_TOKEN>
./config.sh --url https://github.com/<owner>/<repo> --token <NEW_TOKEN> --name gh-aks-streaming-anomaly-detection --labels self-hosted,linux,x64,aks-streaming-anomaly-detection --unattended --replace
sudo ./svc.sh install runner
sudo ./svc.sh start
```
