#!/usr/bin/env bash
# tests/review.test.sh — review.sh against a fake codex. No network, no quota.
set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
REVIEW="$HERE/../scripts/review.sh"
fails=0
check() {
  if [ "$2" -eq 0 ]; then echo "PASS  $1"; else echo "FAIL  $1"; fails=$((fails + 1)); fi
}

root="$(cd "$(mktemp -d)" && pwd -P)"
trap 'rm -rf "$root"' EXIT
export XDG_CACHE_HOME="$root/cache" FAKE="$root/fake"
unset CODEX_LOOP_MAX CODEX_LOOP_MODEL
mkdir -p "$root/bin" "$root/m" "$FAKE"

# Fake codex: records its arguments, answers with $FAKE/reply, exits with $FAKE/rc.
cat > "$root/bin/codex" <<'SH'
#!/usr/bin/env bash
printf '%s\n' "$@" > "$FAKE/args"
cat > "$FAKE/prompt"
while [ $# -gt 0 ]; do [ "$1" = -o ] && out="$2"; shift; done
[ ! -f "$FAKE/reply" ] || cp "$FAKE/reply" "$out"
exit "$(cat "$FAKE/rc")"
SH
chmod +x "$root/bin/codex"
export PATH="$root/bin:$PATH"

g() { git -C "$root/m" -c user.name=t -c user.email=t@t "$@"; }
run() { (cd "$root/m" && bash "$REVIEW" "$@" 2>&1); }
finding() { printf '{"summary":"s","findings":[{"id":"A1","severity":"%s","title":"t","location":"a:1","evidence":"e","acceptance":"a"}]}' "$1" > "$FAKE/reply"; }
model_arg() { grep -A1 -xE -- '-m|--model' "$FAKE/args" | tail -n 1; }

echo 0 > "$FAKE/rc"
g init -q -b main && echo 1 > "$root/m/a" && g add -A && g commit -qm init

run start >/dev/null; check "start on a clean tree" $?
[ -z "$(g status --porcelain)" ]; check "state stays out of git status" $?
run next >/dev/null; [ $? -eq 1 ]; check "next without a new commit fails" $?

echo 2 > "$root/m/a" && g commit -qam change
finding P1; run next >/dev/null; [ $? -eq 10 ]; check "P1 blocks with exit 10" $?
[ "$(model_arg)" = gpt-6.3-astra ]; check "reviews with gpt-6.3-astra by default (got '$(model_arg)')" $?

echo "A1 | contestado | prova-xyz" > "$root/m/.codex-loop/respostas.md"
finding P2; CODEX_LOOP_MODEL=other run next >/dev/null; check "P2 alone approves with exit 0" $?
[ "$(model_arg)" = other ]; check "CODEX_LOOP_MODEL overrides the model" $?
grep -q prova-xyz "$FAKE/prompt"; check "answers reach the next round's prompt" $?

echo 1 > "$FAKE/rc"; run next >/dev/null; [ $? -eq 1 ]; check "codex failure is not approval" $?
echo 0 > "$FAKE/rc"; echo nope > "$FAKE/reply"
run next >/dev/null; [ $? -eq 1 ]; check "invalid reply is not approval" $?
rm "$FAKE/reply"; run next >/dev/null; [ $? -eq 1 ]; check "missing reply is not approval" $?

finding P1; run next >/dev/null; [ $? -eq 10 ]; check "failed rounds do not use up the limit" $?
run next >/dev/null; [ $? -eq 3 ]; check "round limit exits 3" $?

echo 3 > "$root/m/a"; run start >/dev/null; [ $? -eq 1 ]; check "dirty tree is refused" $?

echo; [ "$fails" -eq 0 ] && echo "all passed" || { echo "$fails failed"; exit 1; }
