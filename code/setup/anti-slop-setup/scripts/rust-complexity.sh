#!/usr/bin/env bash
#
# rust-complexity.sh — cyclomatic-complexity and file-length gate (rust-code-analysis-cli + jq).
#
# Usage: bash rust-complexity.sh [--base <ref>] [path...]   (default path: .; pass source dirs
#        such as crates/ or src/ so target/ is not scanned)
#   --base <ref>  only .rs files changed since merge-base with <ref> (ratchet for existing repos)
# Env: MAX_CYCLOMATIC (default 10), MAX_FILE_LINES (default 400, physical lines incl. blank and
#      comment lines: rca's sloc), COMPLEXITY_BASELINE (default .complexity-baseline): known
#      violations, one per line:
#        path 2115        file may keep up to 2115 lines (it may shrink, not grow)
#        path:function    skip that function (matches the bare name: every `new` in the file)
#      Shrink it as code is fixed; never add to it in a feature change.
# Note: rca counts each `?` as a branch, so I/O-heavy Rust scores higher than its if/match count.
# Clippy covers cognitive complexity, function length, arguments and nesting; this covers
# what clippy does not measure.

set -euo pipefail

max_cyc="${MAX_CYCLOMATIC:-10}"
max_loc="${MAX_FILE_LINES:-400}"

if [ "${1:-}" = --base ]; then
  [ -n "${2:-}" ] || { echo "usage: $0 [--base <ref>] [path...]" >&2; exit 2; }
  mb=$(git merge-base "$2" HEAD); shift 2
  paths=()
  while IFS= read -r f; do paths+=("$f"); done < <(git diff --name-only --no-renames --diff-filter=AM "$mb" HEAD -- '*.rs')
  [ "${#paths[@]}" -gt 0 ] || exit 0
else
  paths=("${@:-.}")
  for p in "${paths[@]}"; do [ -e "$p" ] || { echo "no such path: $p" >&2; exit 2; }; done
fi

baseline="${COMPLEXITY_BASELINE:-.complexity-baseline}"
bl=""; [ -f "$baseline" ] && bl=$(grep -Ev '^[[:space:]]*(#|$)' "$baseline" || true)

# rust-code-analysis-cli skips "." (hidden-path filter): pass "$PWD" and strip it from names.
args=(); for p in "${paths[@]}"; do case "$p" in .|./) p="$PWD" ;; esac; args+=(-p "$p"); done
json=$(rust-code-analysis-cli -m -O json "${args[@]}")
[ -n "$json" ] || { echo "rust-code-analysis-cli found no .rs files in: ${paths[*]}" >&2; exit 2; }
out=$(printf '%s\n' "$json" | jq -r --argjson cyc "$max_cyc" --argjson loc "$max_loc" --arg pwd "$PWD/" --arg bl "$bl" '
  ($bl | split("\n") | map(gsub("^\\s+|\\s+$"; "") | split(" ") | map(select(. != "")))
       | map(select(length > 0))) as $skip
  | (.name | ltrimstr($pwd)) as $file
  | ([$skip[] | select(.[0] == $file) | (.[1] // "1e18" | tonumber)] | max // $loc) as $fileloc
  | (select(.metrics.loc.sloc > ([$loc, $fileloc] | max))
      | "\($file): \(.metrics.loc.sloc | floor) lines > \([$loc, $fileloc] | max)"),
    (.. | objects | select(.kind == "function" and .metrics.cyclomatic.sum > $cyc)
      | .name as $fn | select([$skip[] | .[0]] | index(["\($file):\($fn)"]) | not)
      | "\($file):\(.start_line): \(.name) cyclomatic \(.metrics.cyclomatic.sum | floor) > \($cyc)")
')
[ -z "$out" ] || { printf '%s\n' "$out" >&2; exit 1; }
