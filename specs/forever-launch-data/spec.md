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

## A 1.60.2 (issue #784)

O jogo desliga, para quem não aceita addon desatualizado, o addon cujo TOC não traz o número da versão dele. A 1.60.2
(16002) está no servidor de testes, sem data, e o retail já está na 12.1.7 (120107).

- `GuildOS.toc` e `GuildOSLite.toc`: `20506, 16001, 16002, 120107`. O 16001 sai quando a 1.60.2 estiver ao vivo.
- `beta.yml` e `publish.yml` recusam um TOC sem o 16001 ou sem o 16002.
- O cliente 16002 é lido como Forever (`Core/Compat.lua` já fazia isso; `tools/client-detection.lua` agora confere).
- Comparado o código da interface 1.60.1.71619 com o 1.60.2.71567: nada que o addon usa saiu. Não testado no jogo.
- As cinco receitas de acampamento mais baratas já vão no catálogo (issue #787), num bloco que só vale para o cliente
  16002: `python tools/prof_catalog.py 1.60.1.71619 --next 1.60.2.71567`. Assim cada jogador lê o custo do jogo que tem,
  sem esperar a versão estável de segunda. Com a 1.60.2 ao vivo, rodar no build dela sem `--next` e conferir os custos.
- **Freelance Crafting** (linha 3032, issue #787) é um serviço que o personagem Self-Found paga a um NPC (feitiço
  1331326), não um ofício para a guilda. O catálogo a marca `service`, sem receitas: aparece nas profissões do membro, e
  fica fora do trilho da Oficina, das contagens, dos pedidos e do ProfSync. O addon de antes recusa o resumo inteiro que
  traz uma linha desconhecida, então mandá-la esconderia as outras profissões do membro.
