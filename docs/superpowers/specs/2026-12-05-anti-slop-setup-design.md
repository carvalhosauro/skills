# anti-slop-setup — design (rascunho para definir parâmetros)

Status: APROVADO 2026-12-05.

## Objetivo

Antes de desenvolver qualquer coisa num repo, verificar se o ambiente está preparado para
**prevenir** AI-slop com verificações **determinísticas** (linter, hooks, CI), não com revisão
humana ou de LLM. A skill audita, monta uma lista do que adicionar e **para** esperando aprovação.

- Projeto existente → audita + lista priorizada + para.
- Projeto no começo (greenfield) → mesma lista, mas recomenda implementar **já**, antes da
  primeira feature (custo de adotar cresce com cada commit sem gate).

## Local: `code/setup/anti-slop-setup/`

```
anti-slop-setup/
  SKILL.md            # processo + categorias agnósticas + contrato de saída
  stacks/
    _template.md      # formato de um arquivo de stack
    rust.md           # primeira stack, semeada a partir do prompt base
    # typescript.md, python.md, go.md … criados ao longo do tempo
```

Stack sem arquivo → skill usa só as categorias agnósticas, marca ferramenta como
"não definida — sugestão" e, depois da decisão do usuário, oferece criar `stacks/<lang>.md`.

## Gatilho (description)

Use quando: começar projeto novo, começar a desenvolver num repo pela primeira vez, pedir
"preparar ambiente", "setup lint/pre-commit/CI", "anti-slop", "guardrails para agente".
Decidido: dispara sozinha antes da primeira feature num repo sem gate **e** quando pedida.

## Detecção de greenfield (decidido)

Proposta: greenfield se qualquer um: < 20 commits; < 2k LOC de código-fonte; sem CI configurado
e sem hooks e < 3 meses de idade do primeiro commit.

## Dois tiers

| Tier | Onde | Orçamento | Regra |
|---|---|---|---|
| **Local (mínimo)** | pre-commit hook, só arquivos staged | ≤ 10 s | só o que é rápido e pega slop barato: fmt, lint estrito, secrets, marcadores |
| **CI (resto)** | GitHub Actions em PR | sem limite rígido, paralelizar jobs | tudo pesado: testes, cobertura, deps, arquitetura, duplicação, complexidade de relatório |

Princípio: **um único entrypoint** (`make check`) chamado pelo hook, pelo CI e
pelo agente (citado no `CLAUDE.md`/`AGENTS.md`). Nada roda só em um lugar com config diferente.

Decidido: hooks via `lefthook`; entrypoint via `make` (`make check` local/CI, `make check-fast` no hook).

## Categorias agnósticas (checklist)

| # | Categoria | O que previne (slop típico de agente) | Tier |
|---|---|---|---|
| 1 | Formatação | diffs ruidosos, estilo inconsistente | local |
| 2 | Lint estrito, warnings = erro | código "funciona mas" — unused vars, shadowing, padrões ruins | local (staged) + CI (full) |
| 3 | Type check | `any`, casts, tipos frouxos | local se < orçamento, senão CI |
| 4 | **Complexidade** | funções-deus, aninhamento profundo | local via lint + CI relatório |
| 5 | **Fronteiras de arquitetura** | módulo/crate importando quem não deve, camadas furadas | CI |
| 6 | **Dependências** | dep nova sem necessidade, dep não usada, licença/advisory, versões duplicadas | CI (+ local barato se houver) |
| 7 | Código morto / exports não usados | helpers órfãos que o agente deixa | CI |
| 8 | Duplicação | copy-paste entre arquivos | CI |
| 9 | Secrets | chave em código/fixture | local |
| 10 | Marcadores de slop | `TODO` sem ticket, debug print, `unwrap`, `.only`/`skip` em teste | local |
| 11 | **Supressões** | `#[allow]`, `eslint-disable`, `noqa`, `@ts-ignore` sem justificativa | local (exigir motivo) + CI (contagem não sobe) |
| 12 | Testes + cobertura | feature sem teste, teste desligado | CI (gate em cobertura do diff, não global) |
| 13 | Higiene de commit | mensagem genérica, arquivo gigante, binário commitado | local (commit-msg) |
| 14 | Instruções do agente | agente não sabe qual comando é o gate | doc: `CLAUDE.md`/`AGENTS.md` aponta `make check` |
| 15 | Ratchet (só projeto existente) | gate novo quebra tudo → desligam o gate | baseline: violações antigas toleradas, novas falham |

## Thresholds padrão (decidido)

| Métrica | Proposta |
|---|---|
| Complexidade ciclomática por função | 10 |
| Complexidade cognitiva por função | 15 |
| Linhas por função | 60 |
| Linhas por arquivo | 400 |
| Argumentos por função | 5 |
| Aninhamento máximo | 4 níveis de controle de fluxo (o arquivo da stack traduz para a contagem da ferramenta) |
| Duplicação (jscpd) | 3% / blocos ≥ 50 tokens |
| Cobertura do diff | 80% |

## Contrato de saída

Um relatório (arquivo, não chat) com, nesta ordem:

1. **Veredito**: greenfield ou existente; recomendação ("implementar já" ou "lista para aprovar").
2. **Stack detectada** e se há `stacks/<lang>.md`.
3. **Tabela por categoria**: status (presente / fraco / ausente), evidência (arquivo:linha),
   ferramenta proposta, tier, threshold, custo estimado (tempo local).
4. **Plano Local** (mínimo, ordenado) e **Plano CI** (jobs).
5. **Perguntas abertas** para o usuário.

Depois do relatório: **para**. Não instala nada sem aprovação.

## Stack Rust (semente — `stacks/rust.md`)

| Categoria | Ferramenta | Tier |
|---|---|---|
| Formatação | `cargo fmt --check` | local |
| Lint | `cargo clippy --all-targets -- -D warnings` + `[workspace.lints]` no `Cargo.toml` | local + CI |
| Lints anti-slop | `unwrap_used`, `expect_used`, `dbg_macro`, `print_stdout`, `todo`, `unimplemented`, `allow_attributes_without_reason`, `unsafe_code = "forbid"` | local |
| Complexidade | clippy `cognitive_complexity`, `too_many_lines`, `too_many_arguments`, `excessive_nesting` + `clippy.toml` thresholds; ciclomática via `rust-code-analysis-cli` | local (clippy) + CI (rca) |
| Fronteiras entre crates | `cargo-deny` `[bans]` com `wrappers` (crate X só pode ser usada por Y) **ou** script `cargo metadata` + allowlist de arestas | CI |
| Fronteiras de módulo | visibilidade `pub(crate)` + `unreachable_pub` lint | local |
| Deps não usadas | `cargo-machete` (rápido) / `cargo-udeps` (nightly, preciso) | CI |
| Advisories/licenças/fontes/duplicadas | `cargo-deny check` (`multiple-versions = "deny"`) | CI |
| Testes | `cargo nextest run` | CI |
| Cobertura | `cargo llvm-cov` | CI |
| Semver (libs) | `cargo-semver-checks` | CI |
| Secrets | `gitleaks protect --staged` | local |
| Duplicação | `jscpd` | CI |

Decidido: os dois, por camada. Crates internas do workspace → script `cargo metadata` + allowlist
`arch.toml` (default-deny; crate nova sem entrada falha). Deps externas → `cargo-deny` `[bans]`
`wrappers` + advisories/licenças/`multiple-versions`.

## Fora de escopo

- Código comentado: sem checagem determinística confiável (heurística gera falso positivo); fica para review.

- Revisão por LLM (isso é `hygiene-review`).
- Aplicar o setup sem aprovação.
- Stacks além de Rust nesta versão (só template).

## Testes da skill (writing-skills TDD)

- Baseline sem skill: agente num repo Rust greenfield e num existente — esperado: pula setup e
  começa a codar, ou instala tudo direto sem lista/aprovação, ou mistura local/CI.
- Com skill: relatório no contrato, para, greenfield recomenda "implementar já", existente usa ratchet.
