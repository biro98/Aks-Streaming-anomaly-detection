# ─── Outputs ──────────────────────────────────────────
output "resource_group_name" { value = azurerm_resource_group.main.name }
output "aks_cluster_name" { value = module.aks.cluster_name }
output "aks_cluster_fqdn" { value = module.aks.cluster_fqdn }
output "acr_login_server" { value = module.acr.acr_login_server }
output "eventhub_namespace" { value = module.eventhubs.namespace_name }
output "eventhub_fqdn" { value = module.eventhubs.namespace_fqdn }
output "storage_account_name" { value = module.storage.storage_account_name }
output "keyvault_uri" { value = module.keyvault.keyvault_uri }
output "appinsights_connection_string" {
  value     = module.monitoring.appinsights_connection_string
  sensitive = true
}

output "workload_identity_client_ids" {
  value = { for k, v in module.workload_identity.identities : k => v.client_id }
}

output "network_mode" { value = var.network_mode }
output "domain_mode" { value = var.domain_mode }
