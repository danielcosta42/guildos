# Entregar por trade o que foi rolado depois (issue #768)

Pedido do Daniel (30/12): no Master Looter, quem pega os itens e rola depois deve ter ajuda no trade de cada item.

## O que já existia

Alt+clique num item da bolsa abre a rolagem; "Give to X · trade" registra a entrega e põe o item numa fila
(`pendingTrades`). Ao abrir o trade o addon tentava colocar o item. Faltava: ver a fila, não perdê-la no `/reload`,
achar o item certo, saber se o trade foi mesmo concluído e quanto tempo resta.

## O que o jogo permite

Conferido no código da interface (Gethe/wow-ui-source: forever 1.60.1.71619, classic_anniversary 2.5.6.71321).

| Passo | Quem pode |
|---|---|
| Abrir o trade (`InitiateTrade`) | addon, com o ganhador a cerca de 11 m |
| Colocar o item (`PickupContainerItem`, `ClickTradeButton`) | addon, até 6 por trade |
| Aceitar (`AcceptTrade`) | só o clique do jogador |
| Tempo que resta | linha `TradeTimeRemaining` do tooltip do item |
| Distância (`CheckInteractDistance`) | addon, fora de combate |

## Comportamento

- **Janela "Items to hand over"**: aparece quando uma entrega fica para trade; volta por `/gos lm` (quando a tabela de
  loot não tem nada a dar), pelo link no chat e por More na tabela. Uma linha por item, os do mesmo ganhador juntos:
  ícone, nome, ganhador na cor da classe, tempo que resta (vermelho nos últimos 15 min) e um botão:
  - perto, ou distância desconhecida: **Trade** abre o trade;
  - longe: **Call them** manda um whisper pedindo para vir (20 s até poder chamar de novo);
  - trade aberto com ele: o item já está dentro ("In the trade"), senão **Put in trade**;
  - item fora da bolsa, ou com o prazo de trade acabado: a linha diz e o botão fica desligado.
  - **Remove** pergunta e tira da lista o que foi entregue de outro jeito.
- **Ordem**: o ganhador do trade aberto, depois quem tem o item com menos prazo; sem prazo ou fora da bolsa por último.
  Os itens de um ganhador ficam juntos.
- **Linha do topo** com trade aberto: com quem é e quantos itens dele faltam; "press Trade" só com todos dentro.
- **Trade aberto por qualquer um dos dois**: os itens daquele ganhador entram sozinhos. Mais de 6: avisa para abrir outro.
- **Give na tabela**: ganhador perto, fora de combate e sem trade aberto: o trade abre na hora.
- **Item certo**: id, sufixo e nome do link. Entre cópias iguais: a que tem prazo correndo, depois a não vinculada; a que
  o jogo já não deixa trocar fica por último.
- **Pessoa certa**: nome inteiro; no Forever o primeiro nome só serve quando ninguém mais no grupo o tem. Nome que o jogo
  esconde: nada entra sozinho, o botão da linha coloca.
- **Concluído** só quando o jogo diz "Trade complete.", com o item dentro. Cancelado: continua na lista.
- **Trade cancelado** em qualquer ponto (distância, janela fechada, combate, o outro lado): nada fica no cursor, nenhum
  trade é dado como aberto e o próximo funciona sem `/reload`. Item que o jogo ainda segura: a linha diz, e o trade
  reaberto tenta de novo uma vez, 2 s depois.
- **Outro addon de loot no mesmo trade** (#792): a cópia que ele está pondo conta; a nossa não entra por cima nem em dobro.
- Avisa quando um item da lista entra no trade de outra pessoa, e quando faltam 15 min para o prazo (uma vez).
- A lista fica salva por personagem por 24 h. No login, uma linha no chat, nunca uma janela.
- Desfazer ou trocar o ganhador atualiza a lista e avisa se o item ainda está no trade aberto.

## Fora

- Aceitar o trade pelo jogador, e entregar a quem não estava no boss: o jogo não deixa.
- Lista do que está na bolsa e ainda não foi rolado.

## Testes

`tools/loot-handover.lua`; `tools/loot-move.lua`, `loot-undo.lua`, `loot-by-hand.lua`, `compat-core.lua`,
`secret-values.lua` carregam o módulo novo.
