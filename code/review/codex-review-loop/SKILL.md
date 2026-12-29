---
name: codex-review-loop
description: Implementa uma tarefa e roda o ciclo de revisão com o Codex até aprovar ou atingir o limite de rodadas. Use com /codex-review-loop seguido da tarefa.
argument-hint: "[tarefa]"
disable-model-invocation: true
allowed-tools: Bash(bash ${CLAUDE_SKILL_DIR}/scripts/review.sh *)
---

# Ciclo implementar, revisar, corrigir

Tarefa: $ARGUMENTS

Você implementa. O Codex só revisa, com o modelo `gpt-6.3-astra` (GPT-6.3 Astra),
fixado no script. Se o modelo falhar, não troque por outro: é falha de revisão.
Conduza o ciclo até o fim sem pedir a
próxima ordem ao usuário, exceto nos casos de parada abaixo.

## Passos

1. Com a árvore git limpa, rode `bash ${CLAUDE_SKILL_DIR}/scripts/review.sh start`.
   Se houver mudanças não commitadas que não são suas, pare e pergunte.
2. Implemente a tarefa, rode os testes do projeto e faça commit.
   Não faça push.
3. Rode `bash ${CLAUDE_SKILL_DIR}/scripts/review.sh next` em background
   (`run_in_background: true`), porque a revisão pode levar mais de 10 minutos.
   Espere terminar. Não edite código enquanto isso.
4. Aja conforme o código de saída:
   - `0`: aprovado. Vá para o relatório final.
   - `10`: há P0 ou P1. Continue no passo 5.
   - `3`: limite de rodadas. Pare e faça o relatório final.
   - outro: a revisão falhou. Isso NÃO é aprovação. Pare e mostre o erro.
5. Leia o JSON indicado na saída. Para cada achado, reproduza o problema antes
   de mexer. Depois:
   - procede: escreva um teste que falha, corrija, confirme que passa;
   - não procede: não mude o código e registre a evidência.
6. Escreva `.codex-loop/respostas.md`, uma linha por achado:
   `ID | corrigido, contestado ou adiado | commit ou evidência`.
   Faça commit do código e volte ao passo 3.

## Pare e pergunte ao usuário quando

- a correção mudar arquitetura, escopo ou uma decisão de design;
- o Codex insistir em um achado que você já contestou com evidência;
- a correção exigir enfraquecer ou apagar um teste.

## Relatório final

Curto: resultado, número de rodadas, o que foi corrigido, contestado e adiado,
P2 pendentes e o que o usuário precisa decidir ou testar com as próprias mãos.
