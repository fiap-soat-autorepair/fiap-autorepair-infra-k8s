# Segredos das aplicações gerados aqui, um por ambiente, e gravados no Key Vault compartilhado.
# O deploy da API (ticket 52) e a Function App os leem de lá; o API Gateway usa a chave do JWT para
# validar o token antes de repassar (ticket 51).

data "azurerm_key_vault" "shared" {
  name                = var.key_vault_name
  resource_group_name = var.shared_resource_group_name
}

resource "random_password" "jwt_secret_key" {
  for_each = var.environments

  length  = 64
  special = false
}

resource "random_password" "webhook_api_key" {
  for_each = var.environments

  length  = 40
  special = false
}

resource "azurerm_key_vault_secret" "jwt_secret_key" {
  for_each = var.environments

  name         = "${each.key}-jwt-secret-key"
  value        = random_password.jwt_secret_key[each.key].result
  key_vault_id = data.azurerm_key_vault.shared.id
  content_type = "text/plain"
}

resource "azurerm_key_vault_secret" "webhook_api_key" {
  for_each = var.environments

  name         = "${each.key}-webhook-api-key"
  value        = random_password.webhook_api_key[each.key].result
  key_vault_id = data.azurerm_key_vault.shared.id
  content_type = "text/plain"
}

# Endpoint e cabeçalho do export OTLP das aplicações (variáveis OTEL_EXPORTER_OTLP_*). Só existem
# quando a license key do New Relic é informada; sem eles, as aplicações não exportam.
resource "azurerm_key_vault_secret" "otlp_endpoint" {
  count = local.new_relic_enabled ? 1 : 0

  name         = "otel-exporter-otlp-endpoint"
  value        = var.new_relic_otlp_endpoint
  key_vault_id = data.azurerm_key_vault.shared.id
  content_type = "text/plain"
}

resource "azurerm_key_vault_secret" "otlp_headers" {
  count = local.new_relic_enabled ? 1 : 0

  name         = "otel-exporter-otlp-headers"
  value        = "api-key=${var.new_relic_license_key}"
  key_vault_id = data.azurerm_key_vault.shared.id
  content_type = "text/plain"
}
