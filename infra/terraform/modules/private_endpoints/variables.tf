variable "name_prefix" { type = string }
variable "location" { type = string }
variable "resource_group_name" { type = string }
variable "vnet_id" { type = string }
variable "subnet_id" { type = string }
variable "tags" { type = map(string) }

variable "endpoints" {
  description = "Map of private endpoints to create"
  type = map(object({
    resource_id      = string
    subresource_name = string   # e.g. "namespace", "blob", "vault"
    dns_zone_name    = string   # e.g. "privatelink.servicebus.windows.net"
  }))
}
