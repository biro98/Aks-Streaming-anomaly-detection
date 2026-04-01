/*
  Module: networking
  Creates VNet, subnets, NSGs. Adapts to public / private mode.
  AVM-aligned: modular, tagged, clear inputs/outputs.
*/

locals {
  subnets = {
    aks = {
      name             = "snet-aks-${var.name_prefix}"
      address_prefixes = ["10.0.0.0/22"]
    }
    endpoints = {
      name             = "snet-pe-${var.name_prefix}"
      address_prefixes = ["10.0.4.0/24"]
    }
  }
}

resource "azurerm_virtual_network" "main" {
  name                = "vnet-${var.name_prefix}"
  location            = var.location
  resource_group_name = var.resource_group_name
  address_space       = var.vnet_address_space
  tags                = var.tags
}

resource "azurerm_subnet" "aks" {
  name                 = local.subnets.aks.name
  resource_group_name  = var.resource_group_name
  virtual_network_name = azurerm_virtual_network.main.name
  address_prefixes     = local.subnets.aks.address_prefixes
}

resource "azurerm_subnet" "endpoints" {
  name                 = local.subnets.endpoints.name
  resource_group_name  = var.resource_group_name
  virtual_network_name = azurerm_virtual_network.main.name
  address_prefixes     = local.subnets.endpoints.address_prefixes
}

resource "azurerm_network_security_group" "aks" {
  name                = "nsg-aks-${var.name_prefix}"
  location            = var.location
  resource_group_name = var.resource_group_name
  tags                = var.tags

  # Public mode: allow Internet HTTP/HTTPS for web_app_routing ingress
  dynamic "security_rule" {
    for_each = var.is_private ? [] : [1]
    content {
      name                       = "AllowHTTPInbound"
      priority                   = 100
      direction                  = "Inbound"
      access                     = "Allow"
      protocol                   = "Tcp"
      source_port_range          = "*"
      destination_port_range     = "80"
      source_address_prefix      = "Internet"
      destination_address_prefix = "*"
    }
  }

  dynamic "security_rule" {
    for_each = var.is_private ? [] : [1]
    content {
      name                       = "AllowHTTPSInbound"
      priority                   = 110
      direction                  = "Inbound"
      access                     = "Allow"
      protocol                   = "Tcp"
      source_port_range          = "*"
      destination_port_range     = "443"
      source_address_prefix      = "Internet"
      destination_address_prefix = "*"
    }
  }
}

resource "azurerm_subnet_network_security_group_association" "aks" {
  subnet_id                 = azurerm_subnet.aks.id
  network_security_group_id = azurerm_network_security_group.aks.id
}
