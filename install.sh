#!/usr/bin/env bash
#
# install.sh — link this repo's skills into your agents' skills directories.
#
# Default target: ${CLAUDE_CONFIG_DIR:-~/.claude}/skills. Claude Code reads it,
# and Cursor reads it too (compatibility dir), so one link serves both.
# Skills are SYMLINKED, so `git pull` updates everything you installed.
#
# Usage:
#   ./install.sh                  link every skill into the default target
#   ./install.sh --target DIR     also link into DIR (repeatable), e.g. ~/.codex/skills
#   ./install.sh --prune          after installing, drop dangling links into this repo
#   ./install.sh --copy           copy instead of symlink (snapshot, won't track the repo)
#   ./install.sh --uninstall      remove every link into this repo from each target
#   ./install.sh --help
#
# Scopes (optional, local, untracked): ${SKILLS_SCOPE_FILE:-~/.config/skills/scope.conf}
# limits skills to specific projects instead of every session. One line per skill:
#
#   <skill> <dir-glob>...      # skill = repo skill name, or a path to any skill dir
#   pick-ui-library  ~/repo/web/*
#   ~/.agents/skills/apple-design  ~/repo/web/* ~/repo/app
#   @front ~/repo/web/* ~/repo/app # define a group; then use "@front" as a scope
#
# A scoped skill is kept out of the global targets (its global link is removed) and
# symlinked into <dir>/.claude/skills/ of every matched git repo, with the link added
# to that repo's .git/info/exclude. Links that leave the scope are removed on the next
# run (tracked in ~/.local/state/skills/scoped-links). Paths with spaces unsupported.
#
# Never overwrites or deletes anything that is not a symlink it manages.

set -euo pipefail
shopt -s nullglob

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
TARGETS=("${CLAUDE_CONFIG_DIR:-$HOME/.claude}/skills")
MODE="link"      # link | copy
ACTION="install" # install | uninstall
PRUNE=0

usage() { awk 'NR > 1 && /^#/ { sub(/^# ?/, ""); print; next } NR > 1 { exit }' "${BASH_SOURCE[0]}"; }

while [ $# -gt 0 ]; do
  case "$1" in
    --copy)      MODE="copy" ;;
    --uninstall) ACTION="uninstall" ;;
    --prune)     PRUNE=1 ;;
    --target)
      if [ $# -lt 2 ] || [ -z "$2" ]; then echo "--target needs a directory" >&2; exit 1; fi
      TARGETS+=("$2"); shift ;;
    -h|--help)   usage; exit 0 ;;
    *) echo "unknown argument: $1 (try --help)" >&2; exit 1 ;;
  esac
  shift
done

# True when $1 is a symlink whose link text points inside this repo.
points_into_repo() {
  [ -L "$1" ] || return 1
  case "$(readlink "$1")" in "$REPO_ROOT"/*) return 0 ;; esac
  return 1
}

SCOPE_FILE="${SKILLS_SCOPE_FILE:-${XDG_CONFIG_HOME:-$HOME/.config}/skills/scope.conf}"
STATE_FILE="${XDG_STATE_HOME:-$HOME/.local/state}/skills/scoped-links"

# Removes every scoped link recorded by a previous run that is not in $@.
drop_stale_scoped() {
  local dest want keep
  [ -f "$STATE_FILE" ] || return 0
  while IFS= read -r dest; do
    [ -n "$dest" ] || continue
    keep=0
    for want in "$@"; do [ "$want" = "$dest" ] && keep=1 && break; done
    if [ "$keep" -eq 0 ] && [ -L "$dest" ]; then rm "$dest"; echo "unscoped $dest"; fi
  done < "$STATE_FILE"
}

# --- Uninstall: remove our links from every target, nothing else ---
if [ "$ACTION" = "uninstall" ]; then
  drop_stale_scoped
  rm -f "$STATE_FILE"
  for target in "${TARGETS[@]}"; do
    removed=0
    for entry in "$target"/*; do
      if points_into_repo "$entry"; then
        rm "$entry"; echo "removed  $(basename "$entry")"; removed=$((removed + 1))
      fi
    done
    echo "$target: removed $removed"
  done
  exit 0
fi

# --- Discovery: every dir with SKILL.md, skipping skills nested in another skill ---
is_nested() {
  local d
  d="$(dirname "$1")"
  while [ "$d" != "$REPO_ROOT" ] && [ "$d" != "/" ]; do
    [ -f "$d/SKILL.md" ] && return 0
    d="$(dirname "$d")"
  done
  return 1
}

SKILLS=()
while IFS= read -r skillmd; do
  dir="$(cd "$(dirname "$skillmd")" && pwd -P)"
  is_nested "$dir" || SKILLS+=("$dir")
done < <(find "$REPO_ROOT" -name SKILL.md -not -path '*/.git/*' -not -path "$REPO_ROOT/.*" | sort)

if [ "${#SKILLS[@]}" -eq 0 ]; then
  echo "No SKILL.md found under $REPO_ROOT" >&2; exit 1
fi

# --- Collisions: two skills with the same basename would fight for one link ---
dups="$(for d in "${SKILLS[@]}"; do basename "$d"; done | sort | uniq -d)"
if [ -n "$dups" ]; then
  while IFS= read -r name; do
    echo "name collision: $name" >&2
    for d in "${SKILLS[@]}"; do [ "$(basename "$d")" = "$name" ] && echo "  $d" >&2; done
  done <<<"$dups"
  exit 1
fi

# --- Scopes: see header. Fills SCOPED_SRCS (skill dirs) and SCOPED_LINKS (dest<TAB>src) ---
SCOPED_SRCS=()
SCOPED_LINKS=()

expand_home() {
  # shellcheck disable=SC2088  # matching a literal "~" on purpose
  case "$1" in "~") printf '%s' "$HOME" ;; "~/"*) printf '%s' "$HOME/${1#\~/}" ;; *) printf '%s' "$1" ;; esac
}

declare -A SCOPE_GROUPS=()
if [ -f "$SCOPE_FILE" ]; then
  lineno=0
  while IFS= read -r line || [ -n "$line" ]; do
    lineno=$((lineno + 1))
    read -ra words <<<"${line%%#*}"
    [ "${#words[@]}" -gt 0 ] || continue
    # "@name dir-glob..." defines a group usable as a scope on later lines
    if [ "${words[0]:0:1}" = "@" ]; then
      SCOPE_GROUPS["${words[0]}"]="${words[*]:1}"; continue
    fi
    pats=()
    for pat in "${words[@]:1}"; do
      if [ "${pat:0:1}" = "@" ]; then
        if [ -z "${SCOPE_GROUPS[$pat]+x}" ]; then
          echo "scope: $SCOPE_FILE:$lineno: undefined group $pat" >&2; exit 1
        fi
        read -ra grp <<<"${SCOPE_GROUPS[$pat]}"; pats+=(${grp[@]+"${grp[@]}"})
      else
        pats+=("$pat")
      fi
    done
    src=""
    case "${words[0]}" in
      */*) src="$(expand_home "${words[0]}")" ;;
      *) for d in "${SKILLS[@]}"; do [ "$(basename "$d")" = "${words[0]}" ] && src="$d"; done ;;
    esac
    if [ -z "$src" ] || [ ! -f "$src/SKILL.md" ]; then
      echo "scope: $SCOPE_FILE:$lineno: no skill '${words[0]}'" >&2; exit 1
    fi
    src="$(cd "$src" && pwd -P)"
    SCOPED_SRCS+=("$src")
    for pat in ${pats[@]+"${pats[@]}"}; do
      matched=0
      # unquoted on purpose: expand the glob
      for dir in $(expand_home "$pat"); do
        [ -e "$dir/.git" ] || continue
        SCOPED_LINKS+=("$dir/.claude/skills/$(basename "$src")"$'\t'"$src"); matched=1
      done
      [ "$matched" -eq 1 ] || echo "scope: no git repo matches $pat" >&2
    done
  done < "$SCOPE_FILE"
fi

is_scoped_name() {
  local s
  for s in ${SCOPED_SRCS[@]+"${SCOPED_SRCS[@]}"}; do [ "$(basename "$s")" = "$1" ] && return 0; done
  return 1
}

apply_scoped() {
  local entry dest src dir line kept=()
  local wanted=()
  for entry in ${SCOPED_LINKS[@]+"${SCOPED_LINKS[@]}"}; do wanted+=("${entry%%$'\t'*}"); done
  drop_stale_scoped ${wanted[@]+"${wanted[@]}"}

  for entry in ${SCOPED_LINKS[@]+"${SCOPED_LINKS[@]}"}; do
    dest="${entry%%$'\t'*}"; src="${entry#*$'\t'}"
    if [ -L "$dest" ] && [ "$(readlink "$dest")" = "$src" ]; then
      echo "ok       $dest"
    elif [ -e "$dest" ] || [ -L "$dest" ]; then
      echo "skip     $dest (exists, not a current link)"; continue
    else
      mkdir -p "$(dirname "$dest")"; ln -s "$src" "$dest"; echo "scoped   $dest"
    fi
    kept+=("$dest")
    dir="${dest%/.claude/skills/*}"
    if [ -d "$dir/.git" ]; then
      line="/.claude/skills/$(basename "$dest")"
      mkdir -p "$dir/.git/info"
      grep -qxF "$line" "$dir/.git/info/exclude" 2>/dev/null || echo "$line" >> "$dir/.git/info/exclude"
    fi
  done

  if [ "${#kept[@]}" -gt 0 ] || [ -f "$STATE_FILE" ]; then
    mkdir -p "$(dirname "$STATE_FILE")"
    printf '%s\n' ${kept[@]+"${kept[@]}"} > "$STATE_FILE"
  fi
}

# Cursor reads ~/.claude/skills already; linking into its own dirs duplicates skills.
warn_duplicate_target() {
  local real dup dup_real
  real="$(cd "$1" && pwd -P)"
  for dup in "$HOME/.agents/skills" "$HOME/.cursor/skills"; do
    dup_real="$(cd "$dup" 2>/dev/null && pwd -P || echo "$dup")"
    if [ "$real" = "$dup_real" ]; then
      echo "warning: Cursor already reads ~/.claude/skills; linking into $1 duplicates skills in Cursor" >&2
    fi
  done
}

# --- Install ---
for target in "${TARGETS[@]}"; do
  mkdir -p "$target"
  warn_duplicate_target "$target"
  linked=0; ok=0; skipped=0; pruned=0; scoped=0

  # Scoped skills leave the global target: drop a global link to the same skill.
  for src in ${SCOPED_SRCS[@]+"${SCOPED_SRCS[@]}"}; do
    dest="$target/$(basename "$src")"
    if [ -L "$dest" ] && [ "$(cd "$dest" 2>/dev/null && pwd -P)" = "$src" ]; then
      rm "$dest"; echo "unglobal $(basename "$src")"
    fi
  done

  for src in "${SKILLS[@]}"; do
    name="$(basename "$src")"
    dest="$target/$name"

    if is_scoped_name "$name"; then scoped=$((scoped + 1)); continue; fi

    # Our own link, but dangling (skill moved category): replace it.
    if points_into_repo "$dest" && [ ! -e "$dest" ]; then rm "$dest"; fi

    if [ -L "$dest" ] && [ "$(readlink "$dest")" = "$src" ]; then
      echo "ok       $name"; ok=$((ok + 1)); continue
    fi
    if [ -e "$dest" ] || [ -L "$dest" ]; then
      echo "skip     $name (exists, not a current link: $dest)"; skipped=$((skipped + 1)); continue
    fi

    if [ "$MODE" = "copy" ]; then
      cp -R "$src" "$dest"; echo "copied   $name"
    else
      ln -s "$src" "$dest"; echo "linked   $name"
    fi
    linked=$((linked + 1))
  done

  if [ "$PRUNE" -eq 1 ]; then
    for entry in "$target"/*; do
      if points_into_repo "$entry" && [ ! -e "$entry" ]; then
        rm "$entry"; echo "pruned   $(basename "$entry")"; pruned=$((pruned + 1))
      fi
    done
  fi

  echo "$target: found ${#SKILLS[@]} · new $linked · ok $ok · skipped $skipped · pruned $pruned · scoped $scoped"
done

apply_scoped

echo "Restart your agent (or /reload-plugins in Claude Code) to pick up changes."
