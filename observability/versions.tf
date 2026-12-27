terraform {
  required_version = ">= 1.9"

  required_providers {
    newrelic = {
      source  = "newrelic/newrelic"
      version = "~> 3.0"
    }
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 4.0"
    }
  }

  # Estado separado do cluster (observability.tfstate): o pipeline deste diretório só roda quando
  # as credenciais do New Relic existem, sem travar o do cluster.
  backend "azurerm" {
    container_name   = "tfstate"
    key              = "observability.tfstate"
    use_oidc         = true
    use_azuread_auth = true
  }
}

provider "newrelic" {
  account_id = var.new_relic_account_id
  api_key    = var.new_relic_api_key
  region     = var.new_relic_region
}

provider "azurerm" {
  features {}
  resource_provider_registrations = "none"
}
