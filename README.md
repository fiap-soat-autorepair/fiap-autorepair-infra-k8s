# fiap-autorepair-infra-k8s

Infraestrutura Kubernetes do FIAP SOAT Tech Challenge, Fase 3: bootstrap da Azure (ticket 48), cluster AKS (ticket 50) e API Gateway (ticket 51). Variável da organização necessária, além das do bootstrap: `APIM_PUBLISHER_EMAIL` (e-mail exigido pela Azure ao criar o API Management).

## Sumário

- [Estrutura](#estrutura)
- [Cluster AKS](#cluster-aks)
- [API Gateway](#api-gateway)
- [Observabilidade no New Relic](#observabilidade-no-new-relic)
- [Decisões](#decisões)
- [Pipeline](#pipeline)
- [Rodando localmente](#rodando-localmente)
- [Ordem de provisionamento](#ordem-de-provisionamento)

## Estrutura

```
bootstrap/   script manual que cria o estado remoto, o Key Vault e a identidade dos pipelines (ver bootstrap/README.md)
terraform/   cluster AKS, ingress, agente do New Relic e segredos das aplicações
observability/  dashboards, alertas e monitor de uptime no New Relic (ticket 53), com estado e pipeline próprios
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

## API Gateway

API Management no tier Consumption (`apim-autorepair-<sufixo>`), na frente da API e da function. Endereço base: o output `gateway_url` (`https://apim-autorepair-<sufixo>.azure-api.net`).

| Caminho no gateway | Destino | Criado por |
|---|---|---|
| `/<env>/api/...` | `http://<IP do ingress>/api/...` com `Host: api-<env>.autorepair.internal` → Traefik → API do namespace do ambiente | Este repo |
| `/<env>/health/live` | `http://<IP do ingress>/health/live` com o `Host` do ambiente, só `GET`, sem JWT | Este repo (para o monitor de uptime, ticket 53) |
| `/<env>/auth/...` | `https://<function app>/api/v1/auth/...` com a chave da function | Repo `fiap-autorepair-auth-function` |

`<env>` é `hom` ou `prod`. Exemplo: `POST https://apim-autorepair-<sufixo>.azure-api.net/prod/auth/cpf`, depois `GET .../prod/api/v1/me/service-orders` com o token.

Quando a requisição traz `Authorization`, o gateway valida o JWT (assinatura com a chave do ambiente, issuer e audience) e responde `401` se for inválido. Sem `Authorization`, a requisição passa: login de funcionário, consulta pública da OS e webhook (`X-Api-Key`) não usam token, e a API continua sendo quem decide o que exige autenticação.

O Ingress da API em cada namespace precisa declarar o host do output `api_hosts` (ticket 52).

## Observabilidade no New Relic

Terraform em `observability/` (ticket 53), com o provider `newrelic`. O estado é próprio (`observability.tfstate`), e o pipeline também (`.github/workflows/observability.yml`, só para mudanças nessa pasta). Ele só roda quando as credenciais do New Relic existem.

| O quê | Detalhe |
|---|---|
| Dashboard `AutoRepair (<env>)`, um por ambiente | **Negócio:** OS abertas hoje, volume diário de OS (30 dias), tempo médio por status, falhas de integração, login por CPF por resultado. **APIs:** latência p50/p95/p99, requisições por status, rotas com 5xx, duração do login na function. **Kubernetes:** CPU e memória dos pods do namespace e dos nós, réplicas do HPA |
| Alertas (só produção), política `AutoRepair - produção` | 5xx nas rotas de OS; falha de integração (e-mail ou webhook); mais de 30 logins com CPF inexistente em 5 min; uptime falhando |
| Monitor de uptime | Ping a cada 5 min em `<gateway>/prod/health/live`, de São Paulo e da Virgínia |
| Notificação | E-mail para `ALERT_EMAIL` |

Variáveis e segredos da organização: `NEW_RELIC_ACCOUNT_ID`, `NEW_RELIC_REGION` (opcional, `US` por padrão), `ALERT_EMAIL` e o segredo `NEW_RELIC_API_KEY`. É uma **User API key** (`NRAK-...`), diferente da license key de ingestão `NEW_RELIC_LICENSE_KEY` do cluster.

## Decisões

O refinamento (backlog da API, ticket 50) fechou: AKS no tier Free, de 1 a 2 nós de 2 vCPUs, um cluster para os dois ambientes, ingress controller e agente do New Relic no cluster.

Propostas pelo assistente na sessão autônoma de 2026-12-26, **ainda não revisadas pelo usuário**:

1. **`Standard_B2s` no pool de nós.** É o menor tamanho com os 2 vCPUs e 4 GB que o AKS exige do pool de sistema. Com o máximo de 2 nós, usa as 4 vCPUs da cota por família. Custo aceito: VMs da série B acumulam crédito de CPU e ficam lentas sob carga contínua, o que pode aparecer num teste de carga longo. Rejeitado: `Standard_D2s_v5`, com CPU constante mas cerca do dobro do preço por hora.
2. **Um pool só (de sistema), sem pool de usuário.** Um segundo pool exigiria no mínimo mais um nó, estourando a cota. As aplicações rodam no pool de sistema, o que o AKS permite.
3. **Traefik como ingress controller.** É o mesmo do k3s/k3d usado localmente, então o `ingressClassName: traefik` dos manifestos da API vale sem mudança. Rejeitados: o ingress-nginx da comunidade, aposentado pelo projeto Kubernetes em 2026, e o add-on de roteamento de aplicações do AKS, que usaria outra classe de ingress e criaria uma diferença entre o local e a Azure.
4. **IP público estático criado pelo Terraform.** O gateway precisa de um destino fixo. Um IP dinâmico mudaria a cada reinstalação do Traefik e exigiria um novo `apply` do gateway. Fica no resource group dos nós porque a identidade do AKS já gerencia esse grupo; em outro grupo, ela precisaria de um papel a mais.
5. **New Relic só para a infraestrutura do cluster.** O agente coleta CPU e memória de nós e pods. Traces, logs e métricas de negócio vêm das aplicações por OTLP (ticket 46). `lowDataMode` ligado e os coletores de logs e Prometheus desligados, para caber no plano gratuito.
6. **Chaves do JWT e do webhook geradas aqui, uma por ambiente.** Este repo também cria o gateway, que precisa da chave do JWT. As chaves vão para o Key Vault, de onde a API e a function as leem. A license key do New Relic entra como segredo do GitHub (`NEW_RELIC_LICENSE_KEY`) e sai no Key Vault já no formato do cabeçalho OTLP (`api-key=...`), pronto para as aplicações.
7. **O gateway só valida o JWT quando há um.** O refinamento decidiu que o gateway valida antes de repassar. Exigir token em tudo quebraria o login de funcionário, a consulta pública da OS e o webhook, que não usam JWT. Assim, token inválido ou expirado é barrado na borda, e a ausência de token fica com a API, que conhece as rotas. Rejeitado: listar no gateway quais rotas exigem token, o que duplicaria a autorização da API e se desatualizaria a cada rota nova.
8. **Um API Management para os dois ambientes, separados por caminho** (`/hom/...`, `/prod/...`). O tier Consumption cobra por chamada, com 1 milhão grátis por mês, mas cada instância é mais um recurso para criar e destruir. Rejeitado: uma instância por ambiente.
9. **A rota `/auth` é criada pelo repo da function, não por este (desvio do que foi dito ao usuário antes).** Na conversa sobre o API Management, o assistente disse que a chave da function iria para o Key Vault e seria lida daqui. Na implementação, isso criou uma dependência circular: este repo teria de ler um segredo que só existe depois do `apply` da function, que por sua vez depende do Key Vault e do banco provisionados antes. O repo da function, que conhece a própria URL e a própria chave, registra a sua API no gateway existente (que encontra pelo resource group). A chave nunca sai da Azure. Rejeitado: o fluxo pelo Key Vault, que exigiria aplicar este repo duas vezes na primeira subida.
10. **Sem limite de requisições por IP: o tier Consumption não tem `rate-limit-by-key`.** A mitigação do login só com CPF (decisão 2 do ticket 45, "limitar requisições por IP no gateway") **não é possível neste tier**. A política `rate-limit` existe, mas conta por assinatura (subscription key), e o login é anônimo. **Decisão pendente do usuário.** Alternativas: (a) manter o Consumption e compensar com um alerta no New Relic sobre `auth.customer.authentications{result=customer_not_found}` (ticket 53), registrando o risco no ADR (ticket 54); (b) limitar a escala da function (`maximum_instance_count`), o que limita a vazão total mas não por IP; (c) Kong no cluster, o plano B do refinamento, que tem limite por IP mas põe o `/auth` atrás do AKS; (d) tier Developer do API Management, com custo fixo mensal que o crédito não comporta. O assistente recomenda (a) + (b).
11. **Backend em HTTP para o IP público do ingress.** O tráfego do gateway até o Traefik não é criptografado, e o IP do ingress aceita conexões diretas, que pulam a validação de JWT do gateway (a API continua validando). Rede privada (VNet no gateway) não existe no tier Consumption. Custo aceito num projeto acadêmico; registrar no ADR.
12. **Hotspots do Sonar `terraform:S6380` nas APIs do gateway são aceitos.** O `openid_authentication` da definição da API só documenta o servidor de autorização no portal do desenvolvedor; quem valida o token é a policy `validate-jwt` (decisão 7), e a rota de health é pública de propósito. O `sign_in` é do portal do desenvolvedor, que o tier Consumption não tem. O gateway ganhou identidade gerenciada só para fechar o `S6378`; nada usa essa identidade hoje.
13. **"Falha no processamento de OS" (o backlog pedia que fosse definida) virou três sinais:** 5xx nas rotas `service-orders`, falha de integração (o e-mail de status não saiu, ou o webhook de orçamento terminou em erro) e API fora do ar. Erros 4xx não entram, porque são regra de negócio respondida corretamente (transição inválida, por exemplo). Rejeitado: alertar sobre qualquer `DomainException`, que dispararia a cada uso errado da API.
14. **Alertas só em produção, dashboards nos dois ambientes.** Homologação é onde se testa o que dá errado; alertar lá seria ruído.
15. **Uptime pelo gateway, em `/health/live`.** O monitor passa pelo mesmo caminho do cliente (gateway → Traefik → API) sem tocar o banco. `/health/ready` consultaria o Azure SQL a cada 5 minutos, impediria o auto-pause e gastaria a cota gratuita. Para isso o gateway ganhou a rota `/<env>/health/live` (só `GET`, sem JWT). Monitor do tipo ping (`SIMPLE`): pelo plano do New Relic conhecido pelo assistente, monitores ping não contam no limite de checagens do plano gratuito. **A conferir** na conta antes do `apply`.
16. **Estado e pipeline separados do cluster.** As credenciais do New Relic podem não existir quando o cluster sobe pela primeira vez. Com tudo junto, o provider `newrelic` exigiria a chave mesmo sem nenhum dashboard. Separado, o cluster sobe sem depender do New Relic e a observabilidade entra depois.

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
