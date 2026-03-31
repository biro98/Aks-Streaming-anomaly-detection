variable "name_prefix" { type = string }
variable "location" { type = string }
variable "resource_group_name" { type = string }
variable "is_private" { type = bool }
variable "sku" { type = string }
variable "partition_count" { type = number }
variable "retention_days" { type = number }
variable "tags" { type = map(string) }
