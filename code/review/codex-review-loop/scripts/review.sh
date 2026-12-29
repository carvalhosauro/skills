#!/usr/bin/env bash
# Uso: review.sh start | next
# Saida: 0 aprovado, 10 ha P0/P1, 3 limite de rodadas, outro = falha.
set -euo pipefail

MAX_ROUNDS="${CODEX_LOOP_MAX:-3}"
MODEL="${CODEX_LOOP_MODEL:-gpt-6.3-astra}"
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
root="$(git rev-parse --show-toplevel)"
cd "$root"
state="$root/.codex-loop"

die() { echo "ERRO: $*" >&2; exit 1; }
for c in codex jq git; do command -v "$c" >/dev/null || die "falta o comando $c"; done

# O estado fica fora do git sem alterar o .gitignore do projeto.
exclude="$(git rev-parse --git-path info/exclude)"
mkdir -p "$(dirname "$exclude")"
grep -qxF '/.codex-loop/' "$exclude" 2>/dev/null || echo '/.codex-loop/' >> "$exclude"

[ -z "$(git status --porcelain)" ] || die "ha mudancas sem commit; a revisao so ve commits"

case "${1:-}" in
  start)
    if [ -d "$state" ]; then
      rm -rf "$state.old"; mv "$state" "$state.old"
      grep -qxF '/.codex-loop.old/' "$exclude" || echo '/.codex-loop.old/' >> "$exclude"
    fi
    mkdir -p "$state"
    git rev-parse HEAD > "$state/base"
    echo 0 > "$state/round"
    echo "Ciclo iniciado em $(git rev-parse --short HEAD), limite de $MAX_ROUNDS rodadas."
    exit 0 ;;
  next) ;;
  *) die "uso: review.sh start | next" ;;
esac

[ -f "$state/base" ] || die "rode 'review.sh start' antes"
base="$(cat "$state/base")"
prev="$(cat "$state/round")"
[ "$prev" -lt "$MAX_ROUNDS" ] || { echo "Limite de $MAX_ROUNDS rodadas atingido."; exit 3; }
[ "$(git rev-parse HEAD)" != "$base" ] || die "nenhum commit novo desde o inicio do ciclo"
round=$((prev + 1))

# Copia descartavel: o Codex compila e testa nela sem tocar na sua arvore.
# Arquivos ignorados (ex.: target/) sobrevivem entre rodadas como cache.
wt="${XDG_CACHE_HOME:-$HOME/.cache}/codex-loop/$(basename "$root")-$(printf %s "$root" | cksum | cut -d' ' -f1)"
if [ ! -e "$wt/.git" ]; then
  mkdir -p "$(dirname "$wt")"
  git worktree prune
  git worktree add --detach "$wt" HEAD >/dev/null 2>&1 || die "nao criei a worktree em $wt"
fi
git -C "$wt" reset --hard -q
git -C "$wt" clean -fdq
git -C "$wt" checkout -q --detach "$(git rev-parse HEAD)"

prompt="$state/prompt-$round.md"
out="$state/review-$round.json"
{
  cat <<TXT
Voce e o revisor. Nao corrija o codigo: aponte problemas com evidencia.
Revise as mudancas de $base ate HEAD (git diff $base..HEAD) e o codigo afetado.
Esta e uma copia descartavel: pode compilar, rodar testes e criar arquivos
temporarios para reproduzir defeitos.

Severidade:
- P0: perda de dados, falha de seguranca, crash ou resultado errado no uso normal.
- P1: defeito reproduzivel que precisa ser corrigido antes de seguir.
- P2: melhoria, estilo ou risco teorico. Nao bloqueia.

So use P0 ou P1 com reproducao ou caminho de codigo concreto.
Em evidence, diga como reproduzir. Em acceptance, diga que teste prova a correcao.
Lista vazia e um resultado valido. Nao invente achados.
TXT
  if [ "$prev" -gt 0 ]; then
    echo
    echo "Rodada $round. Verifique se os achados anteriores foram resolvidos e se as"
    echo "correcoes criaram regressao. Mantenha o ID dos que continuam abertos."
    echo "Avalie as contestacoes pela evidencia e retire o achado se elas procedem."
    echo; echo "## Revisao anterior"; cat "$state/review-$prev.json"
    echo; echo "## Respostas do implementador"
    cat "$state/respostas.md" 2>/dev/null || echo "(nenhuma)"
  fi
} > "$prompt"

echo "Rodada $round de $MAX_ROUNDS: Codex ($MODEL) revisando ${base:0:8}..$(git rev-parse --short HEAD)"
rm -f "$out"
codex exec -m "$MODEL" -C "$wt" --sandbox workspace-write \
  --output-schema "$here/schema.json" -o "$out" - \
  < "$prompt" > /dev/null 2> "$state/codex-$round.log" \
  || { tail -n 20 "$state/codex-$round.log" >&2; die "codex exec falhou"; }

# Saida ausente ou invalida nunca conta como aprovacao.
jq -e '(.findings | type == "array") and all(.findings[]; .severity | IN("P0","P1","P2"))' \
  "$out" >/dev/null 2>&1 || die "resposta invalida do Codex em $out"

echo "$round" > "$state/round"
rm -f "$state/respostas.md"

jq -r '.summary, (.findings[] | "- [\(.severity)] \(.id) \(.title) (\(.location))")' "$out"
echo "Detalhes: $out"
blocking="$(jq '[.findings[] | select(.severity != "P2")] | length' "$out")"
if [ "$blocking" -gt 0 ]; then echo "BLOQUEADO: $blocking achado(s) P0/P1."; exit 10; fi
echo "APROVADO: nenhum P0/P1."
