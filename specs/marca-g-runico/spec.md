# O G rúnico no addon (#646)

## Por quê
O site e o addon tinham logos diferentes: o site usava um escudo de contorno, e o addon, o brasão ilustrado `GuildOSM.png`.
Em 17/12 o Daniel escolheu um logo oficial, o **G rúnico**. É um G octogonal com duas faces de ouro, `#E8B95C` e `#B9862F`,
sobre tinta `#17181B`. Não tem azul, para o logo ficar neutro entre facções. O site trocou o dele em guildos-web#1579,
e esta mudança leva o mesmo logo ao addon.

## O que muda
| Onde | Antes | Agora |
|---|---|---|
| Botão do minimapa (`Media/minimap-logo.tga`, 24 px dentro do anel) | o escudo central do brasão | o G dourado em 0,8 de um disco escuro, recortado em círculo |
| Opções › Créditos (o mesmo arquivo, a 72 px) | o escudo | o G no disco |
| Lista de addons (`## IconTexture`) | `minimap-logo` | `Media/addon-icon.tga`: o G sobre um tile escuro quadrado |

- O anel do minimapa continua branco e tingido em Lua. O logo não é tingido.
- O G usa o corte pequeno do logo, com traço mais grosso, para continuar legível a 24 px.
- A revisão de UX da marca pediu o G em 0,8 do disco do minimapa, e é assim que ele está.
- `GuildOSM.png` fica no git como histórico. O pacote já não o levava.
- O Lite não carrega nenhum dos dois arquivos: `addon-icon.tga` entra no ignore do `.pkgmeta-lite`, ao lado de `minimap-logo.tga`.

## Formato
Os dois arquivos são TGA de 32 bits, sem compressão, 64x64, com origem topo-esquerda (descriptor `0x28`). Ficam em TGA e
não viram BLP, porque têm mais de 256 cores (regra do `Media/README.md`). A origem e como regerar estão no `Media/README.md`.

## Lançamento
O merge em main gera só o beta. A versão estável sai na segunda.

## O Lite (#648)
O Daniel decidiu em 17/12 que o GuildOS Lite usa o mesmo G rúnico, mas com as faces em **prata**: `#E3E7ED` e `#9CA6B3`, sobre tinta `#17181B`. O prata mantém a ideia do logo antigo do Lite, que era prata.
Foram descartados o G dourado com "LITE" escrito, porque no minimapa ficaria igual ao principal, e o G vazado, cujo traço some a 24 px.
- `Media/lite-logo.tga` (o `IconTexture` do `GuildOSLite.toc`): o G prata sobre um tile escuro.
- `Media/lite-minimap.tga`: o G prata em 0,8 de um disco escuro, recortado em círculo.
- Os nomes dos arquivos são os mesmos de antes, então Lua, `.toc` e `.pkgmeta*` não mudam.
