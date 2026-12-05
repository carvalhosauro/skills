# Rust — anti-slop tools

Detect: `Cargo.toml`. Workspace or single crate; the snippets assume a workspace with members
under `crates/` (set `SRC` in the Makefile to the repo's real source dirs, e.g. `src`). Scripts
referenced as `scripts/…` are this skill's `scripts/`, copied into the repo's `scripts/` when the
plan is applied. Local tools: `lefthook`, `jq`, `gitleaks`, `cargo-machete`; CI adds
`rust-code-analysis-cli`, `cargo-deny`, `cargo-nextest`, `cargo-llvm-cov`, `diff-cover`. `#[expect]`
needs Rust ≥ 1.81.

## Tools by category

| # | Category | Tool + command | Tier | Typical time (warm) |
|---|---|---|---|---|
| 1 | Formatting | `rustfmt --check <staged .rs>` local, `cargo fmt --all --check` CI | local + CI | < 1 s |
| 2 | Lint | `cargo clippy --workspace --all-targets --locked -- -D warnings` with `[workspace.lints]` | local + CI | 1–8 s incremental; time it, move to CI if it breaks 10 s |
| 3 | Type check | covered by clippy (it type-checks) | — | — |
| 4 | Complexity | clippy: `cognitive_complexity`, `too_many_lines`, `too_many_arguments`, `excessive_nesting` + `clippy.toml`; cyclomatic + file length: `scripts/rust-complexity.sh` (rust-code-analysis-cli) | local (clippy) + CI | rca < 1 s per 10k LOC |
| 5 | Architecture | internal crates: `scripts/rust-check-arch.sh` + `arch.toml` (allowlist). Modules inside one crate have no allowlist tool here: `pub(crate)` + `unreachable_pub` limit visibility but do not stop `crate::domain` using `crate::infra`, so a single-crate repo is "weak" on 5 | local + CI | < 1 s |
| 6 | Dependencies | external crate placement, advisories, licenses, sources, duplicates: `cargo deny check`; unused: `cargo machete`; `Cargo.lock` tracked (`make lockfile`) + `--locked` | local (machete) + CI (deny) | machete < 1 s; deny needs network |
| 7 | Dead code | rustc `dead_code` + `unreachable_pub` under `-D warnings` | local + CI | in clippy |
| 8 | Duplication | `npx jscpd --threshold 3 --min-tokens 50 --format rust $(SRC)`: fails when total duplication > 3%; 50 tokens is the smallest clone counted | CI | |
| 9 | Secrets | `gitleaks` on staged / on the PR range | local + CI | < 1 s |
| 10–11 | Markers, suppressions | `scripts/check-markers.sh` + clippy `dbg_macro`, `print_stdout`, `print_stderr`, `todo`, `unimplemented`, `unwrap_used`, `expect_used`, `panic`, `allow_attributes_without_reason` | local + CI | < 1 s |
| 12 | Tests + diff coverage | `cargo nextest run`; `cargo llvm-cov nextest --lcov` + `diff-cover --fail-under 80` | CI | |
| 13 | Commit hygiene | lefthook `commit-msg` → `make commit-msg`; `make large-files` (staged blobs > 1 MiB, binaries outside `BINARY_ALLOW`) | local | < 1 s |
| — | Semver (published libs only) | `cargo semver-checks` | CI | |

## Config snippets

Root `Cargo.toml` (each member adds `[lints] workspace = true`):

```toml
[workspace.lints.rust]
unsafe_code = "forbid"
unreachable_pub = "warn"

[workspace.lints.clippy]
all = { level = "warn", priority = -1 }
pedantic = { level = "warn", priority = -1 }
cognitive_complexity = "warn"
too_many_lines = "warn"
too_many_arguments = "warn"
excessive_nesting = "warn"
unwrap_used = "warn"
expect_used = "warn"
panic = "warn"
todo = "warn"
unimplemented = "warn"
dbg_macro = "warn"
print_stdout = "warn"
print_stderr = "warn"
allow_attributes_without_reason = "warn"
```

`warn` + `-D warnings` on the command line: the editor shows warnings, the gate fails on them.
A binary that must print takes `#[expect(clippy::print_stdout, reason = "CLI output")]` on that
function.

`clippy.toml`:

```toml
cognitive-complexity-threshold = 15
too-many-lines-threshold = 60
too-many-arguments-threshold = 5
excessive-nesting-threshold = 6   # clippy counts every block, impl and fn body included: ~4 levels of control flow
allow-unwrap-in-tests = true
allow-expect-in-tests = true
allow-print-in-tests = true
allow-dbg-in-tests = true
allow-panic-in-tests = true
```

`excessive-nesting-threshold` is not the spec's "nesting 4" one to one: clippy counts `impl`, the
fn body and inline `mod` blocks as levels. Check 6 against a method with 4 nested `if`/`for` in
the repo and adjust so that the 5th level fails.

`rustfmt.toml` needs `edition = "2021"` (or the workspace edition) because plain `rustfmt` on
staged files does not read `Cargo.toml`.

`arch.toml` (internal edges, default-deny; a new crate without an entry fails). Example only:
propose the repo's current edges minus the violations, and list any edge whose layer is unclear
as an open question. In an existing repo a violating edge stays in the file, marked, so the gate
starts green; the target graph goes to the open questions:

```toml
[allow]
domain   = []
app      = ["domain"]
infra-db = ["domain"]
api      = ["app", "domain", "infra-db"]
# existing repo only: domain = ["infra-db"]   # anti-slop baseline: remove after inverting the dependency
```

`deny.toml` (external crates; `wrappers` = the only crates allowed to depend on it directly):

```toml
[advisories]
ignore = []   # RUSTSEC ids, each with a comment saying why

[bans]
multiple-versions = "deny"
wildcards = "deny"
allow-wildcard-paths = true
deny = [
  { crate = "sqlx", wrappers = ["infra-db"] },
  { crate = "reqwest", wrappers = ["infra-http"] },
]

[licenses]
allow = ["MIT", "Apache-2.0", "BSD-3-Clause", "ISC", "Unicode-3.0"]
private = { ignore = true }   # unpublished workspace members need no license
unused-allowed-license = "allow"

[sources]
unknown-registry = "deny"
unknown-git = "deny"
```

No external crates yet: keep `[advisories]`, `[licenses]`, `[sources]` and `deny = []`, and add
`wrappers` entries when the first external crate arrives.

`private.ignore` skips crates with `publish = false`; mark unpublished workspace members that way
(`publish = false` alone, without `private.ignore`, still fails `cargo deny check licenses`, and
`allow-wildcard-paths` only exempts path deps of unpublished crates, so `bans` fails too without it).
`multiple-versions = "deny"` fails on most real trees: list unavoidable duplicates under `skip` /
`skip-tree`, each with a reason.

## Makefile

```make
BASE ?= $(shell git symbolic-ref -q --short refs/remotes/origin/HEAD 2>/dev/null || echo origin/main)
SRC ?= crates
BINARY_ALLOW ?= [.](png|jpe?g|gif|svg|ico|webp|woff2?)$$
STAGED_RS := $(shell git diff --cached --name-only --no-renames --diff-filter=AM -- '*.rs')

.PHONY: check-fast check fmt lint arch markers complexity lockfile deps deny test coverage dup secrets large-files commit-msg

check-fast: lockfile large-files ## pre-commit, total <= 10 s
	@if [ -n "$(STAGED_RS)" ]; then rustfmt --check $(STAGED_RS); fi
	cargo clippy --workspace --all-targets --locked -- -D warnings
	bash scripts/check-markers.sh --staged
	bash scripts/rust-check-arch.sh
	cargo machete
	gitleaks git --staged --redact --no-banner

check: lockfile fmt lint arch markers complexity deps deny coverage dup secrets ## CI (coverage runs the tests)

fmt:        ; cargo fmt --all --check
lint:       ; cargo clippy --workspace --all-targets --locked -- -D warnings
arch:       ; bash scripts/rust-check-arch.sh
markers:    ; bash scripts/check-markers.sh --base $(BASE)
complexity: ; bash scripts/rust-complexity.sh $(SRC)
lockfile:   ; @git ls-files --error-unmatch Cargo.lock >/dev/null 2>&1 || { echo "Cargo.lock must be committed (--locked)"; exit 1; }
deps:       ; cargo machete
deny:       ; cargo deny check
test:       ; cargo nextest run --workspace --locked
coverage:
	cargo llvm-cov nextest --workspace --locked --lcov --output-path target/lcov.info
	diff-cover target/lcov.info --compare-branch=$(BASE) --fail-under=80
dup:        ; npx --yes jscpd --threshold 3 --min-tokens 50 --format rust $(SRC)
secrets:    ; gitleaks git --redact --no-banner --log-opts="$(BASE)..HEAD"

large-files: ## staged blobs over 1 MiB, staged binaries outside BINARY_ALLOW
	@git diff --cached --name-only --no-renames --diff-filter=AM | while read -r f; do \
	  [ "$$(git cat-file -s ":$$f")" -le 1048576 ] || { echo "too large (> 1 MiB): $$f"; exit 1; }; done
	@git diff --cached --numstat --no-renames --diff-filter=AM | \
	  awk -F'\t' -v ok='$(BINARY_ALLOW)' '$$1 == "-" && $$3 !~ ok { print "binary file: " $$3; bad = 1 } END { exit bad }'

commit-msg: ## lefthook passes the message file as MSG; git's own fixup!/squash!/Revert/Merge pass
	@head -1 "$(MSG)" | grep -qE '^((feat|fix|refactor|perf|test|docs|build|ci|chore|style|revert)(\([a-z0-9-]+\))?!?: .{1,72}|(fixup|squash|amend)! .+|Revert ".+|Merge .+)$$' \
	  || { echo "commit subject must be Conventional Commits: type(scope): summary"; exit 1; }
```

Existing repo (ratchet): `complexity: ; bash scripts/rust-complexity.sh --base $(BASE)` so only
changed files are gated; `markers` and `coverage` are already diff-scoped. Clippy cannot be
diff-scoped: in the baseline PR, put `#[expect(clippy::<lint>, reason = "anti-slop baseline")]` on
each violating item, one lint per attribute (rustfmt wraps long attributes; the markers script reads
wrapped ones too, but short ones diff better). `expect` warns once the violation is gone, so
`-D warnings` forces removing the line. A `#![expect]` at the crate root would switch the lint off
for new code as well. A lint with more than 50 sites (often pedantic `must_use_candidate`) is set
to `"allow"` in `[workspace.lints.clippy]` with a `# anti-slop backlog` comment and listed in the
backlog. The lint config, `clippy.toml`, `publish = false` and the `#[expect]` lines land together
in the baseline PR: an `expect` for a lint that is not enabled fails `-D warnings`
(`unfulfilled_lint_expectations`).

Over-limit files and functions that exist today go in `.complexity-baseline`: `path <lines>` (the
file may shrink, not grow) or `path:function`. An unused dependency is a one-line fix in the
baseline PR; a machete false positive goes in `[package.metadata.cargo-machete] ignored`.
Formatting: one `cargo fmt --all` commit, its hash in `.git-blame-ignore-revs`.

## lefthook.yml

```yaml
pre-commit:
  commands:
    check-fast:
      run: make check-fast
commit-msg:
  commands:
    conventional:
      run: make commit-msg MSG={1}
```

Hooks are not active after a clone until `lefthook install` runs: it goes in the apply order and
in the `AGENTS.md` setup lines.

## CI (`.github/workflows/check.yml`)

```yaml
name: check
on:
  pull_request:
  push:
    branches: [main]
permissions:
  contents: read
jobs:
  check:
    runs-on: ubuntu-latest
    strategy:
      fail-fast: false
      matrix:
        target: [lockfile, fmt, lint, arch, markers, complexity, deps, deny, coverage, dup, secrets]
    env:
      # PR: diff against the base branch. Push to main: diff against the previous tip.
      BASE: ${{ github.event_name == 'pull_request' && format('origin/{0}', github.base_ref) || github.event.before }}
    steps:
      - uses: actions/checkout@v5
        with: { fetch-depth: 0 }
      - uses: dtolnay/rust-toolchain@stable
        with: { components: "clippy, rustfmt, llvm-tools-preview" }
      - uses: Swatinem/rust-cache@v2
      - uses: taiki-e/install-action@v2
        if: contains(fromJSON('["deps", "deny", "coverage"]'), matrix.target)
        with: { tool: "cargo-machete,cargo-deny,cargo-nextest,cargo-llvm-cov" }
      - name: rust-code-analysis-cli (not packaged by install-action)
        if: matrix.target == 'complexity'
        run: cargo install --locked rust-code-analysis-cli
      - name: gitleaks (release binary)
        if: matrix.target == 'secrets'
        env: { GH_TOKEN: "${{ github.token }}" }
        run: |
          gh release download -R gitleaks/gitleaks -p '*_linux_x64.tar.gz' -O - | tar xz -C "$RUNNER_TEMP" gitleaks
          echo "$RUNNER_TEMP" >> "$GITHUB_PATH"
      - run: pipx install diff-cover
        if: matrix.target == 'coverage'
      - run: make ${{ matrix.target }} BASE="$BASE"
```

## Notes

- Clippy has no cyclomatic lint and no file-length lint; `rust-complexity.sh` fills both.
- rust-code-analysis counts every `?` as a branch: a function with 12 `?` and no `if` scores 13.
  I/O-heavy code hits the threshold of 10 early; if the audit shows that, raise it as an open
  question (`MAX_CYCLOMATIC`) instead of baselining many functions.
- `rustfmt` on a staged `lib.rs` also checks every `mod` child file, and clippy and machete always
  run on the whole workspace: "staged only" applies where the tool allows it.
- `STAGED_RS` splits on spaces; a `.rs` path with a space needs `cargo fmt --all --check` instead.
- jscpd misses repetition made of blocks under 50 tokens (hundreds of 3-line near-copies); say so
  and mark category 8 "weak" when the audit sees it.
- `cargo deny` `wrappers` is a deny-list: it restricts only the crates listed. That is right for
  external crates and wrong for internal layers, hence `arch.toml`.
- A crate named `core`, `std` or `alloc` shadows the sysroot crate for its dependents: explicit
  `::core::…` paths and third-party proc-macros that emit them break (std macros use `$crate` and
  keep working). Flag the rename as an open question.
- `rustfmt --check` on staged paths reads the working tree, not the staged blob; with partial
  staging (`git add -p`) the hook can pass or fail on unstaged lines.
- `jscpd` on a tiny repo prints "analyzed no files" (default `--min-lines 5`) and exits 0; that is
  not a broken config.
- Clippy over 10 s on a large workspace: keep `rustfmt`, markers, arch, machete and gitleaks in
  `check-fast`, move clippy to a `pre-push` hook and CI, and record the measured time.
- `-D warnings` stops at the first crate that fails, so it cannot list a backlog. Count with
  `cargo clippy --workspace --all-targets --message-format=short` (no `-D`).
- `unreachable_pub` and `dead_code` miss unused `pub` items exported from a library root; list
  them by hand in the audit and call category 7 "weak" for library crates.
- gitleaks before v8.19 has no `git` subcommand: use `gitleaks protect --staged` there.
