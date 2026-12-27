#!/usr/bin/env bash
# Bootstrap da Azure para os pipelines do FIAP SOAT Tech Challenge, Fase 3 (ticket 48).
#
# É o único passo feito à mão: cria o que os pipelines de Terraform usam e, por isso, não pode ser
# criado por eles. Pode ser rodado de novo sem estragar nada (cada passo confere se já existe).
#
# Pré-requisitos: az login (como Owner da assinatura) e gh auth login com o escopo admin:org.
# Uso: ./bootstrap/bootstrap.sh
set -euo pipefail

# No Git Bash do Windows, argumentos como /subscriptions/... viram caminhos do Windows sem isto.
export MSYS_NO_PATHCONV=1

ORG="${ORG:-fiap-soat-autorepair}"
LOCATION="${LOCATION:-brazilsouth}"
PREFIX="${PREFIX:-autorepair}"
REPOS=(fiap-autorepair-api fiap-autorepair-auth-function fiap-autorepair-infra-k8s fiap-autorepair-infra-database)
ENVIRONMENTS=(homologacao producao)
PROVIDERS=(
  Microsoft.ApiManagement
  Microsoft.Compute
  Microsoft.ContainerService
  Microsoft.KeyVault
  Microsoft.ManagedIdentity
  Microsoft.Network
  Microsoft.OperationalInsights
  Microsoft.Sql
  Microsoft.Storage
  Microsoft.Web
)

# Papéis que a identidade dos pipelines pode atribuir a outras identidades (ver o README):
# a Function App precisa ler segredos do Key Vault e usar o storage de deploy.
KEY_VAULT_SECRETS_USER="4633458b-17de-408a-b874-0445c86b69e6"
STORAGE_BLOB_DATA_OWNER="b7e6dc6d-f1e8-4753-8033-0f276bb0955b"

log() { printf '\n==> %s\n' "$*"; }

SUBSCRIPTION_ID=$(az account show --query id -o tsv)
TENANT_ID=$(az account show --query tenantId -o tsv)
SUBSCRIPTION_SCOPE="/subscriptions/${SUBSCRIPTION_ID}"

# Sufixo estável derivado da assinatura: rodar de novo encontra os mesmos nomes.
SUFFIX=$(printf '%s' "$SUBSCRIPTION_ID" | sha256sum | cut -c1-6)
RESOURCE_GROUP="rg-${PREFIX}-shared"
STORAGE_ACCOUNT="st${PREFIX}tf${SUFFIX}"
KEY_VAULT="kv-${PREFIX}-${SUFFIX}"
IDENTITY="id-${PREFIX}-github"

log "Assinatura ${SUBSCRIPTION_ID}, região ${LOCATION}"

log "Registrando os providers (pode levar alguns minutos na primeira vez)"
for provider in "${PROVIDERS[@]}"; do
  state=$(az provider show --namespace "$provider" --query registrationState -o tsv 2>/dev/null || echo NotRegistered)
  if [ "$state" != "Registered" ]; then
    echo "  $provider"
    az provider register --namespace "$provider" --wait -o none
  fi
done

log "Resource group ${RESOURCE_GROUP}"
az group create --name "$RESOURCE_GROUP" --location "$LOCATION" -o none

log "Storage account do estado do Terraform: ${STORAGE_ACCOUNT}"
if ! az storage account show --name "$STORAGE_ACCOUNT" --resource-group "$RESOURCE_GROUP" -o none 2>/dev/null; then
  az storage account create \
    --name "$STORAGE_ACCOUNT" \
    --resource-group "$RESOURCE_GROUP" \
    --location "$LOCATION" \
    --sku Standard_LRS \
    --kind StorageV2 \
    --min-tls-version TLS1_2 \
    --allow-blob-public-access false \
    --allow-shared-key-access false \
    -o none
fi
az storage account blob-service-properties update \
  --account-name "$STORAGE_ACCOUNT" \
  --resource-group "$RESOURCE_GROUP" \
  --enable-versioning true \
  -o none
# Pelo plano de gerenciamento (container-rm): com a chave compartilhada desligada, o plano de dados
# exigiria um papel de dados para quem roda o script.
az storage container-rm create \
  --storage-account "$STORAGE_ACCOUNT" \
  --resource-group "$RESOURCE_GROUP" \
  --name tfstate \
  -o none 2>/dev/null || true
STORAGE_ACCOUNT_ID=$(az storage account show --name "$STORAGE_ACCOUNT" --resource-group "$RESOURCE_GROUP" --query id -o tsv)

log "Key Vault compartilhado: ${KEY_VAULT}"
if ! az keyvault show --name "$KEY_VAULT" -o none 2>/dev/null; then
  # Um Key Vault apagado fica 7 dias em soft delete com o nome reservado: recupera em vez de criar.
  if az keyvault show-deleted --name "$KEY_VAULT" -o none 2>/dev/null; then
    az keyvault recover --name "$KEY_VAULT" -o none
  else
    az keyvault create \
      --name "$KEY_VAULT" \
      --resource-group "$RESOURCE_GROUP" \
      --location "$LOCATION" \
      --enable-rbac-authorization true \
      --retention-days 7 \
      -o none
  fi
fi
KEY_VAULT_ID=$(az keyvault show --name "$KEY_VAULT" --query id -o tsv)

log "Identidade dos pipelines: ${IDENTITY}"
az identity create --name "$IDENTITY" --resource-group "$RESOURCE_GROUP" --location "$LOCATION" -o none
CLIENT_ID=$(az identity show --name "$IDENTITY" --resource-group "$RESOURCE_GROUP" --query clientId -o tsv)
PRINCIPAL_ID=$(az identity show --name "$IDENTITY" --resource-group "$RESOURCE_GROUP" --query principalId -o tsv)

assign_role() {
  local role="$1" scope="$2" condition="${3:-}"
  local existing
  existing=$(az role assignment list --assignee "$PRINCIPAL_ID" --role "$role" --scope "$scope" --query "length(@)" -o tsv)
  if [ "$existing" != "0" ]; then
    return
  fi
  echo "  $role"
  if [ -n "$condition" ]; then
    az role assignment create --assignee-object-id "$PRINCIPAL_ID" --assignee-principal-type ServicePrincipal \
      --role "$role" --scope "$scope" --condition "$condition" --condition-version "2.0" -o none
  else
    az role assignment create --assignee-object-id "$PRINCIPAL_ID" --assignee-principal-type ServicePrincipal \
      --role "$role" --scope "$scope" -o none
  fi
}

log "Papéis da identidade"
# Uma identidade recém-criada leva alguns segundos para aparecer no Entra ID.
sleep 20
assign_role "Contributor" "$SUBSCRIPTION_SCOPE"
ALLOWED_ROLES="${KEY_VAULT_SECRETS_USER}, ${STORAGE_BLOB_DATA_OWNER}"
RBAC_CONDITION="((!(ActionMatches{'Microsoft.Authorization/roleAssignments/write'})) OR (@Request[Microsoft.Authorization/roleAssignments:RoleDefinitionId] ForAnyOfAnyValues:GuidEquals {${ALLOWED_ROLES}})) AND ((!(ActionMatches{'Microsoft.Authorization/roleAssignments/delete'})) OR (@Resource[Microsoft.Authorization/roleAssignments:RoleDefinitionId] ForAnyOfAnyValues:GuidEquals {${ALLOWED_ROLES}}))"
assign_role "Role Based Access Control Administrator" "$SUBSCRIPTION_SCOPE" "$RBAC_CONDITION"
assign_role "Storage Blob Data Contributor" "$STORAGE_ACCOUNT_ID"
assign_role "Key Vault Secrets Officer" "$KEY_VAULT_ID"

log "Acesso de quem roda o script aos segredos (para consultar a chave do webhook, por exemplo)"
if USER_ID=$(az ad signed-in-user show --query id -o tsv 2>/dev/null); then
  if [ "$(az role assignment list --assignee "$USER_ID" --role "Key Vault Secrets Officer" --scope "$KEY_VAULT_ID" --query "length(@)" -o tsv)" = "0" ]; then
    az role assignment create --assignee-object-id "$USER_ID" --assignee-principal-type User \
      --role "Key Vault Secrets Officer" --scope "$KEY_VAULT_ID" -o none
  fi
else
  echo "  Não foi possível identificar o usuário logado; atribua 'Key Vault Secrets Officer' à mão se precisar ler os segredos."
fi

log "Credenciais federadas (GitHub Actions por OIDC)"
federate() {
  local name="$1" subject="$2"
  if ! az identity federated-credential show --name "$name" --identity-name "$IDENTITY" --resource-group "$RESOURCE_GROUP" -o none 2>/dev/null; then
    echo "  $subject"
    az identity federated-credential create \
      --name "$name" \
      --identity-name "$IDENTITY" \
      --resource-group "$RESOURCE_GROUP" \
      --issuer "https://token.actions.githubusercontent.com" \
      --subject "$subject" \
      --audiences "api://AzureADTokenExchange" \
      -o none
  fi
}
for repo in "${REPOS[@]}"; do
  for environment in "${ENVIRONMENTS[@]}"; do
    federate "${repo}-${environment}" "repo:${ORG}/${repo}:environment:${environment}"
  done
  federate "${repo}-pull-request" "repo:${ORG}/${repo}:pull_request"
done

log "Variáveis da organização ${ORG} no GitHub"
set_variable() {
  gh variable set "$1" --org "$ORG" --visibility all --body "$2"
  echo "  $1"
}
set_variable AZURE_CLIENT_ID "$CLIENT_ID"
set_variable AZURE_TENANT_ID "$TENANT_ID"
set_variable AZURE_SUBSCRIPTION_ID "$SUBSCRIPTION_ID"
set_variable SHARED_RESOURCE_GROUP "$RESOURCE_GROUP"
set_variable TFSTATE_STORAGE_ACCOUNT "$STORAGE_ACCOUNT"
set_variable KEY_VAULT_NAME "$KEY_VAULT"

log "Pronto"
cat <<SUMMARY
Resource group:   ${RESOURCE_GROUP}
Estado Terraform: ${STORAGE_ACCOUNT}/tfstate
Key Vault:        ${KEY_VAULT}
Identidade:       ${IDENTITY} (client id ${CLIENT_ID})

Próximo passo: mesclar na main dos repos de infraestrutura, nesta ordem:
fiap-autorepair-infra-database, fiap-autorepair-infra-k8s.
SUMMARY
