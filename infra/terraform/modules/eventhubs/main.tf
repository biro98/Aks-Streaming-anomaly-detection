/*
  Module: eventhubs
  Event Hubs namespace + hub for event ingestion.
*/

resource "azurerm_eventhub_namespace" "main" {
  name                          = "evhns-${var.name_prefix}"
  location                      = var.location
  resource_group_name           = var.resource_group_name
  sku                           = var.sku
  capacity                      = 1
  public_network_access_enabled = !var.is_private
  tags                          = var.tags
}

resource "azurerm_eventhub" "events" {
  name              = "events"
  namespace_id      = azurerm_eventhub_namespace.main.id
  partition_count   = var.partition_count
  message_retention = var.retention_days
}

resource "azurerm_eventhub_consumer_group" "stream_consumer" {
  name                = "stream-consumer"
  namespace_name      = azurerm_eventhub_namespace.main.name
  eventhub_name       = azurerm_eventhub.events.name
  resource_group_name = var.resource_group_name
}

resource "azurerm_eventhub" "deadletter" {
  name              = "dead-letter"
  namespace_id      = azurerm_eventhub_namespace.main.id
  partition_count   = 2
  message_retention = var.retention_days
}
