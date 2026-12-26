output "dashboard_urls" {
  value = { for env, dashboard in newrelic_one_dashboard.workshop : env => dashboard.permalink }
}

output "uptime_monitor_uri" {
  value = newrelic_synthetics_monitor.uptime.uri
}
