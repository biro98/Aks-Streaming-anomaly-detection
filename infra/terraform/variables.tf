# ─── Core ──────────────────────────────────────────────
variable "subscription_id" {
  type        = string
  description = "Azure subscription ID"
}

variable "project_name" {
  type        = string
  default     = "aks-stream"
  description = "Short project slug used in resource naming"
}

variable "environment" {
  type        = string
  default     = "dev"
  description = "Environment name: dev | demo"
  validation {
    condition     = contains(["dev", "demo"], var.environment)
    error_message = "environment must be dev or demo."
  }
}

variable "location" {
  type        = string
  default     = "westeurope"
  description = "Azure region for all resources"
}

# ─── Deployment mode toggles ──────────────────────────
variable "network_mode" {
  type        = string
  default     = "public"
  description = "Network deployment mode: public | private"
  validation {
    condition     = contains(["public", "private"], var.network_mode)
    error_message = "network_mode must be public or private."
  }
}

variable "domain_mode" {
  type        = string
  default     = "manufacturing"
  description = "Domain mode: manufacturing | finance"
  validation {
    condition     = contains(["manufacturing", "finance"], var.domain_mode)
    error_message = "domain_mode must be manufacturing or finance."
  }
}

# ─── AKS ───────────────────────────────────────────────
variable "aks_node_count" {
  type    = number
  default = 2
}

variable "aks_node_vm_size" {
  type    = string
  default = "Standard_D4s_v5"
}

variable "aks_kubernetes_version" {
  type    = string
  default = "1.33"
}

variable "allowed_api_server_cidrs" {
  type        = list(string)
  default     = []
  description = "CIDRs allowed to reach AKS API server (public mode). Empty = unrestricted."
}

# ─── Event Hubs ────────────────────────────────────────
variable "eventhub_sku" {
  type    = string
  default = "Standard"
}

variable "eventhub_partition_count" {
  type    = number
  default = 4
}

variable "eventhub_retention_days" {
  type    = number
  default = 7
}

# ─── Tags ──────────────────────────────────────────────
variable "tags" {
  type    = map(string)
  default = {}
}

# ─── Derived locals ───────────────────────────────────
locals {
  is_private = var.network_mode == "private"

  base_tags = merge(var.tags, {
    project      = var.project_name
    environment  = var.environment
    network_mode = var.network_mode
    domain_mode  = var.domain_mode
    managed_by   = "terraform"
  })

  # Short location code for naming
  location_short = lookup({
    "westeurope"  = "weu"
    "northeurope" = "neu"
    "eastus"      = "eus"
    "eastus2"     = "eus2"
    "westus2"     = "wus2"
  }, var.location, substr(replace(var.location, " ", ""), 0, 4))

  name_prefix = "${var.project_name}-${var.environment}-${local.location_short}"
}
