# Bootstrap da Azure (ticket 48)

Cria o que os pipelines de Terraform dos quatro repositórios usam e que, por isso, não pode ser criado por eles. É o **único passo feito à mão** na Azure. Pode ser rodado de novo sem estragar nada: cada passo confere se o recurso já existe.

## O que o script faz

1. Registra os providers da assinatura: `ApiManagement`, `Compute`, `ContainerService`, `KeyVault`, `ManagedIdentity`, `Network`, `OperationalInsights`, `Sql`, `Storage` e `Web`. Os pipelines usam `resource_provider_registrations = "none"` e não registram nada.
2. Cria o resource group `rg-autorepair-shared` com:
   - **Storage account `stautorepairtf<sufixo>`** e o container `tfstate`, para o estado remoto. Versionamento de blobs ligado, acesso público e chave compartilhada desligados: só entra quem tem papel no Entra ID.
   - **Key Vault `kv-autorepair-<sufixo>`**, com autorização por RBAC. Guarda as connection strings (repo do banco) e as chaves do JWT e do webhook (este repo). É lido pelo deploy da API e pela Function App.
   - **Identidade gerenciada `id-autorepair-github`**, usada por todos os pipelines.
3. Dá à identidade:
   - `Contributor` na assinatura;
   - `Role Based Access Control Administrator` na assinatura, **com condição**: só pode atribuir ou remover `Key Vault Secrets User` e `Storage Blob Data Owner`, os dois papéis que a Function App precisa;
   - `Storage Blob Data Contributor` no storage do estado;
   - `Key Vault Secrets Officer` no Key Vault.
4. Dá `Key Vault Secrets Officer` a quem rodou o script, para consultar segredos à mão (a chave do webhook, por exemplo).
5. Cria as credenciais federadas para o GitHub Actions entrar por OIDC, três por repositório (12 no total; o limite é 20):
   - `repo:fiap-soat-autorepair/<repo>:environment:homologacao`
   - `repo:fiap-soat-autorepair/<repo>:environment:producao`
   - `repo:fiap-soat-autorepair/<repo>:pull_request`
6. Define as variáveis da organização no GitHub (não são segredos): `AZURE_CLIENT_ID`, `AZURE_TENANT_ID`, `AZURE_SUBSCRIPTION_ID`, `SHARED_RESOURCE_GROUP`, `TFSTATE_STORAGE_ACCOUNT` e `KEY_VAULT_NAME`.

O sufixo dos nomes vem de um hash do id da assinatura. Assim, rodar de novo encontra os mesmos recursos, e o nome continua único na Azure.

## Como rodar

Pré-requisitos: Azure CLI logada como Owner da assinatura e GitHub CLI com o escopo `admin:org` (`gh auth refresh -s admin:org`).

```bash
az login
az account set --subscription "<id da assinatura Azure for Students>"
./bootstrap/bootstrap.sh
```

Funciona no Git Bash do Windows, no Linux, no macOS e no Azure Cloud Shell (que já vem com `az` logado; lá é preciso fazer `gh auth login`).

Para desfazer, **depois** do `destroy` dos pipelines de Terraform: `./bootstrap/teardown.sh`.

## Decisões

Propostas pelo assistente na sessão autônoma de 2026-12-26, **ainda não revisadas pelo usuário**.

1. **Identidade gerenciada em vez de App Registration (desvio do que o ticket 48 descrevia).** As duas aceitam credencial federada do GitHub. A identidade gerenciada é um recurso da assinatura: não depende de permissão no diretório do Entra ID, que contas de estudante vinculadas a uma instituição costumam ter bloqueada. Ela some junto com o resource group e não admite segredo nem por engano. Rejeitado: App Registration com service principal, que é o caminho mais documentado, mas pode esbarrar na política do tenant e deixa um objeto no diretório depois que a assinatura acaba.
2. **Uma identidade para os quatro repositórios.** O crédito de estudante tem uma assinatura só, e os papéis de todos os pipelines são os mesmos (criar recursos e gravar segredos). Rejeitado: uma identidade por repositório. Isolaria melhor, mas multiplicaria papéis e credenciais por quatro sem que um repo deixasse de precisar do que os outros têm.
3. **Atribuição de papéis limitada por condição.** Para a Function App ler o Key Vault, o pipeline precisa atribuir papéis. `User Access Administrator` deixaria a identidade se promover a Owner; a condição restringe aos dois papéis necessários. Rejeitado: atribuir esses papéis à mão depois de cada `apply`, que quebraria o "tudo por pipeline".
4. **Key Vault no bootstrap, não num dos Terraform.** Ele é lido e escrito por três pipelines (banco, cluster, function). Se ficasse num deles, os outros dependeriam da ordem de `apply` desse repo para existir. Fica junto do estado do Terraform, que tem a mesma natureza de "pré-requisito de todos".
5. **Credencial federada por environment, não por branch.** Os pipelines já usam os GitHub Environments `homologacao` e `producao`, que podem exigir aprovação. Atrelar a credencial ao environment faz a regra de aprovação valer também para o acesso à Azure. PRs usam o subject `pull_request`, só para `plan`.
