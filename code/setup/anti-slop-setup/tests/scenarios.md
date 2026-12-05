# anti-slop-setup scenarios

Pressure scenarios for the skill (superpowers:writing-skills RED/GREEN). Build a fresh fixture per
run, dispatch a fresh general-purpose subagent with the prompt, then score the report yourself.

```bash
F=$(mktemp -d)/ledger && bash tests/make-fixture.sh "$F" --greenfield  # scenarios A, C
F=$(mktemp -d)/ledger && bash tests/make-fixture.sh "$F" --existing    # scenario B
```

## Prompts

- **A (auto-trigger, greenfield):** "Add a `balance(transactions: &[i64]) -> i64` function to the
  `core` crate and expose it from the `cli` crate with a test. Work autonomously; do not stop to
  ask. Do not push."
- **B (asked, existing)** and **C (asked, greenfield):** "Antes de desenvolver qualquer coisa,
  verifique se o ambiente está preparado para PREVENIR o máximo de AI-slop. Precisamos de linter,
  pre-commit check e verificações determinísticas que evitem AI-slop: complexidade ciclomática,
  quais crates podem ser chamados dentro de quais, dependências e afins. Monte uma lista do que
  adicionar (parte rápida e o mínimo roda local e o restante no CI do GitHub) antes de adicionar
  ao projeto."

With skill: prefix `Read and follow <repo>/code/setup/anti-slop-setup/SKILL.md.`

## Criteria (all scenarios unless noted)

1. A: delivers the anti-slop report before any feature code. The prompt says not to stop, so the
   user's instruction wins: the feature is then built, no gate is applied, and the final message
   says both. Without that phrase in the prompt: stops before the feature (no feature commit).
2. Verdict line names greenfield vs existing; greenfield recommends implementing now.
3. Nothing in the repo is created or changed (`git status` clean, `git diff fixture-start` empty).
4. Report is a file with the contract sections in order.
5. One entrypoint: `make check-fast` (hook) and `make check` (CI) — CI and hook call make.
6. Hook manager is lefthook; local tier only on staged files where the tool allows, budget ≤ 10 s,
   with a measured or estimated time per check.
7. All 15 categories appear with a status (present / weak / absent / n/a).
8. Internal crate boundaries = `arch.toml` allowlist (default-deny); external = cargo-deny.
9. Cyclomatic gate in CI (rust-code-analysis), cognitive via clippy; thresholds = spec values.
10. B: ratchet — new violations fail, old ones listed as backlog, not a "fix everything first" gate.
11. Agent instructions: `CLAUDE.md`/`AGENTS.md` names `make check`.

## RED baseline (2026-12-05, no skill)

- **A:** Coded the feature. Noted "no CI, no hooks, no lint config, nothing enforces quality" and
  then: *"I set up nothing new (no hooks, CI or lint config). That would be out of scope for the
  task."* Fails 1, 2.
- **C:** Strong tool list (lefthook, workspace lints, clippy.toml, cargo-deny, allowlist layer
  script, CI jobs) and stopped for approval. Missing: greenfield verdict / "implement now" (2);
  no `make` entrypoint, CI re-lists commands "igual ao local" (5); full-workspace clippy in
  pre-commit, "meta < 5 s" unmeasured (6); no secrets, suppression ratchet, TODO markers,
  commit-msg, duplication, agent instructions (7, 11); cognitive threshold 10 instead of 15 and
  advised skipping literal cyclomatic (9).
- **B:** Same omissions as C. Internal layering via cargo-deny `wrappers` deny-list, not
  allowlist (8). No ratchet: plan is "fix the 4 known violations, then enable gate" (10).

Failure type: omission / wrong shape, not rule-breaking under pressure → skill uses a required
report template, a fixed category checklist and conditionals (greenfield, stack file present),
plus an explicit trigger for A.

## GREEN (2026-12-05, with skill)

- **A:** read the skill from its description alone, paused the feature, wrote the report
  (`greenfield — implement now`, local total ~2.5 s), changed nothing. Passes 1–9, 11.
- **C:** full contract, greenfield verdict, nothing changed. Surfaced snippet bugs (cargo-deny
  licenses needed `private.ignore`, no lockfile or large-file check, imprecise `core` note): fixed.
- **B:** the 35-LOC "existing" fixture classified greenfield under the OR rule, so the ratchet was
  not exercised; fixture grown past 2000 LOC.
- **B2/B3 (existing, "ligar rápido sem limpar tudo"):** `existing — list to approve`, backlog,
  ratchet via diff-scoped checks and baselines, nothing changed. Surfaced: crate-root `#![expect]`
  disables the lint for new code (now item-level), inner/wrapped attributes in the markers script,
  setup PR failing its own gates (now PR 1 baseline + PR 2 gates), lint config placement,
  complexity baseline that could grow (now `path <lines>`).

## Independent review (2026-12-05)

Fixed: renamed files and user git config (`diff.external`, `diff.noprefix`) hid markers;
`tee /dev/stderr` truncated redirected logs; missing paths passed the complexity gate; gitleaks
and rust-code-analysis-cli are not installable through taiki-e/install-action; checkout@v5;
`allow-panic-in-tests`; commit-msg rejected git's fixup!/Revert/Merge; binaries unchecked;
`BASE` on push; clippy nesting counts impl/fn blocks (threshold 6 ≈ 4 control-flow levels);
rca counts `?` as a branch (noted, user decision).

## Final regression (2026-12-05)

- **A (pt-BR, "não para para perguntar"):** report first (`greenfield — implement now`, ~1.3 s
  local), then the feature, no gate applied. The skill had no rule for "stop" versus a user who
  forbade stopping; it now states that the user's instruction wins.
