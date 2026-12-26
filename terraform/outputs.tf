output "resource_group_name" {
  value = azurerm_resource_group.aks.name
}

output "cluster_name" {
  value = azurerm_kubernetes_cluster.main.name
}

output "ingress_ip" {
  description = "IP público do ingress controller, para onde o API Gateway encaminha /api."
  value       = azurerm_public_ip.ingress.ip_address
}

output "apim_name" {
  description = "Nome do API Management. O repo da function o encontra pelo resource group, sem precisar deste output."
  value       = azurerm_api_management.main.name
}

output "gateway_url" {
  value = azurerm_api_management.main.gateway_url
}

output "api_hosts" {
  description = "Host que cada Ingress da API precisa declarar, por ambiente (o gateway envia este Host ao Traefik)."
  value       = local.api_hosts
}
