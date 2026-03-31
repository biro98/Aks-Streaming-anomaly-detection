/*
  Root composition — wires all modules together.
  The network_mode variable drives public vs private across every module.
*/

data "azurerm_client_config" "current" {}

# ─── Resource Group ──────────────────────────────────
resource "azurerm_resource_group" "main" {
  name     = "rg-${local.name_prefix}-001"
  location = var.location
  tags     = local.base_tags
}

# ─── Networking ──────────────────────────────────────
module "networking" {
  source              = "./modules/networking"
  name_prefix         = local.name_prefix
  location            = var.location
  resource_group_name = azurerm_resource_group.main.name
  is_private          = local.is_private
  tags                = local.base_tags
}

# ─── Monitoring ──────────────────────────────────────
module "monitoring" {
  source              = "./modules/monitoring"
  name_prefix         = local.name_prefix
  location            = var.location
  resource_group_name = azurerm_resource_group.main.name
  tags                = local.base_tags
}

# ─── Key Vault ───────────────────────────────────────
module "keyvault" {
  source              = "./modules/keyvault"
  name_prefix         = local.name_prefix
  location            = var.location
  resource_group_name = azurerm_resource_group.main.name
  is_private          = local.is_private
  tenant_id           = data.azurerm_client_config.current.tenant_id
  tags                = local.base_tags
}

# ─── AKS ─────────────────────────────────────────────
module "aks" {
  source                     = "./modules/aks"
  name_prefix                = local.name_prefix
  location                   = var.location
  resource_group_name        = azurerm_resource_group.main.name
  is_private                 = local.is_private
  kubernetes_version         = var.aks_kubernetes_version
  node_count                 = var.aks_node_count
  node_vm_size               = var.aks_node_vm_size
  aks_subnet_id              = module.networking.aks_subnet_id
  log_analytics_workspace_id = module.monitoring.log_analytics_workspace_id
  allowed_api_server_cidrs   = var.allowed_api_server_cidrs
  tags                       = local.base_tags
}

# ─── ACR ─────────────────────────────────────────────
module "acr" {
  source                  = "./modules/acr"
  name_prefix             = local.name_prefix
  location                = var.location
  resource_group_name     = azurerm_resource_group.main.name
  is_private              = local.is_private
  aks_kubelet_identity_id = module.aks.kubelet_identity_object_id
  tags                    = local.base_tags
}

# ─── Event Hubs ──────────────────────────────────────
module "eventhubs" {
  source              = "./modules/eventhubs"
  name_prefix         = local.name_prefix
  location            = var.location
  resource_group_name = azurerm_resource_group.main.name
  is_private          = local.is_private
  sku                 = var.eventhub_sku
  partition_count     = var.eventhub_partition_count
  retention_days      = var.eventhub_retention_days
  tags                = local.base_tags
}

# ─── Storage ─────────────────────────────────────────
module "storage" {
  source              = "./modules/storage"
  name_prefix         = local.name_prefix
  location            = var.location
  resource_group_name = azurerm_resource_group.main.name
  is_private          = local.is_private
  tags                = local.base_tags
}

# ─── Workload Identity ───────────────────────────────
module "workload_identity" {
  source              = "./modules/workload_identity"
  name_prefix         = local.name_prefix
  location            = var.location
  resource_group_name = azurerm_resource_group.main.name
  aks_oidc_issuer_url = module.aks.oidc_issuer_url
  tags                = local.base_tags
}

# ─── Private Endpoints (only in private mode) ────────
module "private_endpoints" {
  source              = "./modules/private_endpoints"
  count               = local.is_private ? 1 : 0
  name_prefix         = local.name_prefix
  location            = var.location
  resource_group_name = azurerm_resource_group.main.name
  vnet_id             = module.networking.vnet_id
  subnet_id           = module.networking.endpoints_subnet_id
  tags                = local.base_tags

  endpoints = {
    eventhubs = {
      resource_id      = module.eventhubs.namespace_id
      subresource_name = "namespace"
      dns_zone_name    = "privatelink.servicebus.windows.net"
    }
    storage-blob = {
      resource_id      = module.storage.storage_account_id
      subresource_name = "blob"
      dns_zone_name    = "privatelink.blob.core.windows.net"
    }
    keyvault = {
      resource_id      = module.keyvault.keyvault_id
      subresource_name = "vault"
      dns_zone_name    = "privatelink.vaultcore.azure.net"
    }
  }
}

# ─── RBAC — give workload identities least-privilege ─
# AKS cluster identity → Network Contributor on VNet (required for internal LBs)
resource "azurerm_role_assignment" "aks_network_contributor" {
  scope                = module.networking.vnet_id
  role_definition_name = "Network Contributor"
  principal_id         = module.aks.cluster_identity_principal_id
}

# Event Generator → Event Hubs Data Sender
resource "azurerm_role_assignment" "generator_eventhub_sender" {
  scope                = module.eventhubs.namespace_id
  role_definition_name = "Azure Event Hubs Data Sender"
  principal_id         = module.workload_identity.identities["event-generator"].principal_id
}

# Stream Consumer → Event Hubs Data Receiver
resource "azurerm_role_assignment" "consumer_eventhub_receiver" {
  scope                = module.eventhubs.namespace_id
  role_definition_name = "Azure Event Hubs Data Receiver"
  principal_id         = module.workload_identity.identities["stream-consumer"].principal_id
}

# Stream Consumer → Storage Blob Data Contributor
resource "azurerm_role_assignment" "consumer_storage" {
  scope                = module.storage.storage_account_id
  role_definition_name = "Storage Blob Data Contributor"
  principal_id         = module.workload_identity.identities["stream-consumer"].principal_id
}

# Alerting Service → Storage Blob Data Contributor (for alert persistence)
resource "azurerm_role_assignment" "alerting_storage" {
  scope                = module.storage.storage_account_id
  role_definition_name = "Storage Blob Data Contributor"
  principal_id         = module.workload_identity.identities["alerting-service"].principal_id
}

# All services → Key Vault Secrets User
resource "azurerm_role_assignment" "kv_secrets" {
  for_each             = module.workload_identity.identities
  scope                = module.keyvault.keyvault_id
  role_definition_name = "Key Vault Secrets User"
  principal_id         = each.value.principal_id
}

# Deploying user → Key Vault Admin (for secret writes during bootstrap)
resource "azurerm_role_assignment" "kv_admin" {
  scope                = module.keyvault.keyvault_id
  role_definition_name = "Key Vault Administrator"
  principal_id         = data.azurerm_client_config.current.object_id
}
