# IP público fixo do ingress: o API Gateway aponta para ele, então não pode mudar a cada
# reinstalação do controller. Fica no resource group dos nós, onde o AKS já tem permissão.
resource "azurerm_public_ip" "ingress" {
  name                = "pip-${var.prefix}-ingress"
  location            = azurerm_resource_group.aks.location
  resource_group_name = azurerm_kubernetes_cluster.main.node_resource_group
  allocation_method   = "Static"
  sku                 = "Standard"
}

# Traefik, o mesmo ingress controller do k3s/k3d usado localmente: os manifestos da API
# (ingressClassName: traefik) valem sem mudança nos dois lugares. Ver a decisão 3 do README.
resource "helm_release" "traefik" {
  name             = "traefik"
  repository       = "https://traefik.github.io/charts"
  chart            = "traefik"
  version          = "43.4.0"
  namespace        = "traefik"
  create_namespace = true

  values = [yamlencode({
    deployment = {
      replicas = 1
    }
    resources = {
      requests = { cpu = "100m", memory = "128Mi" }
    }
    ingressClass = {
      enabled        = true
      isDefaultClass = true
      name           = "traefik"
    }
    service = {
      annotations = {
        "service.beta.kubernetes.io/azure-pip-name"                     = azurerm_public_ip.ingress.name
        "service.beta.kubernetes.io/azure-load-balancer-resource-group" = azurerm_kubernetes_cluster.main.node_resource_group
      }
    }
  })]
}
