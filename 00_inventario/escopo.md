# Escopo deste projeto

Equipamentos e serviços que este projeto toca. Só os nomes: os dados (endereços, versões, papéis) ficam no inventário global (`<base>/conhecimento/inventario/`, busca: `base.py conhecimento buscar <nome> --tipo fato`).

| Alvo | Papel neste projeto |
|---|---|
| `kub-30-gtec-public` | Cluster onde o OpenCloud roda (`opencloud-hml` e `opencloud-prd`, via Kustomize; ingress-nginx no VIP do cluster) |
| `s3-0N` (RustFS, kub-10) | Bucket dos arquivos (`decomposeds3`); tier a decidir; endpoint interno `.local` — *(sem registro no inventário global; ver `gtec-kub-rustfs`)* |
| `keycloak` / `keycloak-hml` | IdP OIDC, realm `gtec`, clientes `web`, `OpenCloudDesktop`, `OpenCloudAndroid`, `OpenCloudIOS` — *(sem registro no inventário global; ver `gtec-kub-keycloak`)* |
| `netbird` | Publicação pela internet (`opencloud.gtec.ifro.edu.br`, `opencloud.hml.gtec.ifro.edu.br`) — ver `netbird-publicacao-dados-hairpin` |
| `postgres-prd` / `postgres-hml` | **Não usado** pelo OpenCloud (não tem banco relacional); citado por causa do requisito em `00_restricoes/requisitos.md` |
| Vault | Origem das chaves do S3 e de outros segredos (só caminhos, nunca valores) |
