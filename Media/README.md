# Media

Texturas do botão do minimapa. TGA 32-bit sem compressão, origem topo-esquerda
(descriptor `0x28`), 64x64 — o WoW exige dimensões power-of-two e não carrega PNG.

| Arquivo | O que é |
|---|---|
| `minimap-logo.tga` | O logo oficial (#646): o G rúnico dourado em 0,8 de um disco escuro, recortado em círculo. Já vem colorido, não tingir. Também é o brasão de Opções › Créditos. |
| `addon-icon.tga` | Ícone da lista de addons (`## IconTexture` do `GuildOS.toc`): o G rúnico sobre um tile escuro quadrado. |
| `lite-logo.tga` | Ícone da lista de addons do GuildOS Lite (`IconTexture` do `GuildOSLite.toc`): o G rúnico em **prata** (`#E3E7ED`/`#9CA6B3`, #648) sobre um tile escuro. Mesma forma do logo oficial; o prata é o que marca o Lite, como no logo antigo. |
| `lite-minimap.tga` | Ícone do botão do minimapa do Lite: o mesmo G prata em 0,8 de um disco escuro, recortado em círculo. Com `lite-logo`, a única arte que o Lite carrega. |
| `minimap-ring.tga` | Anel fino branco. Tingido em Lua com `GuildOS.Colors.gold`, para acompanhar o tema e acender no hover. |

## Como regerar

`minimap-logo.tga` e `addon-icon.tga` vêm do kit da marca (`brand/kit/addon/` nos arquivos do projeto, `minimap-logo.svg`
e `addon-icon.svg`): o SVG rasterizado a 64x64 e gravado como TGA topo-esquerda (Pillow `orientation=1`). O G usa o
corte pequeno do logo (traço mais grosso), que segura a 24px. Cores: ouro `#E8B95C` e sombra `#B9862F` sobre tinta
`#17181B`. Sem azul: é a cor da Aliança, e o logo fica neutro entre facções.

Os do Lite saem do mesmo jeito, dos arquivos do projeto (fora do repo): `brand/lite/a-prata-icon.svg` e
`a-prata-minimap.svg` (512 px reduzido a 64 com
Lanczos).

`GuildOSM.png` é o brasão ilustrado de antes (#646 o trocou); fica no git só como histórico, o jogo não carrega.

`minimap-ring.tga` é um `<circle cx=32 cy=32 r=30 stroke=white stroke-width=3>`
rasterizado a 64x64 — a 30px na tela isso dá um traço de ~1.4px.

## BLP (experimental, branch `claude/art-blp`)

A maior parte da arte vai como **BLP2**, o formato do próprio jogo, gravado por `tools/tga2blp.py` (o Pillow lê BLP
mas só grava BLP paletizado, sem mipmaps). Os caminhos em Lua não têm extensão: o cliente acha o `.blp`, ou o `.tga`.
Cada BLP leva a cadeia de mipmaps inteira (filtro de caixa sobre cor pré-multiplicada).

| Grupo | Formato |
|---|---|
| sem alfa (pinturas do onboarding, `wood`, `titlebar`) | DXT1 |
| com alfa (globos, Veil, formas do Salão/Engenhoca) | DXT5 |
| DXT abaixo da barra de qualidade, até 256 cores (anéis, `disc`, `orb`, `pill-line`, `minimap-ring`) | paletizado + alfa 8 bits, sem perda |
| DXT abaixo da barra com mais de 256 cores (`minimap-logo`, insígnias de Renome, `mark-*`), ou BLP que não fica abaixo de 90% do TGA (8x8, quase todo 32x32) | fica TGA |

Barra: PSNR (cor pré-multiplicada e alfa) ≥ 35 dB a partir de 128 px; abaixo disso ≥ 42 dB e erro máximo ≤ 24.
Arte nova ou regerada: rode o gerador (grava `.tga`) e depois `python3 tools/tga2blp.py convert Media`, que troca
cada TGA que passa pelo BLP e apaga o TGA. O `--check` dos geradores compara TGA, então não serve para o que virou BLP.
`tools/media-refs.lua` confere que toda textura que o código nomeia existe, e que nenhum nome existe como `.blp` e `.tga`.

## Fontes (o Salão, fase 3, #449)

Fontes em `Fonts/`, todas sob a SIL Open Font License 1.1, com as licenças junto, como a OFL exige.
Vêm do Google Fonts (`github.com/google/fonts`: `ofl/cinzel`, `ofl/alegreya`, `ofl/alegreyasans`, `ofl/chakrapetch`, `ofl/ibmplexmono`).
Cinzel e Alegreya são fontes variáveis, e o WoW lê só a instância padrão (400) de uma: os arquivos
aqui são instâncias estáticas cortadas com o fontTools (`fontTools.varLib.instancer`, Cinzel em 700,
Alegreya em 400). Detalhes e fallbacks: `specs/salao/fase3.md`.

| Arquivo | Uso |
|---|---|
| `Fonts/Cinzel-Bold.ttf` | títulos: nome da guilda, título de card, cabeçalho de tabela, número de bloco; nunca abaixo de 10px |
| `Fonts/AlegreyaSans-Regular.ttf` | todo texto da interface; nunca abaixo de 11px |
| `Fonts/AlegreyaSans-Medium.ttf` | nome de membro |
| `Fonts/AlegreyaSans-Bold.ttf` | botão, distintivo, porta aberta, pílula escolhida |
| `Fonts/Alegreya-Regular.ttf` | texto para ler: recado, mensagem, campo de várias linhas |
| `Fonts/ChakraPetch-SemiBold.ttf` | a skin Engenhoca: os títulos (no lugar da Cinzel); sem cirílico, no ruRU vai a fonte de título do jogo |
| `Fonts/IBMPlexMono-Medium.ttf` | a skin Engenhoca: o número de um bloco e de uma contagem regressiva |
| `Fonts/OFL-Cinzel.txt`, `Fonts/OFL-Alegreya.txt`, `Fonts/OFL-AlegreyaSans.txt`, `Fonts/OFL-ChakraPetch.txt`, `Fonts/OFL-IBMPlexMono.txt` | licenças |

Fonte nova só aparece depois de reiniciar o cliente: `/reload` não basta na primeira vez.

## A arte do Salão (`Salao/`, fase 3, #449)

Gerada por `python3 tools/salao_art.py` (Pillow; `--check` diz se os arquivos batem com o script).
TGA 32-bit sem compressão, origem topo-esquerda (`0x28`), lados potência de dois. A lista e o uso de
cada uma estão em `specs/salao/fase3.md`; `tools/salao-art.lua` confere que cada textura que o código
nomeia existe e é um TGA que o WoW lê.

Texturas geradas por script: TGA 32-bit sem compressão, origem embaixo-esquerda (descriptor
`0x08`). `d` é a distância ao centro dividida pelo raio.

| Arquivo | Tamanho | O que é |
|---|---|---|
| `corner-2.tga` | 8x8 | branco opaco com a quina superior esquerda em raio de 2px, para 9-slice na barra de título e em popup. |
| `ring-28.tga` | 32x32 | anel branco de 28px de diâmetro e 2px de traço, para avatar de classe. |
| `renown-<série>-<n>.tga` | 128x128 | insígnias de Renome, `horde` e `alliance`, de 1 a 6. Saem da arte do site, `apps/web/public/renown/` (guildos.me, specs/068). |

## Winter Veil: globos, caixa, Chaminé, atlas, Frimm (guildos-web#673, S3)

Os geradores gravam TGA 32-bit sem compressão, origem topo-esquerda (`0x28`), **alfa real** (fundo transparente,
sem placa nem halo); no addon vão como BLP DXT5 (ver "BLP" abaixo). O `.toc` não lista texturas.

Regerar (Playwright + Chromium, rede para o cdnjs do three.js r128):

```
node tools/render-globes.js <guildos-web>/specs/119-o-amigo-secreto/prototipo-globo.html   # Globes/ e Globes/256/
node tools/render-veil-assets.js                                                          # Veil/
```

| Arquivo | Tamanho | O que é | Peso |
|---|---|---|---|
| `Globes/<cena>-<raridade>.tga` | 128² | 20 globos (tree/cabin/snowman/fire/mountain × common/rare/epic/legendary) | 20 × 64 KB |
| `Globes/256/<cena>-<raridade>.tga` | 256² | os mesmos a 256 | 20 × 256 KB |
| `Globes/closed.tga`, `Globes/closed-256.tga` | 128², 256² | globo de vidro embaçado, sem cena nem fita | 64 KB, 256 KB |
| `Veil/giftbox.tga`, `giftbox-256.tga` | 128², 256² | caixa de presente fechada, fita e laço | 64 KB, 256 KB |
| `Veil/giftbox-open.tga`, `giftbox-open-256.tga` | 128², 256² | caixa com a tampa solta | 64 KB, 256 KB |
| `Veil/chimney-cold.tga`, `chimney-hot.tga` | 256×512 | Chaminé fria com neve / em brasa; o desenho (256×428) fica encostado embaixo, 84 px de cima vazios | 512 KB cada |
| `Veil/veil-fx.tga` | 512² | atlas: fogo 8 quadros de 128 (4×2), neve do sacudir 4×128, raios, anel, clarão 128, fumaça 64, estrela, brasa, floco, fita 32, laço 128×64 (linhas 1–4, ver addon.md) | 1 MB |
| `Veil/frimm.tga` | 512×128 | rush, happy, oops (128 px cada) + 1 casa livre | 256 KB |

Peso: `Globes/` 128 px 1,56 MB · `Globes/256/` 5,0 MB · `Veil/` 2,9 MB · **total 9,4 MB** (9 896 836 bytes).
Chaminé, atlas e Frimm vêm do código do protótipo (`prototipo-addon.html` da spec 122), copiado no gerador.

## As pinturas do onboarding (`Salao/onboarding/`, #449)

Uma por chave de `UI.Picture` (What's new, boas-vindas, o balão do tour, os guias da Ajuda), 512x256, TGA 32-bit
sem compressão (`0x28`), geradas por `python3 tools/onboarding_art.py` (Pillow; `--check` diz se batem com o
script, `--png DIR` grava prévias) com a madeira, o pergaminho e o metal do Salão. Sem palavras (o addon está em
11 línguas). O que importa fica na faixa do meio (y 48..208): `UI.Picture` recorta por texcoords no formato do
quadro, sem esticar. `tools/salao-art.lua` confere cada arquivo e que toda `ill` do código tem pintura.
22 × 512 KB (11 MB no disco, ~3,7 MB no zip).
