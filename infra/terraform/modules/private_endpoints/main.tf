/*
  Module: private_endpoints
  Creates Private DNS Zones, VNet links, and Private Endpoints
  for services that disable public network access in private mode.
*/

# ─── Private DNS Zones (deduplicated by zone name) ───
locals {
  # Multiple endpoints may share the same DNS zone (e.g. blob + dfs both use storage).
  # Deduplicate by zone name.
  dns_zones        = { for k, v in var.endpoints : v.dns_zone_name => v.dns_zone_name... }
  unique_dns_zones = keys(local.dns_zones)
}

resource "azurerm_private_dns_zone" "zones" {
  for_each            = toset(local.unique_dns_zones)
  name                = each.value
  resource_group_name = var.resource_group_name
  tags                = var.tags
}

resource "azurerm_private_dns_zone_virtual_network_link" "links" {
  for_each              = toset(local.unique_dns_zones)
  name                  = "link-${replace(each.value, ".", "-")}"
  resource_group_name   = var.resource_group_name
  private_dns_zone_name = azurerm_private_dns_zone.zones[each.value].name
  virtual_network_id    = var.vnet_id
  registration_enabled  = false
  tags                  = var.tags
}

# ─── Private Endpoints ───────────────────────────────
resource "azurerm_private_endpoint" "endpoints" {
  for_each            = var.endpoints
  name                = "pe-${var.name_prefix}-${each.key}"
  location            = var.location
  resource_group_name = var.resource_group_name
  subnet_id           = var.subnet_id
  tags                = var.tags

  private_service_connection {
    name                           = "psc-${each.key}"
    private_connection_resource_id = each.value.resource_id
    is_manual_connection           = false
    subresource_names              = [each.value.subresource_name]
  }

  private_dns_zone_group {
    name                 = "dns-${each.key}"
    private_dns_zone_ids = [azurerm_private_dns_zone.zones[each.value.dns_zone_name].id]
  }
}
