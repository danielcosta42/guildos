# Aba Accounts com os pontos desligados (#650)

## Problema
Relato no Discord (WoW: Forever, 2.16.14): o core usa EPGP no site, a regra no jogo mostra EPGP, mas a janela Loot
só tem Rule / Lists / History. A aba Accounts não aparece, nem depois de /reload.

## Causa
- A aba Accounts e a entrada Loot › Accounts do Salão só existem com `GuildOS.Points`.
- O módulo Points segue o switch "DKP" de Configurações › Módulos (`drop = true`): desligado no login, some na sessão.
- A condição do switch (`LootSystemShowsDKP`) exigia `GuildOS.Points`. Com o módulo largado, o switch sumia de
  Configurações › Módulos e não havia como religar.
- O rótulo "DKP" engana quem joga EPGP.

## Decisão
- `GuildOS:LootSystemNeedsPoints()`: a regra em vigor usa pontos, uma fila ou uma conta bônus.
- `GuildOS:PointsSwitchedOff()`: o módulo foi largado no login pelo switch.
- O switch aparece quando a regra precisa dos pontos, com o módulo carregado ou largado.
- Largado e a regra precisando: a aba Accounts fica, com o estado vazio padrão (#597) dizendo que os pontos estão
  desligados neste personagem e o botão "Turn on and reload" (liga o switch e recarrega).
- Rótulo do switch: "Points (DKP / EPGP)".

## Aceite
- Pontos desligados + EPGP: o switch aparece; Accounts aparece com o aviso; o botão liga e recarrega.
- Pontos desligados + /roll: nem switch nem aba.
- Pontos ligados: nada muda.
- Testes: tools/loot-window.lua (bloco #650), tools/locales.lua, todos os tools/*.lua.

## EPGP do site lido como DKP; PR na tabela (#661)

### Problema
Depois do #650 a aba Accounts aparece, mas o cabeçalho diz DKP (e a lista Balance / Earned / Spent) enquanto a regra
e a Loot Table dizem EPGP. Na tabela do ML não aparece o PR de cada candidato.

### Causa
- O modo dos pontos só virava EPGP quando um oficial escolhia EPGP no jogo (`SetLootSystem`). EPGP vindo da regra do
  site (#613), da regra da noite, da regra de um core ou da escolha publicada por outro oficial deixava o pool em DKP.
- O modelo EPGP do site ordena por `ratio` (EP / GP). `LootMaster:WhyHere` não tinha o caso `ratio`: a coluna Why
  ficava vazia. A ordem em si já lia EP/GP certo: resposta, depois a razão, depois o roll (razões iguais, como dois
  raiders ainda sem EP, caem no roll).

### Decisão
- `Points:GetMode` lê EPGP sempre que o sistema de loot em vigor para aquele pool é EPGP; nada é gravado.
- `Points:SavedMode` é o modo salvo, o que `SetLootSystem` move.
- Coluna Why: "PR 2.00" para a razão EP/GP; outra razão aparece pelas contas ("DKP/EP 4.00").

### Aceite
- Sistema EPGP com o pool salvo em DKP: Accounts diz EPGP, a lista lê EP / GP / PR, um prêmio entra como EP.
- Tabela do ML com o modelo EPGP do site: cada candidato mostra o PR.
- Testes: tools/loot-points.lua, tools/loot-window.lua, tools/points-correct.lua e todos os tools/*.lua.

## Os números da regra do site valem nos pontos (#672)

### Problema
Relato no Discord (Immortal Outlaws, WoW: Forever, 2.17.0-beta.41): o core usa a regra EPGP do site com 100 EP por
chefe e GP base 100. No jogo, Accounts dá 25 EP por chefe e GP base 0; numa Hyjal só 4 de 7 chefes deram EP; os itens de
MS não cobraram GP; e a importação em Loot › Accounts no site diz DKP.

### Causa
- As contas de saldo da regra (`ep`/`dkp` com `earn`, `gp` com `start`) nunca chegavam ao pool: o EP por chefe vinha de
  `config.bossAward` (e só com `autoAward` ligado), o fim da raide de `raidEndAwards`, e o PR de `config.baseGP`. A
  ordem do ML já lia o GP base da regra (`held`), então a tabela e a aba Accounts discordavam.
- O EP por chefe só sai do cliente do líder da raide, que precisa ser oficial com o GuildOS: um chefe morto com outro
  líder não dá nada (fica igual; a resposta ao jogador diz isso).
- O export do companion mandava o modo salvo do pool (`dkp`), não o modo em vigor (`GetMode`, #661).
- Preço "tabela" lê o custo de item do pool (`itemCost`, padrão 0): sem preço, o item sai de graça. Decisão do preço
  padrão: Daniel escolheu (card, 19/12) um preço padrão por slot.

### Decisão
- `Points:RuleFigures(rule)`: lê da regra os números dos pontos. Uma conta `dkp`/`ep` de saldo define bossAward,
  raidAward, onTimeAward, lateAward, stayedAward e leftEarlyAward (o que a regra não ganha é 0); a conta `gp` define o
  `baseGP`. As regras prontas do jogo (`FromLegacy`) não declaram essas contas: o pool segue como antes.
- `Points:Setting(key)` / `Points:BaseGP()`: o número da regra em vigor sobre o pool, senão o do pool.
- Chefe morto: com a regra dizendo quanto vale, o líder (oficial) dá o EP mesmo com o auto-award desligado. Fim da
  raide: idem, só quando a regra define o EP.
- Aba Accounts: esses campos mostram o número da regra, desligados, com "Set by the loot rule on guildos.me"; o resumo e
  o botão Award Raid usam o mesmo número.
- EPGP sem preço definido: peitoral 100 (`Points.DEFAULT_CHEST_GP`), os outros slots a parte deles (anel 50, arma de
  duas mãos 200); o preço próprio da guilda vem antes. O ML vê o preço ao abrir o roll (nota só para ele, o chat segue
  só com o item, #638); a linha da raide diz "[EPGP] X +N GP".
- Export: `mode` = `Points:GetMode(core)`. O site também lê o modo pela regra em vigor (guildos-web #1620).

### Aceite
- Regra EPGP do site em vigor, pool com 25 / 0 / auto-award desligado: um chefe dá 100 EP; GP = gasto + 100.
- Sem essa regra, tudo como antes.
- Testes: tools/loot-points.lua (bloco #672), tools/loot-contract.lua, tools/locales.lua e todos os tools/*.lua.

## #724 — "A config de EPGP sumiu" (dean8888, Forever, 2.17.0)

### Relato
A aba Accounts mostra EPGP, mas a configuração de EPGP dele sumiu uma vez. Não sabe o gatilho (update do addon, sync
do site, ou regra da guilda vs regra do core). Pergunta se a config por core deve sobreviver a update e sync.

### O que o código faz (verificado)
- Cada core tem o próprio pool (`db.cores[nome].points`): modo, config e saldos. Ao nascer, o pool copia da guilda só
  as chaves que o core nunca definiu (#294).
- A aba Accounts abre no core da raide atual; fora da raide, ou numa raide que nenhum core reconhece, abre no pool da
  guilda (`DefaultLootScope`), com a config da guilda. A config do core continua no core (o seletor no topo troca).
- Com a regra EPGP do site em vigor, a aba diz EPGP (`GetMode`, #661) mesmo com o modo salvo do pool em DKP.
- Um core que o site passa para o pool do elenco (`pool = parent`, #352) lê a config do elenco; de volta a `own`,
  a dele reaparece.
- Sync de config: cada chave tem carimbo (`StampKey`); a mais nova vence. Um addon antigo (sem carimbo) só preenche
  chave que ninguém nunca definiu aqui.

### Decisão
- Sem causa de perda real provada: o update, o mesmo pacote do site, o rename do site, snapshots antigos e a troca de
  pool não apagam nada (teste novo `tools/points-config-keep.lua`).
- `/gos points info`: lista no chat cada pool (guilda e cores): modo salvo e em vigor, tag do site, contas, preços de
  item e as configs, com `*` no que um oficial definiu; diz em qual pool a aba Accounts abre e quando um core usa o
  pool do elenco. Não grava nada. Em inglês, como os outros diagnósticos. Serve ao suporte antes de qualquer reset.

- A linha de resumo da aba Accounts começa pelo pool aberto ("Guild pool" ou "<core> pool") e, quando o EPGP vem só
  da regra (modo salvo do pool é outro), diz "EPGP by the loot rule". Pedido do coordenador: a tela enganava qualquer
  oficial. Só texto na linha que já existe; o layout não muda.

### Aceite
- `tools/points-config-keep.lua` passa nos dois jogos; `tools/loot-rare.lua` cobre o resumo; todos os tools/*.lua passam.
