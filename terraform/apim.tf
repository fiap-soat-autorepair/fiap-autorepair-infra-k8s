# API Gateway (ticket 51): API Management no tier Consumption, na frente de tudo.
#
#   /<env>/api/...   -> ingress do AKS (Traefik), Host api-<env>.autorepair.internal -> API do namespace
#   /<env>/auth/...  -> Function App de autenticação por CPF (rota criada pelo repo da function)
#
# O gateway valida o JWT quando a requisição traz um (defesa em profundidade, decidido no
# refinamento); a API continua validando. Rotas sem token (login de funcionário, consulta pública,
# webhook com X-Api-Key) passam direto e ficam a cargo da API.

resource "random_string" "apim_suffix" {
  length  = 6
  special = false
  upper   = false
}

resource "azurerm_api_management" "main" {
  name                = "apim-${var.prefix}-${random_string.apim_suffix.result}"
  location            = azurerm_resource_group.aks.location
  resource_group_name = azurerm_resource_group.aks.name
  publisher_name      = var.apim_publisher_name
  publisher_email     = var.apim_publisher_email
  sku_name            = "Consumption_0"

  identity {
    type = "SystemAssigned"
  }
}

locals {
  api_hosts = { for env in var.environments : env => "api-${env}.${var.prefix}.internal" }
}

resource "azurerm_api_management_named_value" "jwt_signing_key" {
  for_each = var.environments

  name                = "jwt-signing-key-${each.key}"
  resource_group_name = azurerm_resource_group.aks.name
  api_management_name = azurerm_api_management.main.name
  display_name        = "jwt-signing-key-${each.key}"
  secret              = true
  value               = base64encode(random_password.jwt_secret_key[each.key].result)
}

resource "azurerm_api_management_api" "workshop" {
  for_each = var.environments

  name                  = "workshop-api-${each.key}"
  resource_group_name   = azurerm_resource_group.aks.name
  api_management_name   = azurerm_api_management.main.name
  revision              = "1"
  display_name          = "Workshop API (${each.key})"
  path                  = "${each.key}/api"
  protocols             = ["https"]
  service_url           = "http://${azurerm_public_ip.ingress.ip_address}/api"
  subscription_required = false
}

# Uma operação curinga por método: o gateway repassa qualquer rota, e quem conhece as rotas é a API.
resource "azurerm_api_management_api_operation" "workshop" {
  for_each = {
    for pair in setproduct(var.environments, ["GET", "POST", "PUT", "PATCH", "DELETE"]) :
    "${pair[0]}-${lower(pair[1])}" => { environment = pair[0], method = pair[1] }
  }

  operation_id        = "${lower(each.value.method)}-any"
  api_name            = azurerm_api_management_api.workshop[each.value.environment].name
  api_management_name = azurerm_api_management.main.name
  resource_group_name = azurerm_resource_group.aks.name
  display_name        = "${each.value.method} /*"
  method              = each.value.method
  url_template        = "/*"
}

resource "azurerm_api_management_api_policy" "workshop" {
  for_each = var.environments

  api_name            = azurerm_api_management_api.workshop[each.key].name
  api_management_name = azurerm_api_management.main.name
  resource_group_name = azurerm_resource_group.aks.name

  xml_content = <<-XML
    <policies>
      <inbound>
        <base />
        <choose>
          <when condition="@(context.Request.Headers.ContainsKey(&quot;Authorization&quot;))">
            <validate-jwt header-name="Authorization" require-scheme="Bearer" failed-validation-httpcode="401" failed-validation-error-message="Unauthorized">
              <issuer-signing-keys>
                <key>{{jwt-signing-key-${each.key}}}</key>
              </issuer-signing-keys>
              <audiences>
                <audience>${var.jwt_audience}</audience>
              </audiences>
              <issuers>
                <issuer>${var.jwt_issuer}</issuer>
              </issuers>
            </validate-jwt>
          </when>
        </choose>
        <set-header name="Host" exists-action="override">
          <value>${local.api_hosts[each.key]}</value>
        </set-header>
      </inbound>
      <backend>
        <base />
      </backend>
      <outbound>
        <base />
      </outbound>
      <on-error>
        <base />
      </on-error>
    </policies>
  XML

  depends_on = [azurerm_api_management_named_value.jwt_signing_key]
}

# /<env>/health/... -> /health/... da API, para o monitor de uptime (ticket 53) passar pelo mesmo
# caminho do cliente. Só GET e sem validação de JWT; o monitor chama só /health/live, que não
# consulta o banco (cota do Azure SQL free).
resource "azurerm_api_management_api" "health" {
  for_each = var.environments

  name                  = "workshop-health-${each.key}"
  resource_group_name   = azurerm_resource_group.aks.name
  api_management_name   = azurerm_api_management.main.name
  revision              = "1"
  display_name          = "Workshop health (${each.key})"
  path                  = "${each.key}/health"
  protocols             = ["https"]
  service_url           = "http://${azurerm_public_ip.ingress.ip_address}/health"
  subscription_required = false
}

resource "azurerm_api_management_api_operation" "health_live" {
  for_each = var.environments

  operation_id        = "live"
  api_name            = azurerm_api_management_api.health[each.key].name
  api_management_name = azurerm_api_management.main.name
  resource_group_name = azurerm_resource_group.aks.name
  display_name        = "GET /live"
  method              = "GET"
  url_template        = "/live"
}

resource "azurerm_api_management_api_policy" "health" {
  for_each = var.environments

  api_name            = azurerm_api_management_api.health[each.key].name
  api_management_name = azurerm_api_management.main.name
  resource_group_name = azurerm_resource_group.aks.name

  xml_content = <<-XML
    <policies>
      <inbound>
        <base />
        <set-header name="Host" exists-action="override">
          <value>${local.api_hosts[each.key]}</value>
        </set-header>
      </inbound>
      <backend>
        <base />
      </backend>
      <outbound>
        <base />
      </outbound>
      <on-error>
        <base />
      </on-error>
    </policies>
  XML
}
