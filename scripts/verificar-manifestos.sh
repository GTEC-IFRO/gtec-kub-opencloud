#!/usr/bin/env bash
# Verifica os manifestos sem tocar no cluster: renderiza os overlays, confere os padrões do
# projeto no resultado e roda o trivy config sobre o RENDER (o diretório de patches gera falsos
# positivos). Não lê nem copia segredo nenhum: o repositório não tem arquivo de segredo.
#
# Uso (no macbook: orb -m ubuntu bash scripts/verificar-manifestos.sh):
#   bash scripts/verificar-manifestos.sh
set -euo pipefail
cd "$(dirname "$0")/.."

TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
falhas=0
falha() { echo "  FALHA: $*"; falhas=$((falhas + 1)); }

for amb in hml prd; do
  echo "## overlays/$amb"
  r="$TMP/$amb/render.yaml"; mkdir -p "$TMP/$amb"
  kubectl kustomize "overlays/$amb" > "$r"
  echo "  render ok: $(grep -c '^kind:' "$r") recursos"

  grep -q "namespace: opencloud-$amb" "$r" || falha "namespace opencloud-$amb ausente"
  grep -Eq 'image: opencloudeu/opencloud:[0-9.]+@sha256:[0-9a-f]{64}$' "$r" || falha "imagem sem tag fixa + digest"
  grep -q ':latest' "$r" && falha "tag latest encontrada"
  grep -q 'storageClassName: proxmox-' "$r" || falha "PVC sem storageClassName"
  grep -q 'kind: HorizontalPodAutoscaler' "$r" && falha "HPA presente (exceção: 1 réplica com PVC RWO)"
  grep -Eq '^  replicas: 1$' "$r" || falha "replicas: 1 ausente"
  grep -q 'pod-security.kubernetes.io/enforce: restricted' "$r" || falha "PSA restricted ausente"
  for chave in OC_URL OC_OIDC_ISSUER STORAGE_USERS_DECOMPOSEDS3_BUCKET OC_SYSTEM_USER_ID \
               GRAPH_APPLICATION_ID STORAGE_USERS_MOUNT_ID GATEWAY_STORAGE_USERS_MOUNT_ID OC_SERVICE_ACCOUNT_ID; do
    grep -Eq "^  $chave: .+" "$r" || falha "ConfigMap sem $chave"
  done
  # Nenhum valor de segredo pode estar no ConfigMap.
  grep -Eq '^  (OC_JWT_SECRET|OC_MACHINE_AUTH_API_KEY|OC_SYSTEM_USER_API_KEY|OC_TRANSFER_SECRET|OC_URL_SIGNING_SECRET|OC_SERVICE_ACCOUNT_SECRET|IDM_[A-Z]+_PASSWORD|STORAGE_USERS_DECOMPOSEDS3_(ACCESS|SECRET)_KEY):' "$r" \
    && falha "segredo no ConfigMap"

  if command -v trivy >/dev/null; then
    echo "  trivy config (render):"
    trivy config --quiet --severity HIGH,CRITICAL --exit-code 0 "$TMP/$amb" | sed 's/^/    /'
  else
    echo "  trivy não encontrado: pulei o scan"
  fi
done

# Os UUIDs de hml e prd precisam ser diferentes (confere o OC_SYSTEM_USER_ID como amostra).
if [ "$(grep -E '^  OC_SYSTEM_USER_ID:' "$TMP/hml/render.yaml")" = "$(grep -E '^  OC_SYSTEM_USER_ID:' "$TMP/prd/render.yaml")" ]; then
  falha "OC_SYSTEM_USER_ID igual em hml e prd"
fi

echo
if [ "$falhas" -ne 0 ]; then
  echo "$falhas falha(s)."
  exit 1
fi
echo "Tudo certo."
