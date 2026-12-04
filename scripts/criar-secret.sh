#!/usr/bin/env bash
# Cria o Secret `opencloud-secret` no namespace opencloud-<amb> (kub-30-gtec-public) sem que
# nenhum valor apareça na tela, no histórico do shell, na lista de processos ou no Git.
#
# Sem VAULT_KV_PATH (padrão do projeto, decisão do usuário em 2026-12-04): gera as senhas
# internas (openssl rand), pede as chaves do bucket S3 sem eco e cria o Secret. O Secret no
# cluster é a única cópia; o Velero o inclui no backup do namespace.
# Com VAULT_KV_PATH (opcional), o Vault (KV v2) vira a fonte:
# - se o caminho já existe: lê os valores de lá (reinstalação ou recuperação de desastre);
# - se não existe: gera os valores, grava no Vault e só então cria o Secret.
# As senhas internas precisam ser as mesmas por toda a vida do ambiente: o LDAP embutido (idm)
# e os tokens já emitidos dependem delas. Não apague o Secret sem ter cópia dos valores.
#
# Uso (no ambiente de comandos de projeto; no macbook: orb -m ubuntu ...):
#   bash scripts/criar-secret.sh hml
#   VAULT_KV_PATH=<montagem>/<caminho> bash scripts/criar-secret.sh hml   # com sessão do Vault aberta
#
# Pré-requisitos: o namespace existe (kubectl apply -f overlays/<amb>/namespace.yaml) e o
# bucket opencloud-<amb> com a sua chave de acesso já foi criado no RustFS s3-03 (README).
# Não sobrescreve um Secret existente: para trocar, apague-o antes, conscientemente.
set -euo pipefail

AMB="${1:-}"
[[ "$AMB" == "hml" || "$AMB" == "prd" ]] || { echo "Uso: [VAULT_KV_PATH=...] bash $0 <hml|prd>" >&2; exit 2; }
VAULT_KV_PATH="${VAULT_KV_PATH:-}"

K30="${K30:-$HOME/.kube/kub-30-gtec-public.yaml}"
NS="opencloud-$AMB"
SECRET=opencloud-secret

# Senhas e chaves internas geradas aqui (a v9.1.1 exige todas; IDM_IDPSVC_PASSWORD continua
# obrigatória mesmo com o IdP embutido desligado).
GERADAS=(OC_JWT_SECRET OC_MACHINE_AUTH_API_KEY OC_SYSTEM_USER_API_KEY OC_TRANSFER_SECRET
         OC_URL_SIGNING_SECRET OC_SERVICE_ACCOUNT_SECRET
         IDM_SVC_PASSWORD IDM_REVASVC_PASSWORD IDM_IDPSVC_PASSWORD)
S3=(STORAGE_USERS_DECOMPOSEDS3_ACCESS_KEY STORAGE_USERS_DECOMPOSEDS3_SECRET_KEY)

k30() { kubectl --kubeconfig "$K30" "$@"; }

if [ -n "$VAULT_KV_PATH" ]; then
  command -v vault >/dev/null || { echo "vault não encontrado neste ambiente." >&2; exit 1; }
fi
k30 get ns "$NS" >/dev/null || { echo "Namespace $NS não existe: aplique overlays/$AMB/namespace.yaml antes." >&2; exit 1; }
if k30 get secret "$SECRET" -n "$NS" >/dev/null 2>&1; then
  echo "Secret $SECRET já existe em $NS: nada foi alterado." >&2; exit 1
fi

TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
umask 077

# Só "caminho inexistente" leva a gerar valores novos. Qualquer outra falha (token expirado, rede,
# política sem leitura) aborta: gerar e gravar por cima numa recuperação invalidaria tokens e links.
# A mensagem de erro do vault não contém valores de segredo.
if [ -z "$VAULT_KV_PATH" ]; then
  EXISTE=nao
elif vault kv get -format=json "$VAULT_KV_PATH" > "$TMP/vault.json" 2> "$TMP/vault.err"; then
  EXISTE=sim
elif grep -q "No value found" "$TMP/vault.err"; then
  EXISTE=nao
else
  echo "Falha ao consultar $VAULT_KV_PATH no Vault (nada foi alterado):" >&2
  cat "$TMP/vault.err" >&2; exit 1
fi

if [ "$EXISTE" = sim ]; then
  echo "Lendo os valores de $VAULT_KV_PATH no Vault."
  # Converte o JSON do KV v2 em arquivo env, sem imprimir nada.
  python3 - "$TMP/vault.json" "$TMP/env" <<'PY'
import json, sys
dados = json.load(open(sys.argv[1]))["data"]["data"]
with open(sys.argv[2], "w") as f:
    for k, v in sorted(dados.items()):
        f.write(f"{k}={v}\n")
PY
else
  echo "Gerando valores novos${VAULT_KV_PATH:+ ($VAULT_KV_PATH não existe no Vault)}."
  read -rsp "Access key do bucket opencloud-$AMB (RustFS s3-03): " S3_ACCESS; echo
  read -rsp "Secret key do bucket: " S3_SECRET; echo
  [ -n "$S3_ACCESS" ] && [ -n "$S3_SECRET" ] || { echo "Valor vazio: nada foi criado." >&2; exit 1; }
  {
    for k in "${GERADAS[@]}"; do echo "$k=$(openssl rand -hex 24)"; done
    echo "STORAGE_USERS_DECOMPOSEDS3_ACCESS_KEY=$S3_ACCESS"
    echo "STORAGE_USERS_DECOMPOSEDS3_SECRET_KEY=$S3_SECRET"
  } > "$TMP/env"
  unset S3_ACCESS S3_SECRET
fi

if [ "$EXISTE" = nao ] && [ -n "$VAULT_KV_PATH" ]; then
  # Grava no Vault a partir de arquivo JSON (valores fora da linha de comando).
  python3 - "$TMP/env" "$TMP/put.json" <<'PY'
import json, sys
pares = dict(l.rstrip("\n").split("=", 1) for l in open(sys.argv[1]) if "=" in l)
json.dump(pares, open(sys.argv[2], "w"))
PY
  vault kv put "$VAULT_KV_PATH" @"$TMP/put.json" >/dev/null
  echo "Valores gravados em $VAULT_KV_PATH."
fi

# Confere que todas as chaves esperadas estão presentes e não vazias.
for k in "${GERADAS[@]}" "${S3[@]}"; do
  grep -q "^$k=." "$TMP/env" || { echo "Chave $k ausente ou vazia: nada foi criado." >&2; exit 1; }
done

k30 create secret generic "$SECRET" -n "$NS" --from-env-file="$TMP/env" >/dev/null
k30 label secret "$SECRET" -n "$NS" app.kubernetes.io/name=opencloud app.kubernetes.io/part-of=gtec-public >/dev/null
echo "Secret $SECRET criado em $NS com $(grep -c '=' "$TMP/env") chaves."
