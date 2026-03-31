variable "name_prefix" { type = string }
variable "location" { type = string }
variable "resource_group_name" { type = string }
variable "is_private" { type = bool }
variable "aks_kubelet_identity_id" { type = string }
variable "tags" { type = map(string) }
