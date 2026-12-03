# gtec-kub-opencloud

Implantação do [OpenCloud](https://github.com/opencloud-eu/opencloud) no cluster `kub-30-gtec-public`, com manifestos Kustomize (`base/` + `overlays/hml` e `overlays/prd`, namespaces `opencloud-hml` e `opencloud-prd`), aplicados pelo usuário. Para implantar ou atualizar, use a skill `provisionando-servicos-no-kubernetes`.

- Requisitos do usuário: `00_restricoes/requisitos.md`.
- Análise de arquitetura e decisões pendentes: `00_docs/decisoes/2026-12-03-analise-implantacao-opencloud.md`. Leia antes de propor mudanças: o OpenCloud não usa banco relacional, e o driver `decomposeds3` exige um PVC de metadados além do bucket.
- Modelo de repositório: `../gtec-kub-evolutionapi`.

<!-- base-skills:inicio -->
## Base de skills

Este projeto usa a base de regras e skills `jhordanomalacarne/skills`. Manifesto: `.agents/projeto.json`.

- Responda em português do Brasil. `00_restricoes/` são regras rígidas; `00_inspiracoes/` orientam; `00_ideias/` são sugestões; consulte `00_inventario/` antes de presumir que algo existe.
- Se a base **não** estiver instalada neste dispositivo (não existe `~/.base-skills.json`), avise o usuário e indique: `gh auth login`, `gh repo clone jhordanomalacarne/skills <pasta>/skills` e `python3 <pasta>/skills/scripts/base.py instalar`, onde `<pasta>` é onde ficam os repositórios neste dispositivo (pergunte ao usuário).
- Se estiver, rode `python3 <repo da base>/scripts/base.py verificar .` (o caminho está em `~/.base-skills.json`) ao começar e informe o que faltar.
<!-- base-skills:fim -->

<!-- base-perfil:inicio -->
## Regras de trabalho do perfil infra-redes

- **Mudança em equipamento ou serviço** segue as regras globais, seção 4 (nível 2): backup da configuração atual, plano, plano de rollback e verificação de **perda de acesso** (SSH, VPN/NetBird, firewall, rota, gerência) antes de aplicar. Registre em `00_docs/mudancas/` a partir de `00_docs/mudancas/modelo.md`.
- Use **commit confirmado ou rollback agendado** quando o equipamento suportar (MikroTik safe mode, `commit confirmed`, `reload in`).
- **IP, nome, VLAN ou interface** só a partir do inventário e dos padrões do índice de conhecimento; nunca invente. Faltou no inventário: pergunte e ofereça registrar.
- **Antes de diagnosticar**, busque no conhecimento: `python3 <base>/scripts/base.py conhecimento buscar <erro ou serviço> --alvo <nome>`.
- **Superpowers neste perfil**: entender (objetivo da mudança, alvos, riscos de acesso) → planejar (registro de mudança: plano, rollback, janela, verificação) → executar (simulação primeiro: `ansible --check`, `terraform plan`; aplicação só aprovada) → verificar (teste de fora: acesso, serviço respondendo, monitoramento).
- Problema resolvido com causa raiz não óbvia: proponha o registro (regras globais, seção 14).

## Regras de trabalho do perfil sec-kubernetes

- **Auditoria primeiro, só leitura**: comece com kubeconfig de leitura e comandos `get`/`auth can-i`; os scripts das skills gravam relatórios locais. Cada rodada vira um registro em `00_docs/auditorias/` a partir de `00_docs/auditorias/modelo.md`.
- **Endurecer é alteração de nível 2** (regras globais, seção 4): label de Pod Security em namespace, NetworkPolicy default-deny, mudança de RBAC ou de configuração do etcd podem derrubar serviços ou o próprio acesso ao cluster. Antes: `--dry-run=server`, plano por namespace, rollback (manifest anterior exportado) e janela.
- **Manifests mudam pelo repositório** (GitOps/Kustomize/Terraform), não com `kubectl apply` direto no cluster; mudança direta só autorizada, avisando do drift.
- **Segredos**: nunca leia valores de Secrets nem do Vault para o contexto (`kubectl get secret -o yaml`, `vault kv get` sem máscara). Use metadados e referências ao caminho do Vault. Para saber **quais chaves** um Secret tem, use `kubectl describe secret <nome> -n <ns>` (mostra só nome e tamanho), nunca `-o json | jq ...`: se o filtro quebrar, o JSON inteiro sai na tela.
- **Skills de terceiros** (mukul975/Anthropic-Cybersecurity-Skills): são genéricas. No RKE2, ajuste caminhos (`/var/lib/rancher/rke2/...`) e o perfil CIS do kube-bench (`rke2-cis-<versão>`). Antes de rodar um script de skill pela primeira vez, leia-o.
- **Superpowers neste perfil**: entender (escopo, ambiente, objetivo) → planejar (auditoria: que verificações; endurecimento: registro de mudança) → executar (auditoria só leitura; endurecimento com dry-run e aprovação) → verificar (reexecutar a auditoria e comparar com a anterior).
<!-- base-perfil:fim -->

<!-- base-conhecimento:inicio -->
## Conhecimento aplicável

Antes de criar ou alterar algo coberto por um item abaixo, leia o arquivo e siga-o (regras globais, seção 14). Problemas resolvidos e decisões: `python3 <base>/scripts/base.py conhecimento buscar <termos>`. `<base>` é o caminho em `~/.base-skills.json`.

- **Padrão:** Escopo de alteração entre projetos (quando: a análise ou a tarefa envolve arquivos de outro repositório além do projeto em trabalho (ler para diagnóstico, achar algo a corrigir lá, propor próximos passos)): `<base>/conhecimento/padroes/agentes/escopo-entre-projetos.md`
- **Padrão:** Todo valor fixado num plano diz de onde veio (quando: escrever ou revisar um plano de implementação (writing-plans, brainstorming) que fixa valores exatos, hipóteses sobre dados reais ou asserções numéricas de teste): `<base>/conhecimento/padroes/agentes/valores-fixados-em-plano.md`
<!-- base-conhecimento:fim -->
