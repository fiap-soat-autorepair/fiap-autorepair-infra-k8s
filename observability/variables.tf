variable "new_relic_account_id" {
  description = "Id da conta do New Relic (variável NEW_RELIC_ACCOUNT_ID da organização)."
  type        = number
}

variable "new_relic_region" {
  description = "Região da conta do New Relic: US ou EU."
  type        = string
  default     = "US"
}

variable "alert_email" {
  description = "E-mail que recebe os alertas (variável ALERT_EMAIL da organização)."
  type        = string
}

variable "environments" {
  description = "Ambientes com dashboard próprio. Alertas e uptime só existem para produção."
  type        = set(string)
  default     = ["hom", "prod"]
}

variable "cluster_name" {
  description = "Nome do cluster AKS, como o agente do New Relic o reporta."
  type        = string
  default     = "aks-autorepair"
}

variable "gateway_resource_group_name" {
  description = "Resource group do API Management."
  type        = string
  default     = "rg-autorepair-aks"
}

variable "new_relic_api_key" {
  description = "User API key do New Relic (NRAK-..., segredo NEW_RELIC_API_KEY). Não é a license key de ingestão."
  type        = string
  sensitive   = true
}
