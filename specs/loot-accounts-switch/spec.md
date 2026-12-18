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
