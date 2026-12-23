# A mesa do master looter: cores calmas, tempo da rolagem e menos cliques (issue #722)

## Por quê
Daniel, 23/12: "algumas pessoas acharam ela meio feia (a combinação de cores principalmente), passa uma rodada com
carinho nela pra deixar ainda mais prática pra esse trabalho tão chato". E: escolher o tempo da rolagem foi uma das
reclamações da guilda dele. A mesa continua a de specs/loot-table-steps (três passos, um botão principal por passo).

## Cores: cada uma com um papel
| Cor | Papel | Onde |
|---|---|---|
| carmim | o botão a clicar agora | Start roll, End roll now, Give |
| dourado suave (`gold2`) | selecionado, agora | item e candidato escolhidos, passo atual, relógio, barra |
| verde (`ok`) | entregue | item entregue, a linha "✓ item → jogador" |
| vermelho (`danger`) | tempo acabando, erro | relógio e barra nos últimos 5 s, avisos |
| cor da qualidade | só o nome e a moldura do item | clareada até 5:1 no fundo escuro |
| cor da classe | só o nome do jogador, com o ícone da classe | clareada até 5:1 |

Cabeçalhos em `label`, sem o amarelo do jogo. A resposta não tem cor própria: a ordem da lista já diz quem está na
frente. Nada de amarelo, verde ou vermelho puros.

## O que muda
- **Item escolhido:** ícone de 40, nome em 15, linha do que é (o tooltip do jogo ao passar o mouse).
- **Lista de itens:** ícone, nome em 13, estado em 11; o entregue fica apagado com ✓.
- **Candidatos:** linha de 28, ícone da classe, número em negrito à direita, o escolhido com faixa dourada.
- **Passos** no cabeçalho da janela, no lugar do relógio.
- **Relógio** grande ao lado do item, "7 of 40 answered" embaixo e uma barra que esvazia.
- **Tempo da rolagem:** 10, 15, 20, 30, 45 e 60 s (mais o da regra, se for outro) num clique. Vale para os próximos
  itens da noite (12 h, por core, só neste cliente, sobrevive a /reload). O padrão é o da regra; escolher o padrão de
  novo desfaz a escolha.
- **+10 s** durante a rolagem: o relógio, a contagem no /rw e o popup de cada raider.
- **Depois de Give**, o próximo item sem dono já vem escolhido; a linha "✓ item → jogador" fica com o Undo por 10 s, e
  o Undo volta ao item desfeito.
- O botão More acompanha a largura do botão principal (um nome comprido em "Give to" passava por cima dele).

- **Clique que chega tarde:** quando o botão principal muda sozinho (o tempo acabou, veio o próximo item, mudou quem
  leva), ele ignora cliques por 0,6 s. Escolher item ou jogador na lista não tem espera.
- O contraste da linha escolhida é medido sobre a faixa dourada, não sobre o fundo da janela.

## Mensagem
`TIME|sid|segundos`, no RAID, do master looter: quanto falta da rolagem `sid`. Só vale para a rolagem que o popup está
respondendo, do master looter dela, de 1 a 300. Um cliente de antes ignora: o popup dele fecha no tempo antigo e o
/roll continua valendo até o fim.

## Não muda
A regra, a ordem, quem ganha, as linhas do chat (só o item e 5-3-2-1), a troca de dono (#681) e o conselho.

## Testes
`tools/loot-window.lua`, `tools/loot-responses.lua`, `tools/locales.lua`, `tools/lite-*.lua`.

## ui-ux-pro-max
`primary-action`, `color-semantic`, `color-not-only` (✓, número e texto junto de cada cor), `contrast-4.5`,
`undo-support`, `progressive-disclosure`, `layout-shift-avoid` (barra e relógio têm lugar reservado). Mínimos do addon:
fonte 11+, alvo 24+.
