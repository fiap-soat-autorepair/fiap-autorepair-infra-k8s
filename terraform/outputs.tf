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
