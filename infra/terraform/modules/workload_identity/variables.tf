variable "name_prefix" { type = string }
variable "location" { type = string }
variable "resource_group_name" { type = string }
variable "aks_oidc_issuer_url" { type = string }
variable "tags" { type = map(string) }

variable "services" {
  type = list(object({
    name            = string
    namespace       = string
    service_account = string
  }))
  default = [
    { name = "event-generator", namespace = "aks-stream", service_account = "event-generator" },
    { name = "stream-consumer", namespace = "aks-stream", service_account = "stream-consumer" },
    { name = "anomaly-inference-api", namespace = "aks-stream", service_account = "anomaly-inference-api" },
    { name = "alerting-service", namespace = "aks-stream", service_account = "alerting-service" },
  ]
}
