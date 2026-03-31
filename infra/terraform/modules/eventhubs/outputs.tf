output "namespace_id" { value = azurerm_eventhub_namespace.main.id }
output "namespace_name" { value = azurerm_eventhub_namespace.main.name }
output "eventhub_name" { value = azurerm_eventhub.events.name }
output "namespace_fqdn" {
  value = "${azurerm_eventhub_namespace.main.name}.servicebus.windows.net"
}
