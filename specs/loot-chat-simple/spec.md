# Chat do master loot: só o item e a contagem (#638)

Parte 3 do redesenho do master loot (#633 popup ao vivo, #635 tabela em 3 passos).

## Problema
Durante uma rolagem o chat da raide recebia muitas linhas: regra, prioridade, SR, cada resposta, lance, rolagens,
vencedor e +1. Ninguém lia, e o popup do GuildOS já mostra tudo isso ao vivo (#633).

## Decisão (Daniel, 16/12/2026)
- O chat da raide recebe só o item (`Roll: [item]`, raid warning) e a contagem final em /rw: `5`, `3`, `2`, `1`.
- Empate restrito: `Roll: [item] - only A, B`, sem dizer prio nem wishlist (quem não tem addon precisa saber se pode rolar).
- WoW Forever (#640, Daniel: os alertas funcionam lá): a contagem sai igual em todo cliente. Só fica desligada se o
  `/guildos probe chat` medir, neste mesmo build, que a linha de timer foi descartada.
- Prioridade, wishlist, SR, exceção, item não lido, respostas recusadas ou convertidas, lances, `[Rolls]`, `[Council]`
  (abertura e resultado), `[WINNER]`, `+1` e `No roll received` viram linhas só do master looter (`LootMaster:MLNote`).
- Continuam no chat, sempre depois de um clique do ML: entregue, cobrança de DKP, desfazer, cancelar, desencantar/banco.

## Aceite
- Uma rolagem normal envia exatamente `Roll: [item]` em RAID_WARNING, depois `5`, `3`, `2`, `1`.
- Nenhuma linha de vencedor, rolagem, prio ou SR chega a RAID ou RAID_WARNING durante ou no fim da rolagem.
- Forever: contagem agendada como nos outros clientes, salvo probe do mesmo build que viu a linha cair.
- Testes: tools/loot-click.lua (contagem e Forever), loot-contract, loot-cores, loot-council, loot-exceptions,
  loot-responses, loot-rare, site-night (prioridades e ficha ocultas).
