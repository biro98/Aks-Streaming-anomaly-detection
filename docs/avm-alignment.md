# AVM Alignment

## Azure Verified Modules (AVM)

This project uses custom Terraform modules that follow AVM conventions where applicable:

| Module               | AVM-Equivalent Reference          | Notes                                      |
| -------------------- | --------------------------------- | ------------------------------------------ |
| `modules/networking` | `avm-res-network-virtualnetwork`  | Simplified: VNet + 2 subnets + NSG         |
| `modules/aks`        | `avm-res-containerservice-managedcluster` | Custom: includes KEDA, workload identity, Calico |
| `modules/acr`        | `avm-res-containerregistry-registry` | Custom: includes AcrPull role assignment   |
| `modules/eventhubs`  | `avm-res-eventhub-namespace`      | Custom: includes hub + DLQ hub + CG        |
| `modules/storage`    | `avm-res-storage-storageaccount`  | Custom: ADLS Gen2 with multiple containers |
| `modules/keyvault`   | `avm-res-keyvault-vault`          | Custom: RBAC-mode, purge protection        |
| `modules/monitoring` | `avm-res-operationalinsights-workspace` | Custom: workspace + App Insights       |
| `modules/workload_identity` | N/A                        | Custom: managed identities + fed creds     |

## Conventions Followed

1. **Naming**: Resources use `${var.name_prefix}-<type>-<location_short>-<instance>` pattern
2. **Tagging**: All resources receive `var.tags` merged with computed `base_tags`
3. **File structure**: Each module uses the standard 3-file layout: `main.tf` (resources and locals), `variables.tf` (inputs), `outputs.tf` (outputs)
4. **Outputs**: Each module exposes `id`, `name`, and resource-specific identifiers
5. **Variables**: Typed with `description`, `default`, and `validation` blocks where useful
6. **Network toggle**: `is_private` local drives public/private for every module
7. **Provider auth**: `storage_use_azuread = true` on the azurerm provider enables Azure AD authentication for storage data-plane operations, required when `shared_access_key_enabled = false`

## Why Custom Instead of AVM Source Modules

- The project needs tight integration between modules (e.g., AKS + KEDA + workload identity)
- AVM modules add significant complexity for a demo-sized project
- Custom modules are easier to reason about for the demo walkthrough
- When moving to production, consider replacing with AVM source modules
