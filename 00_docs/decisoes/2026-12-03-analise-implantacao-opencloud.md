# Análise: implantação do OpenCloud no kub-30-gtec-public (2026-12-03)

**Status:** análise concluída. Os itens marcados *proposta* ainda dependem de decisão do usuário, que acontece no provisionamento (skill `provisionando-servicos-no-kubernetes`). Os marcados *decidido* foram confirmados pelo usuário.

## Objetivo

Implantar o [OpenCloud](https://opencloud.eu/en/opencloud-community) ([opencloud-eu/opencloud](https://github.com/opencloud-eu/opencloud)) no cluster `kub-30-gtec-public`, seguindo os requisitos de `00_restricoes/requisitos.md`:

- banco de dados centralizado no CloudNativePG;
- armazenamento em bucket S3.

## Fontes

As páginas da documentação foram lidas no fonte de docs.opencloud.eu, em <https://github.com/opencloud-eu/docs/blob/main/>, em 2026-12-03:

- `docs/admin/getting-started/requirements.md`: requisitos. Não há banco de dados; o dimensionamento está lá.
- `docs/admin/configuration/storage/decomposeds3.md`: driver S3.
- `docs/admin/configuration/authentication-and-user-management/keycloak.md` e `external-idp.md`: Keycloak externo.
- `docs/admin/maintenance/backup.md`: backup.
- `docs/admin/resources/lifecycle.md` e `static/templates/release-dates.md`: canais e versões.
- `docs/_static/env-vars/*`: variáveis dos serviços (storage-users, nats, notifications).

Também foram consultados:

- <https://github.com/opencloud-eu/opencloud/releases>
- <https://github.com/opencloud-eu/opencloud-compose>: o único método aberto e oficial de implantação. Tem o `.env.example` e o realm de exemplo em `config/keycloak/`.
- <https://github.com/opencloud-eu/helm>: chart comunitário, **arquivado**.

A infraestrutura existente foi levantada nos repositórios vizinhos em `01-kub/` e no inventário global da base, só com leitura.

## Versão

| Canal | Versão | Data | Observação |
|---|---|---|---|
| Production | **9.1.1** | 2026-11-17 | QA completo, sai mais ou menos a cada 6 meses. Imagem `opencloudeu/opencloud`. |
| Rolling | 9.2.0 | 2026-11-17 | Sai a cada 3 semanas, com suporte só da comunidade. Imagem `opencloudeu/opencloud-rolling`. |
| LTS | 4.0.10 | — | Só com assinatura comercial. |

**Proposta:** Production 9.1.1, com tag fixa. A versão saiu há 16 dias, fora da janela de 7 dias da regra global §12.

## Constatações que mudam a proposta original

| Requisito | O que a documentação diz | Consequência |
|---|---|---|
| Banco no CNPG | Requisitos: "Database: None". Os metadados ficam no próprio storage (xattrs ou arquivos `.mpk`) e o cache/registry fica no NATS JetStream KV, embutido. O único driver SQL, o `owncloudsql`, serve só para migrar do ownCloud 10. | **Nada a criar no `gtec-kub-postgres`.** O único banco envolvido é o do Keycloak, que já está no CNPG. |
| Armazenamento em S3 | O `decomposeds3` grava no S3 **só o conteúdo dos arquivos** (blobs). Metadados, configuração, dados de sistema e o LDAP embutido (`idm`) exigem um **filesystem POSIX** com consistência read-after-write. A doc avisa: "No Migration Path" entre drivers. | São necessários **o bucket e um PVC**. O driver escolhido é definitivo. |
| HPA 2–10 (padrão do ambiente) | Mais de uma réplica de storage-users exige um PVC **RWX** (CephFS, ou NFS 4.2+ com `noac`) e cache diferente de `memory`. O serviço de busca não escala. | O kub-30 só tem `proxmox-ceph-*`, que é **RWO**; o CephFS existe só no kub-50. **Exceção proposta:** 1 réplica fixa, binário único, sem HPA. A doc estima 2 cores e 8 GB para até 1.000 usuários. |
| Helm | O chart comunitário foi arquivado. Charts "production-ready" só existem na assinatura comercial. Não há operator. | **Proposta:** manifestos Kustomize próprios (`base/` + `overlays/hml` e `overlays/prd`), usando o compose oficial como referência das variáveis. O modelo é `gtec-kub-evolutionapi`. |
| Keycloak | Funciona com autoprovisionamento (`PROXY_AUTOPROVISION_ACCOUNTS=true`, `PROXY_ROLE_ASSIGNMENT_DRIVER=oidc`, claim `roles`). Continua precisando de um LDAP gravável, e o `idm` embutido atende. São 4 clientes públicos com PKCE: `web`, `OpenCloudDesktop`, `OpenCloudAndroid` e `OpenCloudIOS`. | Os clientes são criados à mão no realm `gtec`, porque não há realm como código. O IdP embutido fica desligado (`OC_EXCLUDE_RUN_SERVICES=idp`). |

## O que já existe e será reaproveitado

| Necessidade | O que existe | Onde está documentado |
|---|---|---|
| Objetos (S3) | RustFS 1.0.7 no kub-10, tiers s3-01 (Ceph HDD), s3-02 (Ceph SSD) e s3-03 (NFS). Os pods acessam pelo endpoint interno `s3-0N.local.gtec.ifro.edu.br` (regra R7, NAT hairpin). Cada app tem um bucket e uma chave, e a chave fica no Vault. | `gtec-kub-rustfs/README.md`, `gtec-kub-rustfs/00_restricoes/README.md` |
| TLS do S3 | Certificado **autoassinado** por tier. A CA interna não emite mais, porque a chave foi perdida. A aplicação confia montando o certificado do destino num diretório extra (`SSL_CERT_DIR`, Go, que soma ao trust store do sistema; `SSL_CERT_FILE` o substituiria), como faz a evolutionapi com o seu bundle. | `gtec-kub-evolutionapi/scripts/criar-ca-bundle-prd.sh` |
| Identidade | Keycloak, realm `gtec`: `keycloak.gtec.ifro.edu.br` (prd) e `keycloak-hml.gtec.ifro.edu.br` (hml). | `gtec-kub-keycloak/`, `gtec-kub-openwebui/README.md` (procedimento de cliente) |
| Entrada | `rke2-ingress-nginx` no VIP 10.100.30.21. Publicação pela internet via NetBird. | `00-iac/gtec-kub-nn/manifests/ingress-vip/` |
| Segredos | `kubectl create secret` com os valores vindos do Vault. Não há External Secrets. | `gtec-kub-apps/docs/secrets-management.md` |
| Rede | NetworkPolicy padrão restritiva: entrada só do ingress-nginx; saída só para DNS, S3, Keycloak e o que mais for necessário. | `gtec-kub-evolutionapi/base/networkpolicy.yaml` |
| Padrões do kub-30 | PSA `baseline`, tag imutável, NetworkPolicy obrigatória, `automountServiceAccountToken: false`, requests e limits. | `gtec-kub-apps/00_docs/auditorias/2026-11-10-auditoria-kub-30-gtec-public.md` |

## Riscos

1. **Backup** (em 2026-12-03 o usuário aceitou o risco: fica só o Velero; ver Decisões). O RustFS ainda **não tem backup externo**: ele está previsto para as fases 2 e 3 do desenho do RustFS. Para um backup consistente do OpenCloud é preciso parar a instância ou tirar um snapshot, e o PVC de metadados e o bucket precisam ser salvos **juntos**. Sem isso, os arquivos dos usuários ficam sem cópia.
2. **Compatibilidade do RustFS com o `decomposeds3`.** Não está documentada: a doc cita MinIO, AWS e Hetzner. Validar no hml com upload multipart, versões, lixeira e arquivos grandes.
3. **Bugs conhecidos** (issues abertas em `opencloud-eu/opencloud`):
   - #3989: o fluxo de eventos não reconecta depois de mais de 2 minutos sem NATS, e o pod continua Ready.
   - #3796: um panic do search derruba o processo inteiro.
   - #518 e #704: o `decomposeds3` não apaga versões antigas e deixa diretórios vazios.
   - #4207: a limpeza da lixeira para no primeiro item que falha.
   - #909: falha no refresh do token OIDC.
4. **SIGKILL pode deixar os metadados inconsistentes.** Usar um `terminationGracePeriodSeconds` folgado e estratégia `Recreate`.
5. **Ponto único de falha.** Com 1 réplica, atualizações e falhas do nó causam indisponibilidade.

## Não verificado

- Se o cert-manager está instalado no kub-30: os repositórios são inconsistentes (uns usam `letsencrypt-prod`, a evolutionapi usa autoassinado).
- Se a imagem do OpenCloud roda sob PSA `baseline` (UID, capacidades).
- A descoberta OIDC do pod até o issuer público do Keycloak (NAT hairpin e DNS split-horizon).
- Se as próprias sondas de saúde do OpenCloud servem para liveness e readiness.

## Fora do escopo inicial (`00_ideias/`)

Collabora ou ONLYOFFICE (edição online via WOPI), SMTP para notificações, ClamAV, Tika e OpenSearch, versionamento ou object lock do bucket, e réplicas com RWX.

## Decisões

| Item | Status |
|---|---|
| Ambientes `hml` e `prd`, namespaces `opencloud-hml` e `opencloud-prd` | **decidido** (usuário, 2026-12-03) |
| Perfis da base `infra-redes` + `sec-kubernetes` | **decidido** (usuário, 2026-12-03) |
| Sem banco no CNPG para o OpenCloud | constatação (não há o que decidir) |
| Production 9.1.1, binário único, PSA `restricted`, recursos 500m/2Gi–2 CPU/6Gi (prd) e 250m/1Gi–1 CPU/3Gi (hml), sem SMTP, Collabora nem ClamAV na fase 1 | **decidido** (usuário, 2026-12-03) |
| `decomposeds3` com buckets `opencloud-hml` e `opencloud-prd` no **s3-03** | **decidido** (usuário, 2026-12-03). Foi recomendado o s3-01; o s3-03 concentra arquivos e backups no mesmo NAS (risco aceito) |
| PVC `proxmox-ceph-hdd15k-retain`, 20Gi prd / 10Gi hml | **decidido** (usuário, 2026-12-03) |
| 1 réplica fixa, sem HPA (exceção ao padrão 2–10) | **decidido** (usuário, 2026-12-03) |
| Manifestos Kustomize próprios, modelo `gtec-kub-evolutionapi` | **decidido** (feitos em 2026-12-03) |
| Keycloak `gtec` com autoprovisionamento e `idm` embutido; acesso só para quem está num grupo com role `opencloud*` | **decidido** (usuário, 2026-12-03) |
| Exposição: prd na internet (domínio inteiro, debug fechado); hml só pela VPN | **decidido** (usuário, 2026-12-03) |
| NetBird → ingress por HTTPS com o certificado padrão do ingress, como o metabase | **decidido** (usuário, 2026-12-03) |
| Links públicos permitidos sem senha obrigatória | **decidido** (usuário, 2026-12-03) |
| Backup: só o Velero (PVC diário, com o pod rodando); bucket sem cópia até o backup externo do RustFS | **decidido** (usuário, 2026-12-03), **risco aceito** |
| Cota padrão por role: **hml sem cota**; **prd com cota** por role (valores a definir na implantação da prd) | **decidido** (usuário, 2026-12-04) |

## Fatos levantados no provisionamento (2026-12-03, leitura no cluster)

- O kub-30 tem **Velero** com kopia e schedules diário (7 dias), semanal (30 dias) e mensal (1 ano) para todos os namespaces, gravando no bucket `velero-kub-30-gtec-public` do s3-03.
- O kub-30 **não tem cert-manager** (não existe a CRD `clusterissuer`). As anotações `letsencrypt-prod` dos vizinhos não têm efeito.
- O único LoadBalancer é o VIP do ingress-nginx (10.100.30.21). Os serviços publicados entram por ele.
- Não há VolumeSnapshotClass, CiliumNetworkPolicy nem CiliumClusterwideNetworkPolicy.
- O certificado autoassinado do RustFS cobre os três tiers (`s3-0N.local`) e vale até 2036.
- O OpenCloud 9.1.1 roda como UID 1000, e a porta de debug escuta só no loopback (o `/config` expõe segredos). A sonda é `opencloud proxy health`.

## Cota padrão (levantado em 2026-12-04, código da v9.1.1)

- A cota padrão dos espaços pessoais é definida **por role** no proxy, na chave `role_quotas` do `proxy.yaml`. Não há variável de ambiente (`RoleQuotas` só tem tag `yaml`). Fonte: `docs/admin/configuration/storage/set-default-quota.md` e `services/proxy/pkg/middleware/create_home.go`.
- Ela é aplicada só na criação do espaço pessoal (primeiro login). **Usuários que já existem não são afetados**; a cota deles se ajusta à mão no web.
- IDs das roles: User `d7beeea8-8ff4-406b-8fb6-ab2dd81e6b11`, SpaceAdmin `2aadd357-682c-406b-8874-293091995fdd`, Admin `71881883-1768-46bd-a24d-a356a2afdf7f`, Guest `38071a68-456a-4553-846a-fa67bf5596cc`.
- `OC_SPACES_DEFAULT_QUOTA` vale só para **espaços de projeto** criados pela API (`graph/pkg/service/v0/drives.go`).
- `OC_SPACES_MAX_QUOTA` (cota máxima global) é passada aos drivers `decomposed` e `posix`, mas **não ao `decomposeds3`** (`storage-users/pkg/revaconfig/drivers.go`).
- Plano para a prd: `overlays/prd/proxy.yaml` gerado como ConfigMap e montado com `subPath` em `/etc/opencloud/proxy.yaml`, dentro do `emptyDir` que já ocupa `/etc/opencloud`. Validar com um usuário novo. Os valores por role ficam para a implantação da prd.
