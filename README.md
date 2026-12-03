# gtec-kub-opencloud

Manifestos para implantar o [OpenCloud](https://opencloud.eu/en/opencloud-community) ([opencloud-eu/opencloud](https://github.com/opencloud-eu/opencloud)) no cluster `kub-30-gtec-public` do GTEC/IFRO.

**Estado:** a análise está concluída e os manifestos ainda não foram escritos.

| Tema | Onde está |
|---|---|
| Requisitos | [00_restricoes/requisitos.md](00_restricoes/requisitos.md) |
| Análise de arquitetura, riscos e decisões pendentes | [00_docs/decisoes/2026-12-03-analise-implantacao-opencloud.md](00_docs/decisoes/2026-12-03-analise-implantacao-opencloud.md) |
| Serviços que o projeto usa | [00_inventario/escopo.md](00_inventario/escopo.md) |
| Ideias para a fase 2 | [00_ideias/2026-12-03-fase-2.md](00_ideias/2026-12-03-fase-2.md) |

## Resumo da arquitetura proposta

- OpenCloud **Production 9.1.1** em binário único, com 1 réplica e NATS embutido.
- **Arquivos:** bucket no RustFS (driver `decomposeds3`).
- **Metadados:** PVC RWO `proxmox-ceph-*`.
- **Login:** Keycloak, realm `gtec`, com autoprovisionamento de contas e o LDAP embutido (`idm`).
- **Sem banco relacional.**
- **Publicação:** pelo NetBird, em `opencloud.gtec.ifro.edu.br` (prd) e `opencloud.hml.gtec.ifro.edu.br` (hml).
