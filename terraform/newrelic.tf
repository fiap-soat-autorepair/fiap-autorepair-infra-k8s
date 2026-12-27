# Agente do New Relic no cluster: CPU e memória dos nós e dos pods (o enunciado pede consumo de
# recursos no dashboard). Traces, logs e métricas de negócio vêm das aplicações por OTLP.
# Só é instalado quando a license key é informada.
locals {
  new_relic_enabled = nonsensitive(var.new_relic_license_key != "")
}

resource "helm_release" "new_relic" {
  count = local.new_relic_enabled ? 1 : 0

  name             = "newrelic-bundle"
  repository       = "https://helm-charts.newrelic.com"
  chart            = "nri-bundle"
  namespace        = "newrelic"
  create_namespace = true

  values = [yamlencode({
    global = {
      cluster     = azurerm_kubernetes_cluster.main.name
      lowDataMode = true
      privileged  = false
    }
    "newrelic-infrastructure"   = { enabled = true }
    "kube-state-metrics"        = { enabled = true }
    "nri-kube-events"           = { enabled = true }
    "nri-metadata-injection"    = { enabled = false }
    "newrelic-logging"          = { enabled = false }
    "nri-prometheus"            = { enabled = false }
    "newrelic-prometheus-agent" = { enabled = false }
  })]

  set_sensitive = [{
    name  = "global.licenseKey"
    value = var.new_relic_license_key
  }]
}
