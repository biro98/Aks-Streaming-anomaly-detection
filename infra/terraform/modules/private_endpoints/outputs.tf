output "private_endpoint_ids" {
  value = { for k, v in azurerm_private_endpoint.endpoints : k => v.id }
}

output "private_dns_zone_ids" {
  value = { for k, v in azurerm_private_dns_zone.zones : k => v.id }
}
