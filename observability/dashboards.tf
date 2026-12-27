# Um dashboard por ambiente com o que o enunciado pede: volume diário de OS, tempo médio por status,
# erros e falhas de integração, latência das APIs e CPU/memória do Kubernetes. As métricas de negócio
# vêm das aplicações por OTLP (ticket 46); as do cluster, do agente nri-bundle (ticket 50).
resource "newrelic_one_dashboard" "workshop" {
  for_each = var.environments

  name        = "AutoRepair (${each.key})"
  permissions = "public_read_only"

  page {
    name = "Negócio"

    widget_billboard {
      title  = "OS abertas hoje"
      row    = 1
      column = 1
      width  = 3
      height = 3
      nrql_query {
        query = "SELECT sum(workshop.service_orders.opened) AS 'OS abertas' FROM Metric WHERE service.name = '${local.api_service[each.key]}' SINCE today"
      }
    }

    widget_bar {
      title  = "Volume diário de OS (30 dias)"
      row    = 1
      column = 4
      width  = 9
      height = 3
      nrql_query {
        query = "SELECT sum(workshop.service_orders.opened) FROM Metric WHERE service.name = '${local.api_service[each.key]}' FACET dateOf(timestamp) SINCE 30 days ago LIMIT 31"
      }
    }

    widget_bar {
      title  = "Tempo médio por status (minutos, 7 dias)"
      row    = 4
      column = 1
      width  = 6
      height = 3
      nrql_query {
        query = "SELECT average(workshop.service_orders.status.duration) / 60 AS 'minutos' FROM Metric WHERE service.name = '${local.api_service[each.key]}' FACET status SINCE 7 days ago"
      }
    }

    widget_line {
      title  = "Falhas de integração (e-mail, webhook)"
      row    = 4
      column = 7
      width  = 6
      height = 3
      nrql_query {
        query = "SELECT sum(workshop.integrations.failures) FROM Metric WHERE service.name = '${local.api_service[each.key]}' FACET integration TIMESERIES SINCE 1 day ago"
      }
    }

    widget_line {
      title  = "Login por CPF por resultado"
      row    = 7
      column = 1
      width  = 12
      height = 3
      nrql_query {
        query = "SELECT sum(auth.customer.authentications) FROM Metric WHERE service.name = '${local.auth_service[each.key]}' FACET result TIMESERIES SINCE 1 day ago"
      }
    }
  }

  page {
    name = "APIs"

    widget_line {
      title  = "Latência da API (p50, p95, p99, segundos)"
      row    = 1
      column = 1
      width  = 6
      height = 3
      nrql_query {
        query = "SELECT percentile(http.server.request.duration, 50, 95, 99) FROM Metric WHERE service.name = '${local.api_service[each.key]}' TIMESERIES SINCE 3 hours ago"
      }
    }

    widget_line {
      title  = "Requisições por status HTTP"
      row    = 1
      column = 7
      width  = 6
      height = 3
      nrql_query {
        query = "SELECT count(http.server.request.duration) FROM Metric WHERE service.name = '${local.api_service[each.key]}' FACET http.response.status_code TIMESERIES SINCE 3 hours ago"
      }
    }

    widget_table {
      title  = "Rotas com erro 5xx"
      row    = 4
      column = 1
      width  = 6
      height = 3
      nrql_query {
        query = "SELECT count(http.server.request.duration) AS 'erros' FROM Metric WHERE service.name = '${local.api_service[each.key]}' AND http.response.status_code >= 500 FACET http.route SINCE 1 day ago"
      }
    }

    widget_line {
      title  = "Duração do login por CPF (function, p95, ms)"
      row    = 4
      column = 7
      width  = 6
      height = 3
      nrql_query {
        query = "SELECT percentile(duration.ms, 95) FROM Span WHERE service.name = '${local.auth_service[each.key]}' AND span.kind = 'server' TIMESERIES SINCE 3 hours ago"
      }
    }
  }

  page {
    name = "Kubernetes"

    widget_line {
      title  = "CPU dos pods do ambiente (cores)"
      row    = 1
      column = 1
      width  = 6
      height = 3
      nrql_query {
        query = "SELECT average(cpuUsedCores) FROM K8sContainerSample WHERE clusterName = '${var.cluster_name}' AND namespaceName = '${local.namespace[each.key]}' FACET podName TIMESERIES SINCE 3 hours ago"
      }
    }

    widget_line {
      title  = "Memória dos pods do ambiente (MB)"
      row    = 1
      column = 7
      width  = 6
      height = 3
      nrql_query {
        query = "SELECT average(memoryWorkingSetBytes) / 1e6 FROM K8sContainerSample WHERE clusterName = '${var.cluster_name}' AND namespaceName = '${local.namespace[each.key]}' FACET podName TIMESERIES SINCE 3 hours ago"
      }
    }

    widget_line {
      title  = "CPU e memória dos nós (%)"
      row    = 4
      column = 1
      width  = 6
      height = 3
      nrql_query {
        query = "SELECT average(allocatableCpuCoresUtilization) AS 'CPU', average(allocatableMemoryUtilization) AS 'Memória' FROM K8sNodeSample WHERE clusterName = '${var.cluster_name}' FACET nodeName TIMESERIES SINCE 3 hours ago"
      }
    }

    widget_billboard {
      title  = "Réplicas da API (HPA)"
      row    = 4
      column = 7
      width  = 6
      height = 3
      nrql_query {
        query = "SELECT latest(currentReplicas) AS 'atuais', latest(desiredReplicas) AS 'desejadas' FROM K8sHpaSample WHERE clusterName = '${var.cluster_name}' AND namespace = '${local.namespace[each.key]}'"
      }
    }
  }
}
