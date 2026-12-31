# Itens iguais numa rolagem só (issue #772)

Pedido do Daniel (31/12): no master looter podem cair duas peças de tier iguais; rolar uma vez e dar para os dois
maiores.

## Comportamento

- **Quantas**: as cópias iguais ainda não entregues. No corpo aberto, as dos slots; com o corpo fechado, as linhas da
  mesa; por Alt+clique na bolsa, as com prazo de trade ou não vinculadas, menos as que já esperam trade. Até 5.
- **Anúncio**: `Roll: 2x [item]` no /rw. O popup mostra "2x" e "2 of them: the first 2 win one each."
- **Quem ganha**: os N primeiros da ordem da regra (não só do número: main spec vem antes de off spec), um cada.
- **Mesa**: depois do primeiro Give, a segunda cópia e o próximo ganhador já vêm escolhidos, com as mesmas respostas.
  Dá para rolar de novo, dar à mão ou desencantar a que falta. Botão antes de rolar: "Start roll (2x)".
- **Menos gente que cópias**: a que sobra volta para a lista como um item qualquer.
- **Undo** de uma delas devolve a cópia e o ganhador à rolagem, enquanto a rolagem existir.
- **Pontos**: cada um paga o seu. Segundo preço: um passo acima do maior lance que não levou nada. Entrada: uma vez por
  pessoa. +1 só em vitória disputada: conta se alguém com a mesma resposta ficou sem.
- **Conselho**: continua um item por votação.
- **Prioridade direta** (modo só wishlist, um nome no topo): continua uma por vez, sem rolagem.

## Mensagens (RAID, do master looter)

`COPIES|sid|n` antes do ANNOUNCE; `WINNERS|sid|nome|nome` antes do STAND final. Versão antiga ignora as duas: o popup
pergunta igual e mostra só o primeiro ganhador.

## Testes

`tools/loot-copies.lua` (regra, pontos, bolsa, undo, mensagens) e `tools/loot-window.lua` (a mesa).
