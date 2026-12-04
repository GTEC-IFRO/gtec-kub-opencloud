# gtec-kub-opencloud

Manifestos Kustomize do [OpenCloud](https://opencloud.eu/en/opencloud-community) ([opencloud-eu/opencloud](https://github.com/opencloud-eu/opencloud)) no cluster `kub-30-gtec-public` do GTEC/IFRO.

**Estado:** os manifestos estão escritos e validados com `kubectl kustomize`, `trivy config` e `kubectl apply --dry-run=server`. Ainda não foram aplicados no cluster. A ordem de implantação está em [00_docs/mudancas/2026-12-03-implantacao-hml.md](00_docs/mudancas/2026-12-03-implantacao-hml.md).

| Tema | Onde |
|---|---|
| Requisitos do usuário | [00_restricoes/requisitos.md](00_restricoes/requisitos.md) |
| Análise de arquitetura e decisões | [00_docs/decisoes/2026-12-03-analise-implantacao-opencloud.md](00_docs/decisoes/2026-12-03-analise-implantacao-opencloud.md) |
| Serviços usados | [00_inventario/escopo.md](00_inventario/escopo.md) |
| Ideias para a fase 2 | [00_ideias/2026-12-03-fase-2.md](00_ideias/2026-12-03-fase-2.md) |

## Parâmetros

| | hml | prd |
|---|---|---|
| Namespace | `opencloud-hml` | `opencloud-prd` |
| URL | `https://cloud.hml.gtec.ifro.edu.br` (só VPN) | `https://cloud.gtec.ifro.edu.br` (internet) |
| Keycloak (realm `gtec`) | `keycloak-hml.gtec.ifro.edu.br` | `keycloak.gtec.ifro.edu.br` |
| Bucket (RustFS s3-03) | `opencloud-hml` | `opencloud-prd` |
| PVC de metadados | 10Gi `proxmox-ceph-hdd15k-retain` | 20Gi `proxmox-ceph-hdd15k-retain` |
| Recursos (requests / limits) | 250m, 1Gi / 1 CPU, 3Gi | 500m, 2Gi / 2 CPU, 6Gi |

A imagem é `opencloudeu/opencloud:9.1.1`, do canal Production, publicada em 2026-11-17. Ela é fixada por tag e por digest (`sha256:d7d5b547…31cd51`) no `kustomization.yaml` de cada overlay.

## Arquitetura

```text
internet ──TLS──► NetBird ──HTTPS──► ingress-nginx (10.100.30.21) ──HTTP:9200──► opencloud (1 pod)
                                                                                  ├─ PVC RWO /var/lib/opencloud
                                                                                  │    metadados, idm (LDAP), NATS, índice de busca
                                                                                  ├─► RustFS s3-03.local (10.100.10.21:443)  conteúdo dos arquivos
                                                                                  └─► Keycloak realm gtec (443)               OIDC
```

- O OpenCloud roda em **binário único** (`opencloud server`). O IdP embutido fica desligado; o LDAP embutido (`idm`) continua ligado, porque o OpenCloud exige um LDAP gravável próprio. As contas são criadas no primeiro login (autoprovisionamento), a partir do token do Keycloak.
- **Não há banco relacional.** O OpenCloud não usa PostgreSQL; a explicação está na análise.
- **Não há `opencloud init`.** Toda a configuração vem por variáveis de ambiente:
  - o ConfigMap `opencloud-config` (base + patch do overlay) traz a configuração e os UUIDs fixos do ambiente;
  - o Secret `opencloud-secret`, criado fora do Git, traz as senhas.

## Exceções aos padrões

| Padrão | Exceção | Motivo |
|---|---|---|
| HPA 2–10 | `replicas: 1`, `strategy: Recreate`, sem HPA | O PVC de metadados é RWO (o kub-30 não tem StorageClass RWX). O NATS, o LDAP e o índice de busca são locais e aceitam um único escritor, e a busca não escala. Ver `base/deployment.yaml`. |
| Tier do S3 | Buckets no **s3-03 (NAS NFS)** | Decisão do usuário (2026-12-03). **Risco aceito:** o s3-03 também guarda os backups do Velero (`velero-kub-30-gtec-public`) e do CNPG. Perder o NAS leva os arquivos e os backups juntos. |
| Backup | **Só o Velero** | Decisão do usuário (2026-12-03), risco aceito. O Velero copia o PVC todo dia às 02:00 (kopia, com o pod rodando; a documentação recomenda a instância parada). **O bucket não tem cópia** até existir o backup externo do RustFS (fase 2 do RustFS). |
| Grupos do Keycloak | **Não sincronizados** (`PROXY_AUTOPROVISION_CLAIM_GROUPS=opencloud_groups`, claim inexistente) | Decisão do usuário (2026-12-04). O padrão (`groups`) criava no OpenCloud todos os grupos do usuário no realm, inclusive os de outras aplicações, visíveis na busca de compartilhamento. O token da prd traz `groups`; o do hml, não. Para compartilhar com grupos no futuro: mapper com claim próprio só para os grupos do OpenCloud. |
| Links públicos | Permitidos **sem senha obrigatória** | Decisão do usuário (2026-12-03). O padrão da v9.1.1 é exigir senha; a liberação vem de `OC_SHARING_PUBLIC_SHARE_MUST_HAVE_PASSWORD=false` (`base/configmap.yaml`). Cada usuário decide a senha por link. |
| TLS no Ingress | O Secret `opencloud-<amb>-tls` não existe | É o mesmo padrão do metabase: o kub-30 não tem cert-manager, o ingress-nginx serve o certificado padrão e o TLS público termina no NetBird. |
| Pod Security | `restricted` (os vizinhos usam `baseline`) | A imagem roda como 1000:1000 e aceita o perfil mais rígido. |
| Raiz do container | `readOnlyRootFilesystem: true` | Não é documentado para o servidor completo; **confirmar no hml**. Se aparecer "read-only file system" no log, acrescente um `emptyDir` para o caminho citado. |
| `trivy` KSV-0109 | Falso positivo | O ConfigMap tem as chaves `PROXY_OIDC_ACCESS_TOKEN_VERIFY_METHOD` (valor `jwt`) e `OC_SHARING_PUBLIC_SHARE_MUST_HAVE_PASSWORD` (valor `false`); os nomes contêm "TOKEN" e "PASSWORD", mas não são segredos. |

## Superfícies

O OpenCloud não tem área administrativa separada: a administração é feita pela role `opencloudAdmin` dentro do web. Os clientes desktop e mobile usam `/.well-known/webfinger`, `/status.php`, `/ocs`, `/graph`, `/dav` e `/remote.php`. Por isso o domínio de prd é publicado inteiro.

| Superfície | Caminho ou porta | prd | hml |
|---|---|---|---|
| Web, login OIDC, APIs (`/graph`, `/ocs`, `/dav`, `/remote.php`, `/data` TUS, `/archiver`, `/app`, `/api/v0/settings`) | 9200 | internet (NetBird) | só VPN (NetBird-Only) |
| Links públicos (`/s/…`, `/dav/public-files/`) | 9200 | internet, sem login | só VPN |
| OCM/ScienceMesh (`/ocm/`, `/sciencemesh/`) | 9200 | publicado com o domínio (o serviço roda por padrão) | só VPN |
| Debug, saúde, métricas, `/config` (expõe segredos) | 127.0.0.1:9205 | **fechada** (loopback do pod, fora de qualquer Service) | fechada |
| NATS, LDAP do idm, gRPC internos | loopback | fechada | fechada |

O teste de fora, depois de publicar, está no registro de mudança.

## Pré-requisitos fora do cluster

Quem executa é o usuário. São alterações em serviços compartilhados (nível 2), e cada uma está detalhada no registro de mudança.

1. **RustFS s3-03:** criar o bucket `opencloud-<amb>` e uma conta de serviço com política restrita a esse bucket (regras R5 e R7 do `gtec-kub-rustfs`). As chaves são digitadas no `criar-secret.sh` e ficam só no Secret do cluster.
2. **Keycloak** (realm `gtec` no Keycloak do ambiente):
   1. Crie as realm roles `opencloudAdmin`, `opencloudSpaceAdmin`, `opencloudUser` e `opencloudGuest`. Nenhuma delas vai nas roles padrão do realm.
   2. Crie os grupos (nomes sugeridos `opencloud-usuarios` e `opencloud-admins`, a confirmar). Mapeie os grupos para as roles: usuários para `opencloudUser`, administradores para `opencloudAdmin`. **Quem não tiver role não entra.**
   3. Crie o client scope `opencloud-roles` com o mapper "User Realm Role", claim `roles`, multivalorado e incluído no ID token, no access token e no userinfo. Um scope próprio evita mexer no scope `roles` padrão, que é compartilhado pelas outras aplicações do realm. No mesmo scope, acrescente um mapper **Audience** com *Included Custom Audience* `opencloud` e *Add to access token* ligado: o proxy só aceita tokens com esse `aud` (`PROXY_OIDC_AUDIENCES`).
   4. Crie os clientes, todos **públicos**, com Standard Flow, PKCE S256 e **Direct Access Grants desligado**. Todos recebem os default scopes `basic` (no Keycloak 25 ou mais novo é ele que traz o claim `sub`; sem ele o autoprovisionamento quebra), `web-origins`, `profile`, `email` e `opencloud-roles`:

      | Client ID | Redirect URIs | Web origins | Scope opcional |
      |---|---|---|---|
      | `opencloud-web` | `https://<host>/`, `https://<host>/oidc-callback.html`, `https://<host>/oidc-silent-redirect.html` | `https://<host>` | — |
      | `OpenCloudDesktop` | `http://127.0.0.1`, `http://localhost` | — | `offline_access` |
      | `OpenCloudAndroid` | `oc://android.opencloud.eu` | — | `offline_access` |
      | `OpenCloudIOS` | `oc://ios.opencloud.eu` | — | `offline_access` |

      Os IDs dos clientes nativos são fixos nos aplicativos e não podem ser renomeados. A fonte é `opencloud-compose` (branch `stable-9.1`), em `config/keycloak/clients/`.
3. **DNS e NetBird:**
   - prd: `cloud.gtec.ifro.edu.br`, publicado no proxy reverso do NetBird apontando para o ingress (10.100.30.21) com HTTPS, como o metabase, e com *Preserve Full Path*.
   - hml: `cloud.hml.gtec.ifro.edu.br`, com NetBird-Only Access.

## Implantação

Use o ambiente de comandos de projeto; no macbook, prefixe com `orb -m ubuntu`. A ordem é: hml completo, depois prd.

```bash
export KUBECONFIG=/home/jhordano/.kube/kub-30-gtec-public.yaml
bash scripts/verificar-manifestos.sh                          # render + padrões + trivy
kubectl apply -f overlays/hml/namespace.yaml                  # namespace com PSA restricted
bash scripts/criar-secret.sh hml                             # pede as chaves do S3 sem eco
kubectl diff -k overlays/hml                                  # conferir antes
kubectl apply -k overlays/hml
kubectl -n opencloud-hml rollout status deploy/opencloud --timeout=10m
```

`scripts/criar-secret.sh` funciona assim:
- Padrão do projeto (decisão do usuário, 2026-12-04): sem Vault. Gera as senhas internas, pede as chaves do bucket sem eco e cria o Secret, que é a única cópia dos valores.
- Opcional, com `VAULT_KV_PATH`: lê os valores do Vault se o caminho existir; senão, gera e grava no Vault antes de criar o Secret.
- Não sobrescreve um Secret existente.

## Validação

O hml é a etapa de validação. Cada saída deve ser testada de dentro do pod, com o nome que a aplicação usa:

```bash
P="kubectl -n opencloud-hml exec deploy/opencloud --"
$P nslookup s3-03.local.gtec.ifro.edu.br                  # esperado: 10.100.10.21
$P nslookup keycloak-hml.gtec.ifro.edu.br                 # anote o IP: está na NetworkPolicy?
# alcance (qualquer resposta HTTP, até 403, prova DNS + TCP + TLS; timeout = NetworkPolicy/firewall)
$P wget -S --no-check-certificate -T 10 -O /dev/null https://s3-03.local.gtec.ifro.edu.br/ 2>&1 | head -3
$P wget -q -T 10 -O - https://keycloak-hml.gtec.ifro.edu.br/realms/gtec/.well-known/openid-configuration | head -c 120; echo
kubectl -n opencloud-hml logs deploy/opencloud | grep -iE 'error|fatal|read-only|x509|certificate' | head
curl -sk --resolve cloud.hml.gtec.ifro.edu.br:443:10.100.30.21 https://cloud.hml.gtec.ifro.edu.br/status.php
```

O `wget` do busybox da imagem serve para testar o alcance. Ele não usa o certificado extra que o processo Go recebe por `SSL_CERT_DIR`. A cadeia TLS do S3 é confirmada pelo teste funcional (upload grande, download, versões, lixeira) e pela ausência de `x509` no log.

Teste funcional pela VPN:
- login com um usuário do grupo, que deve entrar;
- login com um usuário fora do grupo, que deve ser recusado;
- admin com `opencloudAdmin`;
- upload pequeno e grande (acima de 100 MB, multipart no S3), download, versões, lixeira, link público;
- cliente desktop;
- reinício do pod (`kubectl rollout restart`), conferindo que tudo continua lá.

### Pendências a validar no hml

- **`PROXY_OIDC_AUDIENCES=opencloud`** (base, 2026-12-04): exige o mapper Audience no scope `opencloud-roles`. Validado no hml em 2026-12-04 (login no web com o mapper Audience); cliente desktop não testado.
- O PVC montado em `/var/lib/opencloud` esconde o diretório vazio `web/assets/apps` da imagem. O web usa os assets embutidos, então um aviso sobre esse caminho no log é esperado.
- O sistema de arquivos raiz somente leitura (`readOnlyRootFilesystem`), ver Exceções.
- **Vulnerabilidades da imagem** (`trivy image`, 2026-12-03, HIGH e CRITICAL com correção): 15 HIGH e nenhuma CRITICAL.
  - Pacotes Alpine: busybox, openssl (libcrypto3/libssl3, QUIC) e libxml2 (7 CVEs).
  - Go stdlib 1.26.9 (`crypto/x509`).

  **Risco aceito para a prd** (decisão do usuário, 2026-12-04): o scan refeito nesse dia deu o mesmo resultado (15 HIGH, 0 CRITICAL) e não havia 9.1.x mais nova. A 9.1.1 sobe como está; refaça o `trivy image` a cada 9.1.x nova do canal Production e promova a versão pelo hml.

### Cota padrão (só prd)

A prd monta `overlays/prd/proxy.yaml` em `/etc/opencloud/proxy.yaml` com `role_quotas`: `opencloudUser` 5 GiB, `opencloudGuest` 1 GiB, Admin e SpaceAdmin sem limite (decisão do usuário, 2026-12-04). Vale só para usuários novos; o hml fica sem cota. Confirmado na prd em 2026-12-04: o primeiro `opencloudUser` novo recebeu 5 GiB. Detalhes na análise, seção "Cota padrão".

### Keycloak de dentro do cluster

O DNS interno resolve os dois Keycloaks para o VIP do ingress do kub-20 (10.100.20.21), que já está liberado na NetworkPolicy. O VIP serve certificados que não estão no trust store da imagem, então cada overlay soma o seu ao ConfigMap `opencloud-ca-extra` (`behavior: merge`), lido por `SSL_CERT_DIR`:

| Ambiente | Certificado servido pelo VIP | Arquivo no overlay |
|---|---|---|
| hml | emitido pela GTEC Internal Root CA (válida até 2036) | `overlays/hml/certs/gtec-internal-root-ca.crt` |
| prd | autoassinado `CN=keycloak.gtec.ifro.edu.br` (válido até 2029-10-15) | `overlays/prd/certs/keycloak-prd.crt` |

Sem eles, a descoberta OIDC falha com `x509: certificate signed by unknown authority` (confirmado no hml em 2026-12-04). **Quando o certificado autoassinado do Keycloak de prd for trocado, troque também o arquivo do overlay**, senão o login para.

## Backup e restauração

- **PVC:** o Velero faz backup diário às 02:00 (retenção de 7 dias), semanal (30 dias) e mensal (1 ano) de todos os namespaces, com cópia dos volumes (kopia) para `velero-kub-30-gtec-public` no s3-03. A cópia é feita com o pod rodando.
- **Bucket:** sem cópia (risco aceito, ver Exceções).
- **Restauração:**
  1. pare o Deployment (`kubectl scale --replicas=0`, alteração);
  2. restaure o namespace pelo Velero;
  3. confirme que o bucket corresponde à data do backup do PVC;
  4. suba de novo.

  Metadados e blobs de datas diferentes deixam arquivos órfãos ou faltando.
- **Segredos:** ficam só no Secret `opencloud-secret`, que o Velero inclui no backup do namespace. Perder o Secret sem backup obriga a recriar as senhas internas, o que invalida o LDAP embutido e os tokens já emitidos. Os UUIDs estão no Git, no `configmap-patch.yaml` de cada overlay. **Não troque os UUIDs depois da primeira subida.**

## Rollback

- **Antes de haver dados:** `kubectl delete -k overlays/<amb>`. O PV continua por causa do `-retain` e o bucket fica no RustFS. Apague-os conscientemente, se for o caso.
- **Configuração:** reaplique a versão anterior do repositório (`git checkout <commit> -- overlays base`, depois `kubectl apply -k`) e reinicie o pod com `kubectl -n opencloud-<amb> rollout restart deploy/opencloud`. O ConfigMap `opencloud-config` e o Secret não têm hash no nome, então mudar um deles não reinicia o pod sozinho.
- **Versão:** o driver `decomposeds3` não tem migração. Voltar de versão só com a restauração do backup feito antes da atualização.

## Atualização de versão

A versão homologada prevalece, e trocar de versão é alteração de nível 2. O caminho é:
1. ler as notas de versão e o guia de upgrade (`docs/admin/maintenance/upgrade/`);
2. trocar `newTag` e `digest` em `overlays/hml/kustomization.yaml`;
3. validar no hml;
4. promover para `overlays/prd`.

## Fontes

- Documentação oficial: <https://github.com/opencloud-eu/docs> (requirements, decomposeds3, keycloak, external-idp, backup, docker-external-proxy, lifecycle), lida em 2026-12-03.
- Código da v9.1.1: `opencloud/docker/Dockerfile.multiarch` (usuário 1000), `services/proxy/pkg/command/health.go` (sonda), `pkg/init/init.go` (segredos), `services/*/pkg/config` (variáveis).
- `opencloud-compose`, branch `stable-9.1`: `docker-compose.yml`, `idm/external-idp.yml`, `storage/decomposeds3.yml`, `config/opencloud/csp.yaml`, `config/keycloak/`.
- Modelo de repositório: `gtec-kub-evolutionapi`.
