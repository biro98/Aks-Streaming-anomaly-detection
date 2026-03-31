/*
  Module: workload_identity
  Creates a User-Assigned Managed Identity + Federated Credential for
  Kubernetes service accounts via Entra Workload ID.
  One identity per logical service.
*/

resource "azurerm_user_assigned_identity" "svc" {
  for_each            = { for s in var.services : s.name => s }
  name                = "id-${var.name_prefix}-${each.key}"
  location            = var.location
  resource_group_name = var.resource_group_name
  tags                = var.tags
}

resource "azurerm_federated_identity_credential" "svc" {
  for_each                  = { for s in var.services : s.name => s }
  name                      = each.key
  user_assigned_identity_id = azurerm_user_assigned_identity.svc[each.key].id
  audience                  = ["api://AzureADTokenExchange"]
  issuer                    = var.aks_oidc_issuer_url
  subject                   = "system:serviceaccount:${each.value.namespace}:${each.value.service_account}"
}

# KEDA operator runs as kube-system:keda-operator and needs to authenticate
# as the stream-consumer identity to read Event Hubs metrics and checkpoint blobs.
resource "azurerm_federated_identity_credential" "keda_operator" {
  name                      = "keda-operator"
  user_assigned_identity_id = azurerm_user_assigned_identity.svc["stream-consumer"].id
  audience                  = ["api://AzureADTokenExchange"]
  issuer                    = var.aks_oidc_issuer_url
  subject                   = "system:serviceaccount:kube-system:keda-operator"
}
