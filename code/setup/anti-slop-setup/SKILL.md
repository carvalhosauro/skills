---
name: anti-slop-setup
description: Use before writing the first feature in a repo that has no lint, pre-commit or CI gate, at the start of a new project, or when the user asks to prepare the environment, add guardrails, linters, pre-commit hooks or deterministic checks (complexity, crate/module boundaries, dependencies) against AI slop.
---

# Anti-slop setup

Deterministic checks catch AI slop before review does: a linter, hook or CI job either passes or
fails. This skill audits what a repo already enforces and writes the list of what to add, split
into a fast local tier and a GitHub CI tier. It changes nothing in the repo: it writes a report and
stops for approval.

## When it runs

- **Asked:** the user asks for anti-slop, guardrails, lint/pre-commit/CI setup, or "prepare the
  environment".
- **On its own:** you are about to write feature code in a repo that lacks either a hook config
  (`lefthook.yml`, `.pre-commit-config.yaml`, `.husky/`) or a CI workflow that runs the linter. A
  lone `rustfmt.toml`, `clippy.toml` or `.eslintrc` does not count as a gate. Run the audit first
  and deliver the report.
  - The user did not forbid pausing → stop before the feature. Write in the report that the
    feature is paused until the user answers, and repeat the feature request so it can be resumed.
  - The user said to work autonomously or not to stop → their instruction wins: deliver the
    report, then build the feature, apply no gate, and make the new code meet the proposed
    thresholds by hand. Say both in the final message.

## Process

1. **Detect stack(s)** from manifests (`Cargo.toml`, `package.json`, `pyproject.toml`, `go.mod`…).
   For each stack, read `stacks/<lang>.md` next to this file if it exists. No file → use the
   categories below with tools marked `suggestion (stack not defined)`, and list "create
   `stacks/<lang>.md`" in the open questions.
2. **Classify the repo.** Greenfield if any of: `git rev-list --count HEAD` < 20; source LOC <
   2000; no CI, no hooks and first commit less than 3 months old. Otherwise existing. Source LOC = tracked source files without lockfiles, vendored or generated
   code (`tokei`/`scc` if installed, else `git ls-files` + `wc -l`); name any file you excluded.
3. **Audit** every category in the table below: read the configs that exist, run the checks that
   are already configured and the cheap ones that are installed, and time each one
   (`time <cmd>`). Do it in a throwaway copy (`cp -r` to the scratchpad) if a check writes files
   (`Cargo.lock`, `target/`, caches). Record evidence as `path:line` or command + result.
4. **Missing tools.** A proposed tool that is not installed gets an install step at the top of
   the apply order (step 0, not a commit), and `AGENTS.md` lists the required tools. No check
   skips itself when its tool is missing: a gate that silently passes is no gate.
5. **Write the report** (contract below) in the user's language (verdict and status words
   included) to a file and give the user its path plus the verdict line.
6. **Stop.** Do not create, edit or commit anything in the repo. After approval, apply in the
   report's order, one commit per item.

## Fixed parameters

| Parameter | Value |
|---|---|
| Hook manager | `lefthook` (`pre-commit` and `commit-msg`) |
| Entrypoint | `make check-fast` (hook) and `make check` (CI). Hook, CI and agent call make; no command is spelled out twice |
| Local tier | staged files where the tool allows (compiler lints run on the whole project; that is expected and timed); total ≤ 10 s measured |
| CI tier | GitHub Actions on `pull_request` and push to the default branch, parallel jobs, everything else |
| Cyclomatic complexity / function | 10 |
| Cognitive complexity / function | 15 |
| Lines / function | 60 |
| Lines / file | 400 |
| Arguments / function | 5 |
| Nesting depth | 4 levels of control flow (the stack file maps it to the tool's own counting) |
| Duplication | total ≤ 3% (jscpd; clones of ≥ 50 tokens counted) |
| Diff coverage | 80% (changed lines only, not global) |
| Internal module/crate boundaries | allowlist file, default-deny: an edge or a new module without an entry fails. No allowlist tool for the stack's level (e.g. modules inside one crate) → category 5 is "weak", say so |

## Categories (every one gets a row in the report)

| # | Category | Slop it stops | Tier |
|---|---|---|---|
| 1 | Formatting | noisy diffs | local |
| 2 | Lint, warnings = errors | unused vars, bad idioms, "works but" code | local (staged) + CI (full) |
| 3 | Type check | `any`, loose casts | local if within budget, else CI |
| 4 | Complexity (thresholds above) | god functions, deep nesting | local via lint + CI cyclomatic gate |
| 5 | Architecture boundaries (allowlist) | layer leaks, `domain` importing infra | CI (local if < 1 s) |
| 6 | Dependencies: unused, banned, licenses, advisories, duplicate versions, lockfile tracked | deps added "just in case" | CI (+ local if cheap) |
| 7 | Dead code / unused exports | orphan helpers | CI |
| 8 | Duplication | copy-paste across files | CI |
| 9 | Secrets (`gitleaks` on staged) | keys in code or fixtures | local + CI |
| 10 | Slop markers on added lines: `TODO`/`FIXME` without ticket, debug leftovers, focused/skipped tests (`check-markers.sh`); `unwrap`-style panics and stray prints (stack lints) | leftovers | local |
| 11 | Suppressions (`#[allow]`, `eslint-disable`, `noqa`, `@ts-ignore`) need a reason; count may not rise vs base branch | silencing instead of fixing | local (reason) + CI (count) |
| 12 | Tests run + diff coverage | features without tests, disabled tests | CI |
| 13 | Commit hygiene: Conventional Commits, large/binary files | vague history, blobs | local (`commit-msg`, pre-commit) |
| 14 | Agent instructions: `CLAUDE.md`/`AGENTS.md` says "after clone: `lefthook install`; run `make check-fast` before commit, `make check` before PR" and lists the required tools | agent not knowing the gate | doc |
| 15 | Ratchet (existing repos) | gate turned off because it fails on day one | see below |

`scripts/check-markers.sh` covers 10 and 11 for any language on added lines only: markers and
reasons with `--staged` (hook), plus the suppression count with `--base` (CI).

## Greenfield vs existing

- **Greenfield:** verdict = "implement now". Every gate costs least before the first feature; the
  plan enables all of them at full strength in the first commits, existing violations fixed in
  the same commits. A violation whose fix is a design change (inverting a layer, splitting a
  crate or module) is not an apply item: propose the target graph and put the change in the open
  questions.
- **Existing:** verdict = "list to approve". Every gate fails only on what the change adds:
  diff-scoped checks (added lines, changed files, diff coverage), counts that may not rise, or a
  baseline file of known violations. List the current violations as a backlog section; do not
  make "fix everything first" a precondition for turning a gate on.
  - A baseline suppression sits on the item that violates (`#[expect(lint, reason = "anti-slop
    baseline")]`, one lint per attribute), never on a module or crate: a crate-wide suppression
    turns the lint off for new code too. A lint with more than 50 sites is switched off in the
    lint config with an `anti-slop backlog` comment; list it in the backlog and the open questions.
  - An allowlist edge that violates the target design stays in the allowlist, marked as baseline;
    the target graph goes to the open questions.
  - No tests in the repo: warn in the report that the diff-coverage gate will require tests on
    every change.
  - Formatting cannot be diff-scoped: one automated formatting commit, listed in
    `.git-blame-ignore-revs`.
  - Land it in two PRs so the gates never judge their own baseline: **PR 1 baseline** (formatting
    commit, lint config together with its baseline suppressions, baseline files, one-line fixes
    such as an unused dependency, lockfile), then **PR 2 gates** (hooks, Makefile, scripts, CI,
    agent instructions).

## Report contract

Write `anti-slop-report.md` in the scratchpad (never in the repo). Sections, in this order:

1. **Verdict:** `greenfield — implement now` or `existing — list to approve`, plus commit count
   and LOC. If triggered on its own: the paused feature request.
2. **Stack:** detected stacks and which `stacks/<lang>.md` were used or are missing.
3. **Audit table:** one row per category 1–15 with columns `status (present / weak / absent /
   n/a)`, `evidence`, `proposal (tool + config)`, `threshold`, `tier`, `time`.
4. **Local plan:** `lefthook.yml` and `make check-fast` contents, with the measured or estimated
   time of each step and the total against 10 s.
5. **CI plan:** the workflow's jobs, each calling a make target.
6. **Backlog** (existing only): current violations, with `path:line`.
7. **Apply order:** step 0 installs (tools, then `lefthook install`), then numbered items, one
   commit each, in Conventional Commits form; existing repos split into PR 1 and PR 2.
8. **Open questions:** only decisions the user must make (e.g. a missing stack file, a layer
   whose place in the allowlist is unclear).

## Common mistakes

| Mistake | Instead |
|---|---|
| Coding the feature because setup "is out of scope" | No gate in the repo → audit first; stop unless the user forbade stopping |
| CI job and hook each spelling out the commands | Both call `make` |
| Running full-workspace checks in pre-commit without timing them | Time each; over budget moves to CI |
| Deny-list of forbidden imports for internal layers | Allowlist; new edges and new modules fail |
| Skipping cyclomatic because the linter only has cognitive | Gate cyclomatic in CI with the stack's analyzer |
| Plan says "fix all violations, then enable the gate" (existing repo) | Ratchet; violations go to backlog |
| Writing configs during the audit | Report only; apply after approval |
