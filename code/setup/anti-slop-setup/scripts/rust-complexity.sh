#!/usr/bin/env bash
#
# rust-complexity.sh — cyclomatic-complexity and file-length gate (rust-code-analysis-cli + jq).
#
# Usage: bash rust-complexity.sh [--base <ref>] [path...]   (default path: .; pass source dirs
#        such as crates/ or src/ so target/ is not scanned)
#   --base <ref>  only .rs files changed since merge-base with <ref> (ratchet for existing repos)
# Env: MAX_CYCLOMATIC (default 10), MAX_FILE_LINES (default 400, source lines of code).
# Clippy covers cognitive complexity, function length, arguments and nesting; this covers
# what clippy does not measure.

set -euo pipefail

max_cyc="${MAX_CYCLOMATIC:-10}"
max_loc="${MAX_FILE_LINES:-400}"

if [ "${1:-}" = --base ]; then
  [ -n "${2:-}" ] || { echo "usage: $0 [--base <ref>] [path...]" >&2; exit 2; }
  mb=$(git merge-base "$2" HEAD); shift 2
  mapfile -t paths < <(git diff --name-only --diff-filter=AM "$mb" HEAD -- '*.rs')
  [ "${#paths[@]}" -gt 0 ] || exit 0
else
  paths=("${@:-.}")
fi

# rust-code-analysis-cli skips "." (hidden-path filter): pass "$PWD" and strip it from names.
args=(); for p in "${paths[@]}"; do case "$p" in .|./) p="$PWD" ;; esac; args+=(-p "$p"); done
rust-code-analysis-cli -m -O json "${args[@]}" |
  jq -r --argjson cyc "$max_cyc" --argjson loc "$max_loc" --arg pwd "$PWD/" '
  (.name | ltrimstr($pwd)) as $file
  | (select(.metrics.loc.sloc > $loc)
      | "\($file): \(.metrics.loc.sloc | floor) source lines > \($loc)"),
    (.. | objects | select(.kind == "function" and .metrics.cyclomatic.sum > $cyc)
      | "\($file):\(.start_line): \(.name) cyclomatic \(.metrics.cyclomatic.sum | floor) > \($cyc)")
' | tee /dev/stderr | { ! grep -q .; }
