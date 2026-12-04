# Mudança: implantação do OpenCloud em produção (2026-12-04)

- **O quê:** primeira implantação do OpenCloud 9.1.1 no namespace `opencloud-prd` do kub-30, publicada na internet pelo NetBird em `cloud.gtec.ifro.edu.br`. Repete o hml validado (registro `2026-12-03-implantacao-hml.md`), com três diferenças: certificado do Keycloak de prd no overlay, cota padrão por role e validação de audience (`PROXY_OIDC_AUDIENCES=opencloud`, testada antes no hml).
- **Alvos:**
  - `kub-30-gtec-public`: namespace novo `opencloud-prd`;
  - RustFS `s3-03`: bucket `opencloud-prd` e uma conta de serviço;
  - `keycloak` (produção), realm `gtec`: roles, grupos, client scope `opencloud-roles` (com os mappers User Realm Role e Audience) e os 4 clientes;
  - Secret `opencloud-secret` só no cluster (`scripts/criar-secret.sh prd`);
  - NetBird e DNS: `cloud.gtec.ifro.edu.br`, **público**.

## Decisões (usuário, 2026-12-04)

| Item | Decisão |
|---|---|
| Endereço | `cloud.gtec.ifro.edu.br` |
| Imagem 9.1.1 com 15 HIGH / 0 CRITICAL corrigíveis | risco aceito; refazer o scan a cada 9.1.x nova |
| Cota padrão | `opencloudUser` 5 GiB, `opencloudGuest` 1 GiB, Admin e SpaceAdmin sem limite (só usuários novos) |
| Audience | `PROXY_OIDC_AUDIENCES=opencloud`, testado no hml antes |

## Análise de impacto (nível 2)

| Risco | Situação | Como foi verificado |
|---|---|---|
| **Perda de acesso** (SSH, VPN, firewall, gerência) | *descartado* | Nada muda em nó, rede ou firewall. A NetworkPolicy seleciona só os pods do namespace novo. |
| Colisão de host no ingress-nginx | *descartado* | `kubectl get ingress -A` em 2026-12-04: só `cloud.hml.gtec.ifro.edu.br` usa "cloud". |
| Manifestos aceitos pelo servidor | *confirmado* | `kubectl apply --dry-run=server` do render da prd (namespace trocado para `default`, porque `opencloud-prd` ainda não existe) em 2026-12-04: os 10 objetos aceitos, inclusive pelo webhook do ingress-nginx. |
| Keycloak de dentro do pod (certificado) | *confirmado* e tratado | No cluster, `keycloak.gtec.ifro.edu.br` resolve para 10.100.20.21, que serve certificado autoassinado (`CN=keycloak.gtec.ifro.edu.br`, até 2029-10-15, SHA-256 `8F:F7:…:C8:A4`). Ele está em `overlays/prd/certs/keycloak-prd.crt`. Mesmo cenário do hml, onde a correção funcionou. |
| Indisponibilidade de outros serviços (Keycloak de produção) | *não verificado* | O realm `gtec` de produção é compartilhado. Crie só objetos novos; não altere o scope `roles` padrão nem as roles padrão do realm. Exporte o realm antes. |
| Audience (`PROXY_OIDC_AUDIENCES`) | *confirmado* no hml | Passo 0 executado em 2026-12-04: mapper Audience no hml, variável aplicada e login no web ok (desktop não testado). Na prd, se o mapper faltar, ninguém entra: confira o `aud` no *Evaluate* antes do teste. |
| Cota por role | *confirmado* | Conferida na prd com o primeiro usuário novo `opencloudUser` (5 GiB). |
| Capacidade do kub-30 | *confirmado* | `kubectl describe nodes` em 2026-12-04: requests entre 6% e 77% de CPU por nó. O pod pede 500m e 2Gi. |
| Capacidade do s3-03 (NAS) | *não verificado* | Espaço livre do NAS não consultado. Guarda também os backups do Velero e do CNPG (risco aceito em 2026-12-03). |
| Versão | n/a | Implantação nova; 9.1.1 Production (2026-11-17), a mesma validada no hml. |
| Dados | *descartado* | Não há dados anteriores. PVC novo de 20Gi, classe `-retain`. |
| Segurança: exposição na internet | *confirmado* (controlado) | Domínio inteiro publicado (os clientes usam `/dav`, `/ocs`, `/graph`, `/remote.php`); debug só no loopback; só entra quem tem role `opencloud*`; links públicos sem senha obrigatória (decisão de 2026-12-03); imagem com 15 HIGH (risco aceito). |
| Efeito colateral: backup | *confirmado* | O Velero copia todos os namespaces; o bucket não tem cópia (risco aceito em 2026-12-03). |

**Backup da configuração atual:** não há configuração anterior do OpenCloud. No Keycloak de produção, exporte o realm `gtec` antes (Realm settings → Action → Partial export).

## Plano

Comandos no ambiente de comandos de projeto (`orb -m ubuntu` no macbook), com `KUBECONFIG=/home/jhordano/.kube/kub-30-gtec-public.yaml`.

0. **Audience no hml (antes de tudo):** no Keycloak hml, acrescente ao scope `opencloud-roles` um mapper **Audience** (*Included Custom Audience* `opencloud`, *Add to access token* On). Depois, aplique o overlay hml com `PROXY_OIDC_AUDIENCES=opencloud` e teste login no web e no desktop. Se falhar, remova a variável e reaplique.
1. **RustFS s3-03:** bucket `opencloud-prd` e conta de serviço com política restrita a `arn:aws:s3:::opencloud-prd` e `arn:aws:s3:::opencloud-prd/*`.
2. **Keycloak de produção** (`keycloak.gtec.ifro.edu.br`, realm `gtec`): o mesmo checklist do hml, com o mapper Audience e com as URIs de `cloud.gtec.ifro.edu.br`. Confira no *Evaluate*: `roles` e `aud` contendo `opencloud`.
3. **Validação local:** `bash scripts/verificar-manifestos.sh` ("Tudo certo"; KSV-0109 é falso positivo).
4. **Namespace e Secret:**
   ```bash
   kubectl apply -f overlays/prd/namespace.yaml
   bash scripts/criar-secret.sh prd
   kubectl -n opencloud-prd describe secret opencloud-secret      # 11 chaves
   ```
5. **Aplicação:**
   ```bash
   kubectl diff -k overlays/prd
   kubectl apply -k overlays/prd
   kubectl -n opencloud-prd rollout status deploy/opencloud --timeout=10m
   ```
6. **Validação interna:** descoberta OIDC pelo proxy (HTTP 200, sem `x509` no log), `status.php` pelo ingress e log sem erros.
7. **NetBird:** publique `cloud.gtec.ifro.edu.br` apontando para `https://10.100.30.21`, com Preserve Full Path, **acesso público**. Teste de fora (rede sem VPN): login, upload, link público aberto sem login, e que `:9205` e caminhos de debug não respondem.

## Rollback

| Depois do passo | Como voltar |
|---|---|
| 0 | Remova `PROXY_OIDC_AUDIENCES` do `base/configmap.yaml`, reaplique o hml e faça `rollout restart`. |
| 1 | Apague o bucket vazio e a conta de serviço. |
| 2 | Apague os objetos `opencloud*` do realm ou importe o export parcial. |
| 4–5 | `kubectl delete -k overlays/prd`; o PV fica (`-retain`). Depois `kubectl delete ns opencloud-prd`. |
| 7 | Remova o serviço no NetBird: a prd sai do ar para a internet na hora. |

Tempo estimado: menos de 20 minutos. Nenhum passo afeta serviços existentes, exceto o passo 0 (só o hml).

## Janela

Serviço novo: não precisa de janela. A publicação do passo 7 é o momento de exposição; faça-a só depois da validação interna.

## Verificação

- pod `Running` e `Ready`, sem reinícios; log sem `error|fatal|x509|read-only`;
- login de usuário do grupo pela internet: funciona; fora do grupo: recusado;
- primeiro usuário `opencloudUser` novo recebe cota de 5 GiB;
- upload acima de 100 MB, download, lixeira, link público sem login;
- objetos no bucket `opencloud-prd`;
- debug e porta 9205 inacessíveis de fora.

## Resultado

Executado em 2026-12-04, com sucesso. Passo 0 (audience no hml) e passos 1 a 7 concluídos.

Verificação interna (06:20–06:40 UTC):
- 10 objetos criados; pod `1/1 Running`; PVC de 20Gi `Bound`;
- `keycloak-prd.crt` e `rustfs.crt` montados; `proxy.yaml` com `role_quotas` montado;
- descoberta OIDC pelo proxy com HTTP 200, sem `x509` (o certificado do Keycloak de prd no overlay resolveu o mesmo problema do hml);
- link público sem senha obrigatória (`enforced: false`); log sem erros.

Teste de fora (`https://cloud.gtec.ifro.edu.br`, a partir de 06:40 UTC):
- certificado público Let's Encrypt (`CN=cloud.gtec.ifro.edu.br`), emitido pelo NetBird;
- portas 9200 e 9205 fechadas; `/metrics`, `/debug/pprof/` e `/config` devolvem a página padrão do web (8850 bytes, igual a um caminho inexistente), não o debug;
- login de usuário do grupo: ok;
- usuário fora dos grupos: viu "Não autenticado" e não foi provisionado (na prd o log mostrou `401`, não o `no roles in user claims` do hml);
- upload de 228,7 MiB por TUS: ok; o PVC ficou com 3,5 MB, então o conteúdo está no bucket `opencloud-prd`;
- nenhum 5xx; pod sem reinícios.
- **cota padrão:** o primeiro usuário novo só com `opencloudUser` recebeu espaço pessoal com `user.oc.quota` = 5368709120 (5 GiB), visível no web; o admin ficou sem cota, como previsto.

Pendências:
- Grupos já criados na prd pela sincronização do claim `groups` (10, de 06:42 a 07:20 UTC): remover à mão no web (configurações de administração → Grupos). O `could not get group: itemNotFound` do `graph` era a busca anterior à criação de cada grupo; a sincronização foi desligada em 2026-12-04 (`PROXY_AUTOPROVISION_CLAIM_GROUPS=opencloud_groups`, claim inexistente).
- Cliente desktop e apps móveis não testados na prd.
