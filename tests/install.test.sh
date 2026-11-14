#!/usr/bin/env bash
# tests/install.test.sh — exercises install.sh against throwaway fixture repos.
# Never touches the real $HOME: every run gets its own HOME and CLAUDE_CONFIG_DIR.
set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
INSTALL="$HERE/../install.sh"
fails=0

# new_fixture <skill-path>... → prints root of a fresh fixture (root/repo, root/home)
new_fixture() {
  local root s
  root="$(cd "$(mktemp -d)" && pwd -P)"
  mkdir -p "$root/repo" "$root/home"
  cp "$INSTALL" "$root/repo/install.sh"
  for s in "$@"; do
    mkdir -p "$root/repo/$s"
    printf -- '---\nname: %s\n---\n' "$(basename "$s")" > "$root/repo/$s/SKILL.md"
  done
  echo "$root"
}

# run <root> [args...] → runs the fixture's install.sh with an isolated HOME
run() {
  local root="$1"; shift
  env -u XDG_CONFIG_HOME -u XDG_STATE_HOME -u SKILLS_SCOPE_FILE \
    HOME="$root/home" CLAUDE_CONFIG_DIR="$root/home/.claude" bash "$root/repo/install.sh" "$@"
}

# new_project <root> <name> → git-like project dir under root/home/proj
new_project() { mkdir -p "$1/home/proj/$2/.git/info"; }

# scope <root> <lines...> → writes the fixture's scope.conf
scope() {
  local root="$1"; shift
  mkdir -p "$root/home/.config/skills"
  printf '%s\n' "$@" > "$root/home/.config/skills/scope.conf"
}

check() {
  if [ "$2" -eq 0 ]; then echo "PASS  $1"; else echo "FAIL  $1"; fails=$((fails + 1)); fi
}

# 1. fresh install links every skill
r="$(new_fixture code/a writing/b)"
run "$r" >/dev/null
[ "$(readlink "$r/home/.claude/skills/a")" = "$r/repo/code/a" ] \
  && [ "$(readlink "$r/home/.claude/skills/b")" = "$r/repo/writing/b" ]
check "fresh install links every skill" $?

# 2. re-run is a no-op
out="$(run "$r")"
grep -q '^ok  *a' <<<"$out" && ! grep -q '^linked' <<<"$out"
check "re-run is a no-op" $?

# 3. nested SKILL.md is not linked
r="$(new_fixture code/pkg code/pkg/sub)"
run "$r" >/dev/null
[ -L "$r/home/.claude/skills/pkg" ] && [ ! -e "$r/home/.claude/skills/sub" ]
check "nested SKILL.md not linked" $?

# 4. name collision aborts before writing
r="$(new_fixture code/x writing/x)"
run "$r" >/dev/null 2>"$r/err"; rc=$?
[ "$rc" -eq 1 ] && [ ! -e "$r/home/.claude/skills" ] && grep -q 'name collision' "$r/err"
check "name collision exits 1 and creates nothing" $?

# 5. foreign existing dir is skipped, not overwritten
r="$(new_fixture code/a)"
mkdir -p "$r/home/.claude/skills/a"; echo keep > "$r/home/.claude/skills/a/file"
out="$(run "$r")"
[ ! -L "$r/home/.claude/skills/a" ] && [ -f "$r/home/.claude/skills/a/file" ] && grep -q '^skip  *a' <<<"$out"
check "foreign dir skipped" $?

# 6. --prune removes dangling repo links, keeps foreign dangling links
r="$(new_fixture code/a)"
mkdir -p "$r/home/.claude/skills"
ln -s "$r/repo/code/gone" "$r/home/.claude/skills/gone"
ln -s "/nonexistent/elsewhere" "$r/home/.claude/skills/foreign"
run "$r" --prune >/dev/null
[ ! -L "$r/home/.claude/skills/gone" ] && [ -L "$r/home/.claude/skills/foreign" ] && [ -L "$r/home/.claude/skills/a" ]
check "--prune removes only dangling repo links" $?

# 7. stale link to a moved skill is relinked on a plain run
r="$(new_fixture code/a)"
mkdir -p "$r/home/.claude/skills"
ln -s "$r/repo/old-category/a" "$r/home/.claude/skills/a"
run "$r" >/dev/null
[ "$(readlink "$r/home/.claude/skills/a")" = "$r/repo/code/a" ]
check "stale link relinked" $?

# 8. --uninstall removes only our links
r="$(new_fixture code/a)"
run "$r" >/dev/null
ln -s /tmp "$r/home/.claude/skills/other"
run "$r" --uninstall >/dev/null
[ ! -e "$r/home/.claude/skills/a" ] && [ ! -L "$r/home/.claude/skills/a" ] && [ -L "$r/home/.claude/skills/other" ]
check "--uninstall removes only our links" $?

# 9. --target links into the extra dir and warns for ~/.agents/skills
r="$(new_fixture code/a)"
run "$r" --target "$r/home/.agents/skills" >/dev/null 2>"$r/err"
[ -L "$r/home/.claude/skills/a" ] && [ -L "$r/home/.agents/skills/a" ] && grep -q 'duplicates' "$r/err"
check "--target links extra dir and warns" $?

# 10. names with spaces
r="$(new_fixture "code/my skill")"
run "$r" >/dev/null
[ "$(readlink "$r/home/.claude/skills/my skill")" = "$r/repo/code/my skill" ]
check "names with spaces" $?

# 11. default target without CLAUDE_CONFIG_DIR
r="$(new_fixture code/a)"
env -u CLAUDE_CONFIG_DIR HOME="$r/home" bash "$r/repo/install.sh" >/dev/null
[ -L "$r/home/.claude/skills/a" ]
check "default target without CLAUDE_CONFIG_DIR" $?

# 12. --target without value
r="$(new_fixture code/a)"
run "$r" --target >/dev/null 2>&1; rc=$?
[ "$rc" -ne 0 ] && [ ! -e "$r/home/.claude/skills" ]
check "--target without value" $?

# 13. no skills found
r="$(new_fixture)"
run "$r" >/dev/null 2>&1; rc=$?
[ "$rc" -eq 1 ]
check "no skills exits 1" $?

# 14. dot-directories (e.g. a git worktree checked out under .worktrees/) are
# excluded from discovery, not treated as a name collision
r="$(new_fixture code/a .worktrees/feat/code/a)"
run "$r" >/dev/null; rc=$?
[ "$rc" -eq 0 ] && [ "$(readlink "$r/home/.claude/skills/a")" = "$r/repo/code/a" ]
check "dot-directories excluded from discovery" $?

# 15. scoped repo skill: not global, linked into matched git repos only, excluded
r="$(new_fixture code/a code/b)"
new_project "$r" web1; new_project "$r" web2; mkdir -p "$r/home/proj/notgit"
scope "$r" "# comment" "b ~/proj/*"
run "$r" >/dev/null 2>&1
[ -L "$r/home/.claude/skills/a" ] && [ ! -e "$r/home/.claude/skills/b" ] \
  && [ "$(readlink "$r/home/proj/web1/.claude/skills/b")" = "$r/repo/code/b" ] \
  && [ -L "$r/home/proj/web2/.claude/skills/b" ] && [ ! -e "$r/home/proj/notgit/.claude" ] \
  && grep -qxF "/.claude/skills/b" "$r/home/proj/web1/.git/info/exclude"
check "scoped repo skill linked per project, not global" $?

# 16. scoping an already-global skill removes its global link; re-run is idempotent
r="$(new_fixture code/b)"
new_project "$r" web1
run "$r" >/dev/null
scope "$r" "b ~/proj/web1"
run "$r" >/dev/null; out="$(run "$r")"
[ ! -e "$r/home/.claude/skills/b" ] && grep -q '^ok .*web1' <<<"$out" \
  && [ "$(grep -c 'skills/b' "$r/home/proj/web1/.git/info/exclude")" -eq 1 ]
check "scoping removes global link, idempotent" $?

# 17. external skill by path; dropping the scope removes the project link
r="$(new_fixture code/a)"
new_project "$r" web1
mkdir -p "$r/home/ext/x"; printf -- '---\nname: x\n---\n' > "$r/home/ext/x/SKILL.md"
mkdir -p "$r/home/.claude/skills"; ln -s ../../ext/x "$r/home/.claude/skills/x"
scope "$r" "~/ext/x ~/proj/web1"
run "$r" >/dev/null
step1=0; [ ! -e "$r/home/.claude/skills/x" ] && [ -L "$r/home/proj/web1/.claude/skills/x" ] || step1=1
scope "$r" ""
run "$r" >/dev/null
[ "$step1" -eq 0 ] && [ ! -e "$r/home/proj/web1/.claude/skills/x" ]
check "external scoped skill, stale scope link removed" $?

# 18. unknown skill in scope aborts; foreign file at dest is kept
r="$(new_fixture code/a)"
scope "$r" "nope ~/proj/*"
run "$r" >/dev/null 2>"$r/err"; rc=$?
step1=0; [ "$rc" -eq 1 ] && grep -q "no skill 'nope'" "$r/err" || step1=1
new_project "$r" web1; mkdir -p "$r/home/proj/web1/.claude/skills/a"
scope "$r" "a ~/proj/web1"
out="$(run "$r" 2>&1)"
[ "$step1" -eq 0 ] && [ ! -L "$r/home/proj/web1/.claude/skills/a" ] && grep -q '^skip .*web1' <<<"$out"
check "unknown scoped skill aborts, foreign dest kept" $?

# 20. @groups expand to their dirs; undefined group aborts
r="$(new_fixture code/a code/b)"
new_project "$r" web1; new_project "$r" web2
scope "$r" "@front ~/proj/web1 ~/proj/web2" "a @front" "b @front"
run "$r" >/dev/null
step1=0; [ -L "$r/home/proj/web1/.claude/skills/a" ] && [ -L "$r/home/proj/web2/.claude/skills/b" ] || step1=1
scope "$r" "a @nope"
run "$r" >/dev/null 2>"$r/err"; rc=$?
[ "$step1" -eq 0 ] && [ "$rc" -eq 1 ] && grep -q 'undefined group @nope' "$r/err"
check "@groups expand, undefined group aborts" $?

# 19. --uninstall also removes scoped links
r="$(new_fixture code/a)"
new_project "$r" web1; scope "$r" "a ~/proj/web1"
run "$r" >/dev/null; run "$r" --uninstall >/dev/null
[ ! -L "$r/home/proj/web1/.claude/skills/a" ]
check "--uninstall removes scoped links" $?

echo
[ "$fails" -eq 0 ] && echo "all passed" || { echo "$fails failed"; exit 1; }
