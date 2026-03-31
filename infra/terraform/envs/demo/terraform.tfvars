# Demo environment — hardened public or private
subscription_id = "" # set via CI secret or override
project_name    = "aks-stream"
environment     = "demo"
location        = "westeurope"
network_mode    = "public"
domain_mode     = "manufacturing"

aks_node_count         = 3
aks_node_vm_size       = "Standard_D4s_v5"
aks_kubernetes_version = "1.33"

eventhub_sku             = "Standard"
eventhub_partition_count = 8
eventhub_retention_days  = 7

tags = {
  cost_center = "csa-demo"
}
