# Skins: o Salão e a Engenhoca (2.3)

Decidido com o mantenedor em 2026-11-28. Mockups aprovados (o Salão de hoje e três caminhos goblin; escolhido o
"G2 · Cofre"): https://claude.ai/artifact/764vEbqM8u84kPuVJap19m

## Problema

O visual da 2.0 (o Salão: madeira, pergaminho, bronze e ouro) agradou, mas muita gente sente falta do visual
plano de antes. O mantenedor pediu uma segunda skin plana, de engenharia, que case com o roleplay. O tema é
**goblin** (o Cartel Borracha-a-Vapor é neutro: serve a guildas da Horda e da Aliança) e lê limpo: grafite, cobre
polido, verde-esmeralda, linhas retas e rebites só como detalhe. O visual enferrujado de ferro-velho brigaria com
o "plano".

## O que o jogador vê

- **Configurações › Interface › Aparência**: "Visual" com uma pílula por skin (Salão, Engenhoca) e, abaixo, o
  "Modo escuro" de antes, que agora vale para as duas ("cards mais escuros, em qualquer visual"). As duas escolhas
  valem depois de recarregar, como a fonte do jogo; a faixa "N mudanças valem depois de recarregar" conta a skin.
  A busca acha "Visual" (skin, tema, goblin, flat, grafite…).
- **Boas-vindas e Novidades**: o card "Qual visual?" (antes "Claro ou escuro?") tem as pílulas das skins, o Modo
  escuro e "Recarregar agora" quando algo mudou. Ilustração nova (`looks`): as duas janelas lado a lado. Quem já
  viu o card de 2.1 vê o novo uma vez (`_onboard.skinSeen`).
- `/gos style` lista as skins; `/gos style engenhoca` salva e oferece recarregar.
- Padrão: Salão claro. Ninguém muda de visual sem pedir.

## Nomes

| id | enUS | ptBR | esES | deDE | frFR | itIT | ruRU | koKR | zhCN | zhTW |
|---|---|---|---|---|---|---|---|---|---|---|
| `salao` | Hall | Salão | Salón | Halle | Salle | Sala | Зал | 회관 | 大厅 | 大廳 |
| `engenhoca` | Gizmo | Engenhoca | Artilugio | Tüftelwerk | Bidule | Marchingegno | Механизм | 기계장치 | 机巧 | 機巧 |

O nome do Salão é o mesmo `L["Salão"]` da sala.

## Como funciona

Uma skin é paleta + arte + duas fontes. Nada mais muda: layout, telas e componentes são os mesmos.

- **Salvo** em `GuildOSDB.skin` (nil = Salão) e `GuildOSDB.darkMode`, na raiz da conta. Lidos uma vez por
  `Style:Resolve` no ADDON_LOADED, antes de qualquer frame, como a fonte e o modo escuro já eram.
- **Paleta** (`Core/Data.lua`, `GuildOS.SkinPalettes`): cada skin dá todos os tokens base (os do Salão que não são
  de papel nem de madeira) e os de madeira e de papel nos dois modos. `GuildOS:SetSkin(id, dark)` escreve nas
  mesmas tabelas de `GuildOS.Colors` (quem guardou `local C` ou uma cor vê a troca), depois as cópias legadas, as
  sombras de papel das telas (numa skin que não é o Salão, a sombra é o mesmo passo a partir do papel dela) e os
  ouvintes (as tintas de `UI/Helpers.lua`). `SetDarkPaper(on)` continua existindo e chama `SetSkin`.
- **Tokens novos** (eram literais): `crest`, `crestInk` (o brasão da barra), `entryLine` (a linha sob as entradas),
  `close`, `closeLine` (o botão fechar).
- **Arte** (`Core/Style.lua`, `Style.SKIN_ART`): a Engenhoca troca 18 texturas por arquivos de `Media/Engenhoca`
  com os mesmos nomes, tamanhos e fatias, desenhados por `tools/engenhoca_art.py`: placa de grafite com friso de
  cobre e rebite (no lugar da madeira), barra de título lisa, card com os cantos superior esquerdo e inferior
  direito cortados, botões e pílulas retos, placas quadradas no lugar das esferas e anéis (brasão, ferramentas,
  avatares), sem grão, sem fogo, sem halo. O resto (neve, guirlanda, ícones, marcas) é o do Salão.
- **Tinta da madeira** com cards escuros: o ébano no Salão (`GuildOS.EBONY`), um grafite mais escuro na Engenhoca
  (`GuildOS.WoodTint`).
- **Fontes**: a Engenhoca usa Chakra Petch SemiBold nos títulos (no lugar da Cinzel; sem cirílico, no ruRU vai a
  fonte de título do jogo) e IBM Plex Mono Medium no número de um bloco e de uma contagem. Texto da interface e de
  leitura continua em Alegreya Sans e Alegreya. Fonte nova só carrega depois de reiniciar o cliente; antes disso o
  addon cai na fonte do jogo, sem erro.
- **Custo**: nada por quadro. A troca acontece uma vez, no carregamento; as texturas são as mesmas peças.

## Paleta da Engenhoca

Madeira: bg `#16191b`, panel `#1e2225`, popup `#131618`, well `#0e1011`, line `#2f3538` (escuros: `#0e1011`,
`#141719`, `#0b0d0e`, `#070809`, `#262b2e`). Metal: lineHi `#a8622f` (cobre), metal2 `#e8a26c` (cobre polido).
Ouro: gold `#f0b46e`, gold2 `#f4c48a`. Botão principal esmeralda `#17804a`, borda `#57d18f`, texto `#f2fff6`.
Papel claro (esmalte): `#ecebe6`, tinta `#1c1f21`, título `#8c4317`. Papel escuro (grafite): `#22272a`, tinta
`#e6e7e3`, título `#f0aa6c`. Lista completa em `Core/Data.lua`.

## Testes

- `tools/skins.lua`: toda skin nomeia todo token; nas quatro combinações as tintas do papel leem (os critérios do
  `tools/dark-mode.lua`), a tinta na madeira lê (texto, ouro, porta, legenda sobre bg, panel, popup e well; rótulo
  de cada botão no seu fundo); a troca é no lugar; a volta ao Salão claro é exata (e os valores enviados do Salão
  conferem); a arte e as fontes de cada skin estão no disco, com os tamanhos do Salão.
- `tools/style.lua`: o registro de duas skins, escolher, resolver no carregamento, `/gos style`.
- `tools/dark-mode.lua`, `tools/onboarding.lua`, `tools/commands-in-ui.lua` atualizados.
- `python3 tools/engenhoca_art.py --check` e `python3 tools/onboarding_art.py --check`.
