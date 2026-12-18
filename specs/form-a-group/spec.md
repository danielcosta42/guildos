# Form a group — tamanho das raides do Forever

Issue: #670

## O problema
Em **Form a group › Raids** no WoW: Forever, os três cartões diziam "group of 40". Só Onyxia é de 40.
O tamanho do catálogo (`Data/GroupActivities.lua`) também manda no grupo: `Groups:SizeOf` limita as vagas
abertas, então um grupo de Barrow Deeps podia pedir 39 pessoas.

## A regra
O tamanho de cada raide do Forever é o do overview de raides da Blizzard (9/12/2026), o mesmo que o site
(`packages/wow/src/forever.ts`) e o `Modules/Readiness.lua` já usam:

| Raide | Tamanho |
|---|---|
| Onyxia's Lair | 40 |
| Barrow Deeps | 10 |
| Hyjal Summit (Forever) | 20 |

## Critérios de aceite
- O cartão de Barrow Deeps diz "group of 10", o de Hyjal "group of 20", o de Onyxia "group of 40".
- Um grupo de cada raide enche até esse tamanho (`Groups:SizeOf`).
- `tools/forever-raid-sizes.lua` falha se o catálogo do Form a group e o do Readiness divergirem.

## Fora do escopo
- O Hyjal do TBC (Anniversary) segue 25.
