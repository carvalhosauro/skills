# <Stack> — anti-slop tools

Copy to `stacks/<lang>.md` once the tools for a stack are decided. SKILL.md reads it for every
detected stack. Keep the fixed parameters from SKILL.md (thresholds, lefthook, make, ≤ 10 s
local); this file only says which tool does each job and how it is configured.

Detect: <manifest files that mean this stack, e.g. `go.mod`>

## Tools by category

| # | Category | Tool + command | Tier | Typical time |
|---|---|---|---|---|
| 1 | Formatting | | local | |
| 2 | Lint | | local + CI | |
| 3 | Type check | | | |
| 4 | Complexity (cyclomatic 10, cognitive 15, 60 lines/fn, 400 lines/file, 5 args, nesting 4) | | | |
| 5 | Architecture allowlist | | CI | |
| 6 | Dependencies | | CI | |
| 7 | Dead code | | CI | |
| 8 | Duplication | `jscpd` | CI | |
| 9 | Secrets | `gitleaks` | local + CI | |
| 10–11 | Markers, suppressions | `scripts/check-markers.sh` + <stack lints> | local + CI | |
| 12 | Tests + diff coverage | | CI | |
| 13 | Commit hygiene | lefthook `commit-msg` | local | |

## Config snippets

<lint config, analyzer config, allowlist format: the parts that are not obvious>

## Makefile targets

<`check-fast` and `check` for this stack>

## Notes

<traps found while using these tools>
