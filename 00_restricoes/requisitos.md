# Requisitos definidos pelo usuário (2026-12-03)

1. **Cluster:** o OpenCloud roda no `kub-30-gtec-public`.
2. **Banco de dados:** qualquer banco que a ferramenta precise fica centralizado no CloudNativePG (`gtec-kub-postgres`). O OpenCloud não usa banco relacional (`00_docs/decisoes/2026-12-03-analise-implantacao-opencloud.md`); a regra vale para componentes que vierem a ser acrescentados.
3. **Armazenamento:** os arquivos ficam em bucket S3, no RustFS (`gtec-kub-rustfs`). O PVC de metadados que o driver `decomposeds3` exige é uma exceção técnica registrada na análise acima, não um substituto do bucket.
4. **Reaproveitamento:** use o que já existe na infraestrutura (Keycloak, RustFS, CNPG, ingress-nginx, NetBird, Vault) antes de propor algo novo.
