# Threat Model

## System Boundary

The system runs on AKS with Azure PaaS backing services. All inter-service communication is cluster-internal. External access is via NGINX Ingress.

## Assets

| Asset                  | Classification | Location         |
| ---------------------- | -------------- | ---------------- |
| Sensor / Tx telemetry  | Internal       | Event Hubs, Blob |
| Anomaly scores         | Internal       | Blob Storage     |
| ML model artefacts     | Internal       | Container images |
| Service credentials    | Secret         | Workload Identity|
| Terraform state        | Secret         | Storage (AAD)    |

## Threats & Mitigations

### T1: Unauthorized API access
- **Risk**: External user calls `/score` directly.
- **Mitigation**: Network Policies restrict ingress to anomaly-inference-api from stream-consumer and dashboard only. NGINX Ingress rate-limits external traffic.

### T2: Event Hubs credential leakage
- **Risk**: Event Hubs connection string exposed.
- **Mitigation**: No connection strings exist. All services use Workload Identity (OIDC federated credentials on managed identities). No secrets in pods.

### T3: Container image supply chain
- **Risk**: Compromised base image.
- **Mitigation**: Images use `python:3.12-slim` / `node:22-alpine` from Docker Hub official images. ACR has admin access disabled. AcrPull RBAC restricts image pulls to the AKS kubelet identity.

### T4: Terraform state tampering
- **Risk**: Attacker modifies state to redirect resources.
- **Mitigation**: State stored in Azure Storage with AAD auth only (`allow_shared_key_access = false`). RBAC limits access to the SP and admin user.

### T5: Lateral movement in cluster
- **Risk**: Compromised pod accesses other services.
- **Mitigation**: Calico network policies with default-deny-ingress. Each service has a dedicated service account and managed identity. RBAC is least-privilege per service.

### T6: Private endpoint bypass
- **Risk**: In private mode, services accessed via public endpoints.
- **Mitigation**: `public_network_access = false` on all PaaS services when `network_mode = "private"`. NSG rules restrict outbound to Azure services only.

### T7: CI/CD pipeline compromise
- **Risk**: Malicious PR injects code that runs in the pipeline.
- **Mitigation**: Branch protection requires 1 approving review and passing status checks. Terraform apply requires the `production` environment gate. OIDC tokens are scoped per branch/PR/environment.

## Residual Risks

- Dashboard has no authentication (operator-only tool, accessed via VPN in private mode).
- Model drift detection is not automated — periodic retraining is manual.
