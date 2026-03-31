# Dev environment — public mode default
subscription_id = "" # set via CI secret or override
project_name    = "aks-stream"
environment     = "dev"
location        = "westeurope"
network_mode    = "public"
domain_mode     = "manufacturing"

aks_node_count         = 2
aks_node_vm_size       = "Standard_D4s_v5"
aks_kubernetes_version = "1.33"

eventhub_sku             = "Standard"
eventhub_partition_count = 4
eventhub_retention_days  = 3

tags = {
  cost_center = "demo"
}
