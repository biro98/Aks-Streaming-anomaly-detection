# ADR-001: Network Mode Toggle

## Status
Accepted

## Context
The platform needs to work in both public (demo/dev) and private (production-like) network configurations. Maintaining two separate Terraform configurations would be error-prone.

## Decision
A single `network_mode` variable (`public` | `private`) drives all network-related settings across Terraform, Helm values, and CI/CD workflows. A derived `is_private` boolean local controls individual resource settings.

## Consequences
- **Positive**: One codebase, one set of modules, one CI pipeline.
- **Positive**: Easy to demo both modes.
- **Negative**: Some conditional complexity in modules (`count` / ternary expressions).
---

# ADR-002: Workload Identity Over Connection Strings

## Status
Accepted

## Context
Services need to authenticate to Event Hubs, Storage, and Key Vault. Options: connection strings in secrets, managed identity, workload identity.

## Decision
Use Azure Workload Identity with federated OIDC credentials on user-assigned managed identities. Each service gets its own identity with least-privilege RBAC.

## Consequences
- **Positive**: No secrets to rotate or store.
- **Positive**: Each service has its own identity for audit trails.
- **Negative**: Requires OIDC issuer on AKS and federated credential setup.
---

# ADR-003: KEDA for Event-Driven Autoscaling

## Status
Accepted

## Context
The stream-consumer must scale with Event Hubs lag. Options: HPA on CPU, custom metrics adapter, KEDA.

## Decision
Use KEDA with the `azure-eventhub` trigger and pod identity authentication.

## Consequences
- **Positive**: Native Event Hubs lag-based scaling.
- **Positive**: Scale to zero when idle (cost savings in dev).
- **Negative**: Additional KEDA operator to manage on the cluster.
---

# ADR-004: React Dashboard Over Streamlit

## Status
Accepted

## Context
A lightweight operator dashboard was needed. Streamlit was considered but ruled out in favour of a React SPA.

## Decision
Use React + Vite + TypeScript with an NGINX reverse proxy to the inference API.

## Consequences
- **Positive**: Static build, tiny container, fast startup.
- **Positive**: No Python runtime dependency for the dashboard.
- **Negative**: Requires Node.js toolchain for builds.
