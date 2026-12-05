#!/usr/bin/env bash
# tests/scripts.test.sh — check-markers.sh, rust-check-arch.sh, rust-complexity.sh.
# rust-check-arch needs cargo + jq; rust-complexity needs rust-code-analysis-cli + jq.
set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
SCRIPTS="$HERE/../scripts"
fails=0
check() {
  if [ "$2" -eq 0 ]; then echo "PASS  $1"; else echo "FAIL  $1"; fails=$((fails + 1)); fi
}

root="$(cd "$(mktemp -d)" && pwd -P)"
trap 'rm -rf "$root"' EXIT
g() { git -C "$root/m" -c user.name=t -c user.email=t@t "$@"; }

# --- check-markers.sh
mkdir -p "$root/m" && g init -q -b main
echo '#[allow(dead_code, reason = "old")]' > "$root/m/old.rs"
g add -A && g commit -qm init && g checkout -qb feat
cat > "$root/m/a.rs" <<'EOF'
// TODO fix later
// TODO(#12) tracked
// FIXME(ABC-9) tracked
let x = dbg!(y);
#[allow(dead_code)]
#[allow(dead_code, reason = "used by macro")]
#[ignore]
#[ignore = "slow"]
fn todo_list() {}
#![allow(clippy::all)]
#[expect(
    clippy::unwrap_used,
    reason = "wrapped by rustfmt"
)]
#[expect(
    clippy::print_stdout,
)]
EOF
cat > "$root/m/b.ts" <<'EOF'
console.log(x)
it.only("x")
// eslint-disable-next-line no-any
// eslint-disable-next-line no-any -- legacy api
// @ts-ignore
// @ts-expect-error -- lib types wrong
// @ts-expect-error
EOF
cat > "$root/m/c.py" <<'EOF'
import os  # noqa
import sys  # noqa: F401
x = 1  # type: ignore
y = 1  # type: ignore[attr-defined]
@pytest.mark.skip
@pytest.mark.skip(reason="flaky")
EOF
printf '//nolint\n//nolint:errcheck // closed below\nt.Skip()\nt.Skip("needs db")\n' > "$root/m/d.go"
g add -A
out="$(cd "$root/m" && bash "$SCRIPTS/check-markers.sh" --staged)"; rc=$?
hits=$(grep -c ' — ' <<<"$out")
[ "$rc" -eq 1 ] && [ "$hits" -eq 16 ]
check "markers --staged: 16 hits, exit 1 (got $hits, rc $rc)" $?
grep -q 'a\.rs:10: suppression without reason' <<<"$out" && grep -q 'a\.rs:15: suppression without reason' <<<"$out"
check "markers: inner attribute and wrapped attribute without reason" $?
! grep -qE 'a\.rs:(2|3|6|8|9|11|12|13|14|16|17):|b\.ts:(4|6):|c\.py:(2|4|6):|d\.go:(2|4):' <<<"$out"
check "markers --staged: no false positives" $?

g commit -qm feat
out="$(cd "$root/m" && bash "$SCRIPTS/check-markers.sh" --base main)"; rc=$?
[ "$rc" -eq 1 ] && grep -q '^suppression count rose by' <<<"$out"
check "markers --base: suppression count ratchet" $?

g checkout -q main
(cd "$root/m" && bash "$SCRIPTS/check-markers.sh" --staged >/dev/null); check "markers: clean index passes" $?

cp "$SCRIPTS/check-markers.sh" "$root/m/" && g add -A
(cd "$root/m" && bash "$SCRIPTS/check-markers.sh" --staged >/dev/null); check "markers: skips itself" $?
g reset -q --hard

printf 'model.fit(x)\nUser.objects.only("id")\n' > "$root/m/ok.py" && g add -A
(cd "$root/m" && bash "$SCRIPTS/check-markers.sh" --staged >/dev/null); check "markers: no false positive on .fit( / .objects.only(" $?
g reset -q --hard && g clean -qfd

g mv old.rs renamed.rs && echo 'let y = dbg!(z);' >> "$root/m/renamed.rs" && g add -A
out="$(cd "$root/m" && GIT_CONFIG_COUNT=2 GIT_CONFIG_KEY_0=diff.noprefix GIT_CONFIG_VALUE_0=true \
  GIT_CONFIG_KEY_1=diff.external GIT_CONFIG_VALUE_1=false bash "$SCRIPTS/check-markers.sh" --staged)"; rc=$?
[ "$rc" -eq 1 ] && grep -q '^renamed\.rs:2: debug leftover' <<<"$out"
check "markers: renamed file, noprefix and external diff config still checked" $?
g reset -q --hard

# --- rust-check-arch.sh
if command -v cargo >/dev/null && command -v jq >/dev/null; then
  w="$root/w"; mkdir -p "$w"
  printf '[workspace]\nresolver = "2"\nmembers = ["crates/*"]\n' > "$w/Cargo.toml"
  mk() { mkdir -p "$w/crates/$1/src"; : > "$w/crates/$1/src/lib.rs"
         { printf '[package]\nname = "%s"\nversion = "0.1.0"\nedition = "2021"\n\n[dependencies]\n' "$1"
           for d in "${@:2}"; do printf '%s = { path = "../%s" }\n' "$d" "$d"; done; } > "$w/crates/$1/Cargo.toml"; }
  mk infra; mk domain infra; mk api domain
  printf '[allow]\ninfra = []\ndomain = []\napi = ["domain"]\n' > "$w/arch.toml"
  out="$(cd "$w" && bash "$SCRIPTS/rust-check-arch.sh")"; rc=$?
  [ "$rc" -eq 1 ] && grep -q 'forbidden edge: domain -> infra' <<<"$out"
  check "arch: unlisted edge fails" $?
  printf '[allow]\ninfra = []\ndomain = [ "infra" ]\n' > "$w/arch.toml"
  out="$(cd "$w" && bash "$SCRIPTS/rust-check-arch.sh")"; rc=$?
  [ "$rc" -eq 1 ] && grep -q "no entry for crate 'api'" <<<"$out"
  check "arch: crate without entry fails" $?
  printf '[allow]\ninfra = []\ndomain = ["infra"]\napi = ["domain"]\n[other]\nx = ["y"]\n' > "$w/arch.toml"
  (cd "$w" && bash "$SCRIPTS/rust-check-arch.sh"); check "arch: allowed graph passes" $?
else
  echo "SKIP  arch (cargo or jq missing)"
fi

# --- rust-complexity.sh
if command -v rust-code-analysis-cli >/dev/null && command -v jq >/dev/null; then
  c="$root/c"; mkdir -p "$c"
  cat > "$c/a.rs" <<'EOF'
fn branchy(x: u32) -> u32 {
    if x == 1 { 1 } else if x == 2 { 2 } else if x == 3 { 3 } else { 0 }
}
fn flat() -> u32 { 1 }
EOF
  (cd "$c" && bash "$SCRIPTS/rust-complexity.sh" . 2>/dev/null); check "complexity: under threshold passes" $?
  out="$(cd "$c" && MAX_CYCLOMATIC=2 bash "$SCRIPTS/rust-complexity.sh" . 2>&1)"; rc=$?
  [ "$rc" -eq 1 ] && grep -q 'branchy cyclomatic' <<<"$out" && ! grep -q 'flat' <<<"$out"
  check "complexity: over threshold fails, names the function" $?
  out="$(cd "$c" && MAX_FILE_LINES=2 bash "$SCRIPTS/rust-complexity.sh" . 2>&1)"; rc=$?
  [ "$rc" -eq 1 ] && grep -q ' lines > 2' <<<"$out"
  check "complexity: file length gate" $?
  printf '# known\na.rs\na.rs:branchy\n' > "$c/.complexity-baseline"
  (cd "$c" && MAX_CYCLOMATIC=2 MAX_FILE_LINES=2 bash "$SCRIPTS/rust-complexity.sh" . 2>/dev/null)
  check "complexity: baseline file skips listed file and function" $?
  printf 'a.rs 3\na.rs:branchy\n' > "$c/.complexity-baseline"
  out="$(cd "$c" && MAX_FILE_LINES=2 bash "$SCRIPTS/rust-complexity.sh" . 2>&1)"; rc=$?
  [ "$rc" -eq 1 ] && grep -q 'a.rs: 4 lines > 3' <<<"$out"
  check "complexity: baselined file may not grow past its recorded size" $?
  (cd "$c" && bash "$SCRIPTS/rust-complexity.sh" crates >/dev/null 2>&1); [ $? -eq 2 ]
  check "complexity: missing path fails instead of passing" $?
else
  echo "SKIP  complexity (rust-code-analysis-cli or jq missing)"
fi

echo; [ "$fails" -eq 0 ] && echo "all passed" || { echo "$fails failed"; exit 1; }
