# Dados do lançamento do Forever (issue #690)

Parte do checklist do lançamento (danielcosta42/guildos-web#93). O addon trocava dados do beta pelos do jogo ao vivo
(`wowf` 1.60.1.71542 no wago.tools).

## O que muda

- **Catálogo de profissões:** `Data/ProfCatalogForever.lua` regerado (`python tools/prof_catalog.py 1.60.1.71542`):
  2.497 receitas, 8 novas, 27 com nível novo. Duas estações novas, "Sacred Moonstone" e "the Jaedenar Corrupt
  Moonwell", com o nome do próprio jogo em cada idioma (`SpellFocusObject`); o italiano, que o jogo não traduz, à mão.
  `Lite/Locales` regerado.
- **Mapas das raides:** a tabela `Map` do cliente tem The Barrow Deeps (3052) e Hyjal Summit (2981). Entram em
  `RaidTracker.FOREVER_RAID_KEYS` (chaves do site `barrow-deeps` e `forever-hyjal`) e em `RaidTools.FOREVER_INSTANCES`
  (tamanho, alvos de tanque/cura do tamanho e os chefes como o site os nomeia). Uma noite nessas raides passa a levar a
  chave e casa com a raide planejada; o 534 continua sendo só o Hyjal do TBC, e só no Anniversary.

## Testes

`tools/forever-raid-keys.lua`, `tools/site-night.lua`, `tools/raid-tools.lua`, `tools/locales.lua`,
`tools/lite-locales.lua`; todos os `tools/*.lua` passam.
