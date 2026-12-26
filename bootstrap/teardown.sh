#!/usr/bin/env bash
# Desfaz o bootstrap (ticket 48). Rodar só depois do destroy dos pipelines de Terraform
# (workflow "Terraform", ação destroy, em cada repo), senão os estados ficam órfãos.
#
# Apaga o resource group compartilhado (estado do Terraform, Key Vault e identidade) e as variáveis
# da organização. O Key Vault fica 7 dias em soft delete; o bootstrap o recupera se rodar de novo.
set -euo pipefail

# No Git Bash do Windows, argumentos como /subscriptions/... viram caminhos do Windows sem isto.
export MSYS_NO_PATHCONV=1

ORG="${ORG:-fiap-soat-autorepair}"
PREFIX="${PREFIX:-autorepair}"
RESOURCE_GROUP="rg-${PREFIX}-shared"

remaining=$(az group list --query "[?starts_with(name, 'rg-${PREFIX}-') && name != '${RESOURCE_GROUP}'].name" -o tsv)
if [ -n "$remaining" ]; then
  echo "Ainda existem resource groups gerenciados pelo Terraform:" >&2
  echo "$remaining" >&2
  echo "Rode o destroy dos pipelines antes." >&2
  exit 1
fi

az group delete --name "$RESOURCE_GROUP" --yes
for variable in AZURE_CLIENT_ID AZURE_TENANT_ID AZURE_SUBSCRIPTION_ID SHARED_RESOURCE_GROUP TFSTATE_STORAGE_ACCOUNT KEY_VAULT_NAME; do
  gh variable delete "$variable" --org "$ORG" || true
done
echo "Bootstrap desfeito."
