# Leitura de talentos sem ponto não vira Elemental (issue #651)

## Por quê
No Discord (WoW: Forever), um shaman Enhancement aparecia com 0 pontos e como Elemental, e o core o
punha como DPS ranged. Sincronizar e trocar de spec não resolvia.

## Causa
- Um registro de spec com todos os pontos em 0 (`{0,0,0}` ou um `{0}` sozinho, de leitura antiga,
  de um colega ou de uma leitura que falhou) ainda dizia a árvore 1: `BuildSpecRecord` escolhe o
  índice 1 no empate em zero, e `CoreManager:TreeRole` caía no `treeIndex`.
- No Forever, quando a árvore não pode ser lida (`no-points`, `no-config`, `no-trees`), o registro
  antigo ficava para sempre; um broadcast com registro vazio sobrescrevia um bom.
- `Compat.TraitTreeNodes` contava só `ranksPurchased`; a exportação de talentos já lê `currentRank`.

## O que muda
- Leitura sem ponto gasto não é spec: não é guardada, enviada, exportada, nem dá nome ou papel.
- Registro vazio guardado (o próprio ou de um colega) é descartado na próxima coleta / recebimento.
- `TreeRole` não dá papel para pontos lidos todos em zero (sem pontos, segue pelo `treeIndex`).
- A árvore do Forever conta `currentRank` (ou `ranksPurchased`, o maior).
- Cliente com abas vazias e árvore de traits lê a árvore de traits.
- O site aplica a mesma regra (guildos-web, `addonTree`).

## Aceite
- [x] Registro com 0 pontos nunca vira Elemental/ranged (papel, nome, roster, detalhe do membro).
- [x] Shaman do Forever com pontos na faixa do meio lê Enhancement, também só com `currentRank`.
- [x] Spec vazia recebida não sobrescreve nem fica guardada.
- [x] `tools/empty-spec.lua`; todos os `tools/*.lua` passam.

## Para conferir no jogo
- Se o jogador continuar sem spec depois da atualização, a árvore dele não está sendo lida
  (`no-config`/`no-trees`): pedir `/gos debug` e um print da árvore de talentos.
