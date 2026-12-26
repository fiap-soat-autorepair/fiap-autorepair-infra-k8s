# Endereço do gateway, para o monitor de uptime: o API Management é encontrado pelo resource group.
data "azurerm_resources" "api_management" {
  resource_group_name = var.gateway_resource_group_name
  type                = "Microsoft.ApiManagement/service"
}

data "azurerm_api_management" "gateway" {
  name                = one(data.azurerm_resources.api_management.resources).name
  resource_group_name = var.gateway_resource_group_name
}

locals {
  api_service  = { for env in var.environments : env => "fiap-autorepair-api-${env}" }
  auth_service = { for env in var.environments : env => "fiap-autorepair-auth-function-${env}" }
  namespace    = { for env in var.environments : env => "autorepair-${env}" }
}
