# fiap-autorepair-infra-k8s

Infraestrutura Kubernetes do FIAP SOAT Tech Challenge, Fase 3: bootstrap da Azure (ticket 48), cluster AKS (ticket 50) e API Gateway (ticket 51).

## Sumário

- [Estrutura](#estrutura)
- [Cluster AKS](#cluster-aks)
- [Decisões](#decisões)
- [Pipeline](#pipeline)
- [Rodando localmente](#rodando-localmente)
- [Ordem de provisionamento](#ordem-de-provisionamento)

## Estrutura

```
bootstrap/   script manual que cria o estado remoto, o Key Vault e a identidade dos pipelines (ver bootstrap/README.md)
terraform/   cluster AKS, ingress, agente do New Relic e segredos das aplicações
```

## Cluster AKS

| Recurso | Nome | Observação |
|---|---|---|
| Resource group | `rg-autorepair-aks` | O AKS cria também o seu `MC_rg-autorepair-aks_...` para os nós |
| Cluster | `aks-autorepair` | Tier Free, um pool `system` de `Standard_B2s` com autoscaler de 1 a 2 nós, Azure CNI overlay |
| IP público | `pip-autorepair-ingress` | Estático, no resource group dos nós; é para onde o API Gateway encaminha `/api` |
| Ingress controller | Traefik (Helm, namespace `traefik`) | Classe `traefik`, a padrão do cluster |
| Agente do New Relic | `nri-bundle` (Helm, namespace `newrelic`) | Só com a license key informada; CPU e memória de nós e pods |
| Segredos no Key Vault | `<env>-jwt-secret-key`, `<env>-webhook-api-key`, `otel-exporter-otlp-endpoint`, `otel-exporter-otlp-headers` | Os dois últimos só com a license key |

Homologação e produção dividem o cluster, cada uma no seu namespace. Os namespaces, os Deployments e os Secrets das aplicações são do deploy da API (ticket 52), não deste repo.

## Decisões

O refinamento (backlog da API, ticket 50) fechou: AKS no tier Free, de 1 a 2 nós de 2 vCPUs, um cluster para os dois ambientes, ingress controller e agente do New Relic no cluster.

Propostas pelo assistente na sessão autônoma de 2026-12-26, **ainda não revisadas pelo usuário**:

1. **`Standard_B2s` no pool de nós.** É o menor tamanho com os 2 vCPUs e 4 GB que o AKS exige do pool de sistema. Com o máximo de 2 nós, usa as 4 vCPUs da cota por família. Custo aceito: VMs da série B acumulam crédito de CPU e ficam lentas sob carga contínua, o que pode aparecer num teste de carga longo. Rejeitado: `Standard_D2s_v5`, com CPU constante mas cerca do dobro do preço por hora.
2. **Um pool só (de sistema), sem pool de usuário.** Um segundo pool exigiria no mínimo mais um nó, estourando a cota. As aplicações rodam no pool de sistema, o que o AKS permite.
3. **Traefik como ingress controller.** É o mesmo do k3s/k3d usado localmente, então o `ingressClassName: traefik` dos manifestos da API vale sem mudança. Rejeitados: o ingress-nginx da comunidade, aposentado pelo projeto Kubernetes em 2026, e o add-on de roteamento de aplicações do AKS, que usaria outra classe de ingress e criaria uma diferença entre o local e a Azure.
4. **IP público estático criado pelo Terraform.** O gateway precisa de um destino fixo. Um IP dinâmico mudaria a cada reinstalação do Traefik e exigiria um novo `apply` do gateway. Fica no resource group dos nós porque a identidade do AKS já gerencia esse grupo; em outro grupo, ela precisaria de um papel a mais.
5. **New Relic só para a infraestrutura do cluster.** O agente coleta CPU e memória de nós e pods. Traces, logs e métricas de negócio vêm das aplicações por OTLP (ticket 46). `lowDataMode` ligado e os coletores de logs e Prometheus desligados, para caber no plano gratuito.
6. **Chaves do JWT e do webhook geradas aqui, uma por ambiente.** Este repo também cria o gateway, que precisa da chave do JWT. As chaves vão para o Key Vault, de onde a API e a function as leem. A license key do New Relic entra como segredo do GitHub (`NEW_RELIC_LICENSE_KEY`) e sai no Key Vault já no formato do cabeçalho OTLP (`api-key=...`), pronto para as aplicações.

## Pipeline

`.github/workflows/terraform.yml`, o mesmo modelo do repo do banco:

| Evento | Jobs |
|---|---|
| PR para `develop` ou `main` | `Format and Validate`, `Plan` |
| Push na `develop` | `Format and Validate`, `Plan (develop)` (environment `homologacao`) |
| Push na `main` | `Format and Validate`, `Apply` (environment `producao`) |
| Manual (`workflow_dispatch`) | `plan`, ou `destroy` (só na `main`) |

Os jobs que entram na Azure só rodam depois que o bootstrap cria as variáveis da organização. O segredo `NEW_RELIC_LICENSE_KEY` é opcional: sem ele, o cluster sobe sem o agente, e as aplicações sem export OTLP.

## Rodando localmente

Só para validar; o `apply` é do pipeline.

```bash
cd terraform
terraform fmt -check -recursive
terraform init -backend=false
terraform validate
```

## Ordem de provisionamento

1. `bootstrap/bootstrap.sh` (à mão, uma vez)
2. `fiap-autorepair-infra-database`
3. **Este repo**
4. `fiap-autorepair-auth-function`
5. `fiap-autorepair-api`
