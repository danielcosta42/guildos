# Chat do master loot: só o item e a contagem (#638)

Parte 3 do redesenho do master loot (#633 popup ao vivo, #635 tabela em 3 passos).

## Problema
Durante uma rolagem o chat da raide recebia muitas linhas: regra, prioridade, SR, cada resposta, lance, rolagens,
vencedor e +1. Ninguém lia, e o popup do GuildOS já mostra tudo isso ao vivo (#633).

## Decisão (Daniel, 16/12/2026)
- O chat da raide recebe só o item (`Roll: [item]`, raid warning) e a contagem final em /rw: `5`, `3`, `2`, `1`.
- Empate restrito: `Roll: [item] - only A, B`, sem dizer prio nem wishlist (quem não tem addon precisa saber se pode rolar).
- WoW Forever: a contagem segue o caminho de hoje (`ScheduleCountdownWarnings`), que lá não agenda nada porque o jogo
  descarta linha de timer (#61); a barra do popup mostra o tempo. A linha do item sai do clique e funciona.
- Prioridade, wishlist, SR, exceção, item não lido, respostas recusadas ou convertidas, lances, `[Rolls]`, `[Council]`
  (abertura e resultado), `[WINNER]`, `+1` e `No roll received` viram linhas só do master looter (`LootMaster:MLNote`).
- Continuam no chat, sempre depois de um clique do ML: entregue, cobrança de DKP, desfazer, cancelar, desencantar/banco.

## Aceite
- Uma rolagem normal envia exatamente `Roll: [item]` em RAID_WARNING, depois `5`, `3`, `2`, `1`.
- Nenhuma linha de vencedor, rolagem, prio ou SR chega a RAID ou RAID_WARNING durante ou no fim da rolagem.
- Forever: nenhuma contagem agendada (como hoje).
- Testes: tools/loot-click.lua (contagem e Forever), loot-contract, loot-cores, loot-council, loot-exceptions,
  loot-responses, loot-rare, site-night (prioridades e ficha ocultas).
