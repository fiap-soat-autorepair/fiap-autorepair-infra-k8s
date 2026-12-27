variable "location" {
  description = "Região dos recursos."
  type        = string
  default     = "brazilsouth"
}

variable "prefix" {
  description = "Prefixo dos nomes dos recursos."
  type        = string
  default     = "autorepair"
}

variable "environments" {
  description = "Ambientes que dividem o cluster, cada um no seu namespace (criado pelo deploy da API)."
  type        = set(string)
  default     = ["hom", "prod"]
}

variable "shared_resource_group_name" {
  description = "Resource group criado pelo bootstrap, onde fica o Key Vault compartilhado."
  type        = string
}

variable "key_vault_name" {
  description = "Key Vault compartilhado criado pelo bootstrap."
  type        = string
}

variable "node_vm_size" {
  description = "Tamanho das VMs do pool de nós. 2 vCPUs: com o máximo de 2 nós, cabe na cota de 4 vCPUs por família."
  type        = string
  default     = "Standard_B2s"
}

variable "node_min_count" {
  description = "Mínimo de nós do autoscaler."
  type        = number
  default     = 1
}

variable "node_max_count" {
  description = "Máximo de nós do autoscaler."
  type        = number
  default     = 2
}

variable "new_relic_license_key" {
  description = "License key (ingest) do New Relic. Vazia, o agente do cluster não é instalado e o export OTLP das aplicações fica sem cabeçalho."
  type        = string
  default     = ""
  sensitive   = true
}

variable "new_relic_otlp_endpoint" {
  description = "Endpoint OTLP do New Relic (conta US; a conta EU usa https://otlp.eu01.nr-data.net:4318)."
  type        = string
  default     = "https://otlp.nr-data.net:4318"
}

variable "apim_publisher_name" {
  description = "Nome do publicador do API Management (aparece só no portal da Azure)."
  type        = string
  default     = "FIAP SOAT AutoRepair"
}

variable "apim_publisher_email" {
  description = "E-mail do publicador do API Management, obrigatório para a Azure. Vem da variável APIM_PUBLISHER_EMAIL da organização."
  type        = string
}

variable "jwt_issuer" {
  description = "Issuer dos tokens emitidos pela API e pela function (Jwt__Issuer)."
  type        = string
  default     = "Fiap.Workshop"
}

variable "jwt_audience" {
  description = "Audience dos tokens emitidos pela API e pela function (Jwt__Audience)."
  type        = string
  default     = "Fiap.Workshop"
}
