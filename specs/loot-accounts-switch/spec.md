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
