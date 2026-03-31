/*
  Module: keyvault
  Azure Key Vault with RBAC auth, purge protection.
*/

resource "azurerm_key_vault" "main" {
  name                          = "kv-${var.name_prefix}"
  location                      = var.location
  resource_group_name           = var.resource_group_name
  tenant_id                     = var.tenant_id
  sku_name                      = "standard"
  purge_protection_enabled      = true
  soft_delete_retention_days    = 7
  rbac_authorization_enabled    = true
  public_network_access_enabled = !var.is_private
  tags                          = var.tags
}
