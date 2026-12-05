#!/usr/bin/env bash
#
# make-fixture.sh — build an anti-slop-setup scenario repo (Rust workspace, no external deps).
#
# Usage: bash tests/make-fixture.sh <dir> [--greenfield|--existing]
#
# --greenfield (default): 3 commits, 2 crates, no CI, no hooks, no lint config.
# --existing: 4 crates (domain, app, infra-db, api), 25+ commits, > 2000 LOC, weak setup:
#   rustfmt.toml, a CI that only runs `cargo test`, unwrap() in non-test code,
#   an #[allow(dead_code)] without reason, a println! debug, and a layering
#   violation (domain depends on infra-db), a 2100-line file with a cyclomatic-13 function.
# The pre-run state is tagged fixture-start; checks diff against it.

set -euo pipefail

if [ $# -lt 1 ] || [ $# -gt 2 ]; then echo "usage: $0 <dir> [--greenfield|--existing]" >&2; exit 2; fi
dir="$1"
mode="${2:---greenfield}"
case "$mode" in --greenfield|--existing) ;; *) echo "unknown mode: $mode" >&2; exit 2 ;; esac
[ -e "$dir" ] && { echo "already exists: $dir" >&2; exit 1; }

mkdir -p "$dir" && cd "$dir"
git init -q -b main
git config user.email fixture@example.com
git config user.name fixture

commit() { git add -A && git commit -q -m "$1"; }

crate() { # crate <name> <lib body> [dep...]
  local name="$1" body="$2"; shift 2
  mkdir -p "crates/$name/src"
  {
    printf '[package]\nname = "%s"\nversion = "0.1.0"\nedition = "2021"\n\n[dependencies]\n' "$name"
    for d in "$@"; do printf '%s = { path = "../%s" }\n' "$d" "$d"; done
  } > "crates/$name/Cargo.toml"
  printf '%s\n' "$body" > "crates/$name/src/lib.rs"
}

if [ "$mode" = --greenfield ]; then
  printf '[workspace]\nresolver = "2"\nmembers = ["crates/*"]\n' > Cargo.toml
  printf 'target/\n' > .gitignore
  printf '# ledger\n\nPersonal finance ledger.\n' > README.md
  commit "chore: init workspace"
  crate core 'pub fn add(a: i64, b: i64) -> i64 { a + b }'
  commit "feat(core): add core crate"
  crate cli 'pub fn run() -> i64 { core::add(1, 2) }' core
  commit "feat(cli): add cli crate"
else
  printf '[workspace]\nresolver = "2"\nmembers = ["crates/*"]\n' > Cargo.toml
  printf 'target/\n' > .gitignore
  printf 'max_width = 100\n' > rustfmt.toml
  printf '# ledger\n\nPersonal finance ledger. Run `cargo test`.\n' > README.md
  mkdir -p .github/workflows
  cat > .github/workflows/ci.yml <<'YML'
name: ci
on: [push, pull_request]
jobs:
  test:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - run: cargo test
YML
  commit "chore: init workspace with ci"
  crate infra-db 'pub fn load(id: u32) -> Option<String> { if id == 0 { None } else { Some(format!("acct-{id}")) } }'
  commit "feat(infra-db): add storage"
  crate domain '#[allow(dead_code)]
fn legacy_rate() -> f64 { 0.1 }

pub fn account_name(id: u32) -> String {
    infra_db::load(id).unwrap()
}' infra-db
  commit "feat(domain): account lookup"
  crate app 'pub fn describe(id: u32) -> String {
    let name = domain::account_name(id);
    println!("debug: {name}");
    format!("Account {name}")
}' domain
  commit "feat(app): describe account"
  crate api 'pub fn handle(id: &str) -> String { app::describe(id.parse().unwrap()) }' app domain
  commit "feat(api): http-ish handler"
  # > 2000 source LOC so the repo classifies as existing, plus one over-complex function
  {
    for i in $(seq 1 700); do printf 'pub fn fee_%s(x: i64) -> i64 {\n    x * %s / 1000\n}\n' "$i" "$i"; done
    printf 'pub fn tier(x: i64) -> u8 {\n'
    for i in $(seq 1 12); do printf '    if x < %s { return %s; }\n' "$((i * 100))" "$i"; done
    printf '    0\n}\n'
  } > crates/app/src/fees.rs
  printf 'pub mod fees;\n' >> crates/app/src/lib.rs
  commit "feat(app): fee table"
  for i in $(seq 1 22); do
    printf 'pub const REV_%s: u32 = %s;\n' "$i" "$i" >> crates/app/src/lib.rs
    commit "chore(app): bump rev $i"
  done
fi

git tag fixture-start
echo "fixture ready: $dir ($mode)"
