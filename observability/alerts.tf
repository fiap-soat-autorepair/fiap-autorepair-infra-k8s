# Alertas só de produção (homologação geraria ruído). "Falha no processamento de OS" foi definida
# como (ver o README): erro 5xx nas rotas de OS, falha de integração (e-mail ou webhook) e indisponibilidade.
# O alerta de CPFs inexistentes é a mitigação proposta para o gateway sem limite por IP (ticket 51).

locals {
  prod_api  = "fiap-autorepair-api-prod"
  prod_auth = "fiap-autorepair-auth-function-prod"
}

resource "newrelic_alert_policy" "production" {
  name                = "AutoRepair - produção"
  incident_preference = "PER_CONDITION"
}

resource "newrelic_nrql_alert_condition" "service_order_errors" {
  policy_id                    = newrelic_alert_policy.production.id
  type                         = "static"
  name                         = "Erros 5xx nas rotas de OS"
  description                  = "Requisições às rotas de ordem de serviço terminando em 5xx nos últimos 5 minutos."
  enabled                      = true
  violation_time_limit_seconds = 86400
  aggregation_window           = 300
  aggregation_method           = "event_flow"
  aggregation_delay            = 120
  fill_option                  = "static"
  fill_value                   = 0

  nrql {
    query = "SELECT count(http.server.request.duration) FROM Metric WHERE service.name = '${local.prod_api}' AND http.route LIKE '%service-orders%' AND http.response.status_code >= 500"
  }

  critical {
    operator              = "above"
    threshold             = 0
    threshold_duration    = 300
    threshold_occurrences = "at_least_once"
  }
}

resource "newrelic_nrql_alert_condition" "integration_failures" {
  policy_id                    = newrelic_alert_policy.production.id
  type                         = "static"
  name                         = "Falhas de integração (e-mail, webhook)"
  description                  = "Qualquer falha de envio de e-mail de status ou chamada ao webhook de orçamento terminando em erro."
  enabled                      = true
  violation_time_limit_seconds = 86400
  aggregation_window           = 300
  aggregation_method           = "event_flow"
  aggregation_delay            = 120
  fill_option                  = "static"
  fill_value                   = 0

  nrql {
    query = "SELECT sum(workshop.integrations.failures) FROM Metric WHERE service.name = '${local.prod_api}'"
  }

  critical {
    operator              = "above"
    threshold             = 0
    threshold_duration    = 300
    threshold_occurrences = "at_least_once"
  }
}

resource "newrelic_nrql_alert_condition" "cpf_enumeration" {
  policy_id                    = newrelic_alert_policy.production.id
  type                         = "static"
  name                         = "Muitos logins com CPF inexistente"
  description                  = "Mais de 30 tentativas de login com CPF sem cadastro em 5 minutos: sinal de alguém testando CPFs."
  enabled                      = true
  violation_time_limit_seconds = 86400
  aggregation_window           = 300
  aggregation_method           = "event_flow"
  aggregation_delay            = 120
  fill_option                  = "static"
  fill_value                   = 0

  nrql {
    query = "SELECT sum(auth.customer.authentications) FROM Metric WHERE service.name = '${local.prod_auth}' AND result = 'customer_not_found'"
  }

  critical {
    operator              = "above"
    threshold             = 30
    threshold_duration    = 300
    threshold_occurrences = "at_least_once"
  }
}

resource "newrelic_nrql_alert_condition" "uptime" {
  policy_id                    = newrelic_alert_policy.production.id
  type                         = "static"
  name                         = "API fora do ar (uptime)"
  description                  = "O monitor sintético de /prod/health/live falhou."
  enabled                      = true
  violation_time_limit_seconds = 86400
  aggregation_window           = 600
  aggregation_method           = "event_timer"
  aggregation_timer            = 300

  nrql {
    query = "SELECT filter(count(*), WHERE result = 'FAILED') FROM SyntheticCheck WHERE monitorName = '${newrelic_synthetics_monitor.uptime.name}'"
  }

  critical {
    operator              = "above"
    threshold             = 0
    threshold_duration    = 600
    threshold_occurrences = "at_least_once"
  }
}

resource "newrelic_notification_destination" "email" {
  name = "AutoRepair - e-mail"
  type = "EMAIL"

  property {
    key   = "email"
    value = var.alert_email
  }
}

resource "newrelic_notification_channel" "email" {
  name           = "AutoRepair - e-mail"
  type           = "EMAIL"
  destination_id = newrelic_notification_destination.email.id
  product        = "IINT"

  property {
    key   = "subject"
    value = "[AutoRepair] {{issueTitle}}"
  }
}

resource "newrelic_workflow" "production" {
  name                  = "AutoRepair - produção"
  muting_rules_handling = "NOTIFY_ALL_ISSUES"

  issues_filter {
    name = "Política de produção"
    type = "FILTER"

    predicate {
      attribute = "labels.policyIds"
      operator  = "EXACTLY_MATCHES"
      values    = [newrelic_alert_policy.production.id]
    }
  }

  destination {
    channel_id = newrelic_notification_channel.email.id
  }
}
