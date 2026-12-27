# Uptime pelo gateway, como o cliente chama, em /health/live: não consulta o banco, então não impede
# o auto-pause nem gasta a cota do Azure SQL free (nunca /health/ready). Monitor do tipo ping
# (SIMPLE), que o plano gratuito do New Relic não limita.
resource "newrelic_synthetics_monitor" "uptime" {
  status           = "ENABLED"
  name             = "AutoRepair API (prod) - uptime"
  period           = "EVERY_5_MINUTES"
  uri              = "${data.azurerm_api_management.gateway.gateway_url}/prod/health/live"
  type             = "SIMPLE"
  locations_public = ["AWS_SA_EAST_1", "AWS_US_EAST_1"]
  verify_ssl       = true
}
