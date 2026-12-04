# Mudança: implantação do OpenCloud em homologação (2026-12-03)

- **O quê:** primeira implantação do OpenCloud 9.1.1 no namespace `opencloud-hml` do kub-30, com os pré-requisitos fora do cluster: bucket no RustFS, configuração do Keycloak de hml, Secret no cluster e publicação NetBird-Only. A prd tem registro próprio depois que o hml for validado.
- **Alvos:**
  - `kub-30-gtec-public`: namespace novo `opencloud-hml`;
  - RustFS `s3-03`: bucket `opencloud-hml` e uma conta de serviço;
  - `keycloak-hml`, realm `gtec`: roles, grupos, client scope e clientes;
  - Secret `opencloud-secret` só no cluster, sem Vault (decisão do usuário, 2026-12-04);
  - NetBird e DNS: `cloud.hml.gtec.ifro.edu.br`.

## Análise de impacto (nível 2)

| Risco | Situação | Como foi verificado |
|---|---|---|
| **Perda de acesso** (SSH, VPN, firewall, gerência) | *descartado* | Nada muda em nó, rede ou firewall. A NetworkPolicy seleciona só os pods `app.kubernetes.io/name: opencloud` do namespace novo. |
| Colisão de host no ingress-nginx | *descartado* | `kubectl get ingress -A` em 2026-12-03 não mostra nenhum host `opencloud*`. |
| Anotações do Ingress afetarem outros serviços | *descartado* | As anotações valem só para este Ingress. O webhook do ingress-nginx aceitou o objeto no `--dry-run=server`. |
| Indisponibilidade de outros serviços | *descartado* no cluster; *não verificado* no Keycloak e no RustFS | No cluster só se criam objetos novos. No Keycloak, não mexa no client scope `roles` padrão nem nas roles padrão do realm, porque isso afetaria as outras aplicações (por isso existe o scope `opencloud-roles`). No RustFS, criar bucket e conta não afeta os buckets existentes. |
| Capacidade do kub-30 | *não verificado* | Os requests são 250m de CPU e 1Gi de memória, e os 4 workers têm 12 CPU e 20 GiB cada. A ocupação atual não foi medida (`kubectl describe nodes`). |
| Capacidade do s3-03 (NAS) | *não verificado* | O espaço livre do NAS não foi consultado. O s3-03 também guarda os backups do Velero e do CNPG. |
| Versão | n/a | É implantação nova: 9.1.1 Production, publicada em 2026-11-17 (mais de 7 dias). |
| Dados | *descartado* | Não há dados anteriores. O PVC é novo, com classe `-retain`. |
| Segurança | *confirmado* (controlado) | O hml fica só pela VPN. PSA `restricted`, raiz somente leitura, sem token de ServiceAccount, debug só no loopback. Os segredos ficam só no Secret do cluster (incluído no backup do Velero), e o script não imprime valores. |
| Efeito colateral: backup | *confirmado* | Os schedules do Velero (`daily`, `weekly`, `monthly`) não filtram namespace, então o `opencloud-hml` entra sozinho nos backups e aumenta o volume no `velero-kub-30-gtec-public`. |
| Efeito colateral: Keycloak pelo nome público (NAT hairpin) | *não verificado* | Pela VM `ubuntu` (rede do Mac), o issuer respondeu 200 pelo nome e pelo VIP 10.100.20.21. De dentro de um pod do kub-30, ainda não foi testado; o teste está na etapa 6 do plano. |

**Backup da configuração atual:** não se aplica, porque não há configuração anterior do OpenCloud. No Keycloak, exporte o realm `gtec` do hml antes de alterá-lo (console, Realm settings → Action → Partial export).

## Plano

Os comandos ficam no ambiente de comandos de projeto (`orb -m ubuntu` no macbook), com `KUBECONFIG=/home/jhordano/.kube/kub-30-gtec-public.yaml`.

1. **RustFS s3-03** (console `s3-03-console.infra`, pela VPN): crie o bucket `opencloud-hml` e uma conta de serviço com política restrita a `arn:aws:s3:::opencloud-hml` e `arn:aws:s3:::opencloud-hml/*`. Digite a access key e a secret key quando o `criar-secret.sh` pedir.
2. **Keycloak hml** (`keycloak-hml.infra`, realm `gtec`): crie as roles, os grupos, o scope `opencloud-roles` e os 4 clientes, conforme o README, seção "Pré-requisitos". Coloque pelo menos um usuário de teste em cada grupo.
3. **Validação local:** `bash scripts/verificar-manifestos.sh`. O resultado esperado é "Tudo certo"; o KSV-0109 é falso positivo.
4. **Namespace e Secret:**
   ```bash
   kubectl apply -f overlays/hml/namespace.yaml
   bash scripts/criar-secret.sh hml
   kubectl -n opencloud-hml describe secret opencloud-secret      # só nomes e tamanhos: 11 chaves
   ```
5. **Aplicação:**
   ```bash
   kubectl diff -k overlays/hml
   kubectl apply -k overlays/hml
   kubectl -n opencloud-hml rollout status deploy/opencloud --timeout=10m
   ```
6. **Saídas de dentro do pod:** os comandos estão no README, seção "Validação". Confira se o IP do Keycloak que o pod resolve está na NetworkPolicy. Se a descoberta OIDC falhar, aplique a alternativa da seção "Keycloak de dentro do cluster" (é outra alteração).
7. **DNS e NetBird:** publique `cloud.hml.gtec.ifro.edu.br` com NetBird-Only Access, apontando para 10.100.30.21 com HTTPS e Preserve Full Path. Faça o teste funcional pela VPN, conforme a lista do README.

## Rollback

| Depois do passo | Como voltar |
|---|---|
| 1 | Apague o bucket vazio e a conta de serviço no console do RustFS. |
| 2 | Apague os clientes, o scope, os grupos e as roles `opencloud*`, ou importe o export parcial do realm. |
| 4–5 | `kubectl delete -k overlays/hml`. O PV continua por causa do `-retain`: apague o PV e o disco no Proxmox só de propósito. Depois `kubectl delete ns opencloud-hml`. |
| 7 | Remova o serviço no NetBird. |

O tempo estimado é menos de 15 minutos. Nenhum passo afeta serviços existentes.

## Janela

Não precisa de janela: é um serviço novo, só pela VPN. Quem acompanha é o usuário.

## Verificação

- pod `Running` e `Ready`, `restartCount` parado;
- nenhum `error|fatal|x509|read-only` relevante no log;
- login pela VPN com usuário do grupo: funciona;
- usuário fora do grupo: recusado;
- upload acima de 100 MB, download, versões, lixeira, link público e cliente desktop: funcionam;
- depois de um `rollout restart`, os dados continuam lá;
- objetos aparecem no bucket `opencloud-hml`.

## Resultado

Executado em 2026-12-04, com sucesso. Desvios do plano:

- **Keycloak de dentro do pod:** `keycloak-hml` resolve no cluster para o VIP do kub-20 (10.100.20.21), que serve certificado da GTEC Internal Root CA. A descoberta OIDC falhou com `x509: certificate signed by unknown authority`; a CA foi somada ao `opencloud-ca-extra` no overlay hml (commit `c62c0fd`).
- **Nome:** o hml ficou em `cloud.hml.gtec.ifro.edu.br` (nome publicado no NetBird).
- **Login recusado** com `role claim does not yield an OpenCloud role: no roles in user claims` até a revisão do Keycloak (mapper e atribuição das roles aos grupos).
- **Link público** exigia senha: o padrão da v9.1.1 é exigir. Corrigido com `OC_SHARING_PUBLIC_SHARE_MUST_HAVE_PASSWORD=false` (commit `932201c`).
- **Secret:** criado só no cluster, sem Vault.

Verificação: login de usuário do grupo ok; usuário fora do grupo recusado; upload de 228 MiB no S3 (objeto conferido no console do RustFS; o painel do bucket mostrou valor parcial no início); lixeira ok; link público sem senha ok; `rollout restart` com os metadados preservados (107/107); log sem erros. Cliente desktop e versões não testados.
