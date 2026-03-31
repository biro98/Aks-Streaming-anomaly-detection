provider "azurerm" {
  features {
    key_vault {
      purge_soft_delete_on_destroy = false
    }
    resource_group {
      prevent_deletion_if_contains_resources = false
    }
  }
  use_oidc            = true
  storage_use_azuread = true
  subscription_id     = var.subscription_id
}

provider "azapi" {
  use_oidc = true
}
