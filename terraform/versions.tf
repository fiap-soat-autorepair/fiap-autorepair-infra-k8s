terraform {
  required_version = ">= 1.9"

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 4.0"
    }
    helm = {
      source  = "hashicorp/helm"
      version = "~> 3.0"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.6"
    }
  }

  # Storage account e resource group vêm do pipeline (-backend-config), a partir das variáveis
  # da organização criadas pelo bootstrap (pasta bootstrap/).
  backend "azurerm" {
    container_name   = "tfstate"
    key              = "infra-k8s.tfstate"
    use_oidc         = true
    use_azuread_auth = true
  }
}

provider "azurerm" {
  features {}

  # Os providers da assinatura são registrados uma vez pelo bootstrap.
  resource_provider_registrations = "none"
}

# O Helm instala o ingress controller e o agente do New Relic no cluster criado aqui mesmo.
provider "helm" {
  kubernetes = {
    host                   = azurerm_kubernetes_cluster.main.kube_config[0].host
    client_certificate     = base64decode(azurerm_kubernetes_cluster.main.kube_config[0].client_certificate)
    client_key             = base64decode(azurerm_kubernetes_cluster.main.kube_config[0].client_key)
    cluster_ca_certificate = base64decode(azurerm_kubernetes_cluster.main.kube_config[0].cluster_ca_certificate)
  }
}
