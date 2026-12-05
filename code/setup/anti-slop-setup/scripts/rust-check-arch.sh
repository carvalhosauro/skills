#!/usr/bin/env bash
#
# rust-check-arch.sh — default-deny check of internal crate edges in a Cargo workspace.
#
# Usage: bash rust-check-arch.sh [arch.toml]     (run from the workspace root; needs cargo + jq)
#
# arch.toml lists, for every workspace member, the internal crates it may depend on
# (one line per crate, single-line arrays):
#
#   [allow]
#   domain   = []
#   app      = ["domain"]
#   infra-db = ["domain"]
#   api      = ["app", "domain", "infra-db"]
#
# Fails when a member has no entry, or when it has a normal/build path dependency on a
# member not in its list. dev-dependencies are not checked.

set -euo pipefail

cfg="${1:-arch.toml}"
[ -f "$cfg" ] || { echo "missing $cfg" >&2; exit 2; }

allowed=$(awk '
  /^\[/ { sec = ($0 ~ /^\[allow\][ \t]*$/); next }
  sec && /=/ {
    name = $0; sub(/[ \t]*=.*/, "", name); gsub(/[ \t"]/, "", name)
    list = $0; sub(/^[^=]*=[ \t]*\[/, "", list); sub(/\].*/, "", list); gsub(/[ \t"]/, "", list)
    printf "%s:%s\n", name, list
  }' "$cfg")

meta=$(cargo metadata --format-version 1 --no-deps)
members=$(jq -r '.packages[].name' <<<"$meta")
edges=$(jq -r '.packages[] | .name as $n | .dependencies[]
  | select(.path != null and .kind != "dev") | "\($n) \(.name)"' <<<"$meta")

bad=0
for m in $members; do
  grep -q "^$m:" <<<"$allowed" || { echo "$cfg: no entry for crate '$m'"; bad=1; }
done
while read -r from to; do
  [ -n "$from" ] || continue
  grep -qx "$to" <<<"$members" || continue
  list=$(grep "^$from:" <<<"$allowed" | cut -d: -f2 || true)
  case ",$list," in *",$to,"*) ;; *) echo "forbidden edge: $from -> $to (add to $cfg [allow].$from to permit)"; bad=1 ;; esac
done <<<"$edges"
exit $bad
