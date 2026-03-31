output "identities" {
  value = {
    for k, v in azurerm_user_assigned_identity.svc : k => {
      id           = v.id
      client_id    = v.client_id
      principal_id = v.principal_id
    }
  }
}
