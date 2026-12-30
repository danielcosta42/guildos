# EPGP para oficiais: pontos pela lista da raide e "Award to…" (issue #738)

Pedido de dean8888 (Immortal Outlaws, Forever, raide de 40), Discord suggestions/1585293744427761806. Daniel
decidiu em 29/12 que EPGP e registro de loot confiáveis vêm antes das outras ideias.

## Por quê
- Dar 50 EP a quem chegou na hora exigia digitar 40 nomes: "Award Raid" só dá o valor do chefe.
- Entregar um item sem rolagem com MS, OS ou desencantar não existia na tabela de loot: o "Give" direto só aparece
  para quem está numa lista e não registra a resposta, então não respeita "OS = 0 GP".

## 1. Pontos pela lista da raide
Loot › Accounts › "Pick from the raid..." (só oficial) abre a janela "Points from the raid", no pool do core
mostrado na aba:
- **O quê**: Add EP, Take back EP, Add GP, Take back GP. Em DKP: Award points, Charge points.
- **Quanto e por quê**: um motivo com nome da guilda (traz o valor dele, que pode ser mudado) ou um digitado. Sem
  motivo não aplica.
- **Quem**: uma caixa por jogador. "Everyone in the raid", "Here at the start" (primeira leitura da raide neste
  cliente, inclusive quem já saiu, marcado "left the raid") e "Nobody". Abre sem ninguém escolhido.
- **Prévia**: ao lado de cada escolhido, quanto tem e quanto terá, com o limite que segurou (teto, teto semanal,
  mínimo). O botão diz a ação, o valor e para quantos.
- Depois de aplicar o valor some do campo: um segundo clique não repete.

`Points:PlanMany(spec)` calcula sem mover nada; `Points:AdjustMany(spec)` faz o que ele diz e publica tudo num
`delta` só. As entradas têm as formas que os clientes já leem (`award`, `reason`, `spend`, `correct`): cliente antigo
entende. Take back para no zero de EP e no GP base, como `Points:Correct`.

## 2. "Award to…" na tabela de loot
Botão ao lado de More (e sempre dentro de More), e clique direito num item da lista. Só o master looter.
- Painel por cima do lado direito, como o "Change who got it": quem recebe, e como: cada resposta da regra (Main
  spec, Off spec...) ou Disenchant. Disenchant já traz o desencantador do core; trocar vale só para este item.
- Mostra quanto a pessoa paga antes do clique, pela regra em vigor (OS a 0 GP diz que é de graça). Numa regra em que o
  vencedor paga o lance, o loot master digita os pontos.
- `LootMaster:AwardByHand(item, name, answer, price)` usa o mesmo caminho do Give (`AwardLoot`): confirmação do slot,
  troca, histórico, cobrança, contadores, fila, undo e troca de dono. A escolha do loot master não passa pelos filtros
  da regra (presença baixa não vira OS). O registro diz que quem decidiu foi o loot master.
- Com uma rolagem aberta fica desligado e diz por quê. Se o jogo recusa a entrega, a rolagem volta como estava.
- Histórico de loot: ao passar o mouse, a resposta e os pontos cobrados, no cliente que entregou.

## 3. "Roll again" (issue #737)
Pedido de dean8888: depois que a rolagem termina, o item não rolava de novo sem passar por More › Cancel roll.
- Rolagem encerrada e item não entregue, com candidatos: botão secundário "Roll again" ao lado de More, antes de
  "Award to…"; na mesa estreita fica só dentro de More (onde está sempre).
- Encerrada sem ninguém para receber: "Roll again" é o botão principal, com o tempo da rolagem para escolher (antes,
  um "Give" desligado).
- Recomeça do zero, com nova sessão: as respostas anteriores não contam, e a dica do botão diz isso. Havendo quem
  pediu, pergunta antes ("Roll X again? The answers so far (4) are dropped."); sem ninguém, um clique basta. O botão ignora
  cliques por 0,6 s depois de aparecer sozinho, como os outros da mesa.
- Com a rolagem aberta ou o conselho votando não aparece.

## Limites
- Master looter que não é oficial: os oficiais cobram os pontos (WONPAY) como hoje. O +1 de uma entrega sem rolagem
  não chega a eles, porque o WON exige uma rolagem ouvida.
- Item já entregue fora do GuildOS: continua sem registro por aqui.

## Fora do escopo
Lembrete e trava do decay semanal, pesos por slot e GP no botão Give (mesma conversa, sem issue ainda). 

## Testes
`tools/points-many.lua`, `tools/loot-by-hand.lua`, `tools/loot-window.lua`, `tools/locales.lua`.

## ui-ux-pro-max
`confirmation-dialogs` (a prévia e o botão dizem tudo antes), `disabled-states` com o motivo, `color-not-only`,
`touch-target` 24+, fonte 11+, `progressive-disclosure`.
