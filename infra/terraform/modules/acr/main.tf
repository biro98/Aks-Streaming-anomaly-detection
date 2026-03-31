/*
  Module: acr
  Azure Container Registry with admin disabled, AKS pull role.
*/

locals {
  acr_name = replace("cr${var.name_prefix}", "-", "")
}

resource "azurerm_container_registry" "main" {
  name                          = local.acr_name
  resource_group_name           = var.resource_group_name
  location                      = var.location
  sku                           = var.is_private ? "Premium" : "Standard"
  admin_enabled                 = false
  public_network_access_enabled = true # Runner pushes from outside VNet
  tags                          = var.tags
}

resource "azurerm_role_assignment" "aks_acr_pull" {
  scope                = azurerm_container_registry.main.id
  role_definition_name = "AcrPull"
  principal_id         = var.aks_kubelet_identity_id
}
