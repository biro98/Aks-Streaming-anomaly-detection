/*
  Module: aks
  Provisions AKS with public or private control plane.
  Uses azurerm_kubernetes_cluster with OIDC + Workload Identity enabled.
*/

resource "azurerm_kubernetes_cluster" "main" {
  name                = "aks-${var.name_prefix}"
  location            = var.location
  resource_group_name = var.resource_group_name
  dns_prefix          = "aks-${var.name_prefix}"
  kubernetes_version  = var.kubernetes_version

  # ─── Network mode toggle ──────────────────────────
  private_cluster_enabled = var.is_private

  api_server_access_profile {
    authorized_ip_ranges = var.is_private ? [] : (
      length(var.allowed_api_server_cidrs) > 0 ? var.allowed_api_server_cidrs : null
    )
  }

  default_node_pool {
    name                        = "system"
    node_count                  = var.node_count
    vm_size                     = var.node_vm_size
    vnet_subnet_id              = var.aks_subnet_id
    os_disk_size_gb             = 128
    temporary_name_for_rotation = "systemtmp"

    upgrade_settings {
      max_surge = "33%"
    }
  }

  identity {
    type = "SystemAssigned"
  }

  oidc_issuer_enabled       = true
  workload_identity_enabled = true

  network_profile {
    network_plugin    = "azure"
    network_policy    = "calico"
    load_balancer_sku = "standard"
    service_cidr      = "172.16.0.0/16"
    dns_service_ip    = "172.16.0.10"
  }

  oms_agent {
    log_analytics_workspace_id = var.log_analytics_workspace_id
  }

  key_vault_secrets_provider {
    secret_rotation_enabled  = true
    secret_rotation_interval = "2m"
  }

  workload_autoscaler_profile {
    keda_enabled = true
  }

  dynamic "web_app_routing" {
    for_each = var.is_private ? [] : [1]
    content {
      dns_zone_ids = []
    }
  }

  tags = var.tags

  lifecycle {
    ignore_changes = [default_node_pool[0].node_count]
  }
}
