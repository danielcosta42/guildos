# Mudar quem recebeu um item (issue #681)

Pedido da comunidade: vynnquee (Discord, sugestões 1577798421107187852). O master loot entrega o item ao
jogador A, A troca com B (clique errado, B precisava mais). Hoje só existe "Desfazer última entrega", que
apaga a entrega. O pedido: um oficial diz "o item é do B agora" e os pontos vão junto.

## Comportamento

- Na tabela de loot, cada linha de "Delivered tonight" vira um botão (24 px de altura, fonte 11). Para um
  oficial, o clique abre "Change who got it" por cima do lado direito: o item, "Given to A", um seletor
  "Who has it now" com quem está na raide (cor da classe, sem A), uma linha dizendo o que muda e os botões
  "Move to B" (primário, desligado até escolher) e "Cancel". Quem não é oficial vê as linhas sem clique.
- `LootMaster:MoveAward(award, to)` (só oficial):
  - preço: A recebe de volta o que pagou (`award.charged`), B paga o mesmo valor; no EPGP sai do GP de A e
    entra no GP de B. Linhas do histórico de pontos: "Moved to B: item" e "From A: item".
  - contadores (+1, reset, cobrança em contador) e fila (Suicide Kings): os movimentos de A são desfeitos
    como no Undo; os de B são refeitos por `CounterEffects` com a resposta e a regra guardadas na entrega
    (`award.answer`, `award.ruleFp`, novos em `RecordAward`). Entrega antiga sem esses campos: os mesmos
    valores de A vão para B (chave trocada, inclusive o `#itemId` de contador por item).
  - taxa de entrada paga por quem rolou e as partes do zero-sum ficam como estão (eram da rolagem).
  - histórico de loot: a linha passa a nomear B e guarda `movedFrom` (chaves de quem teve antes, mais
    antiga primeiro, sem B). A entrega no `awardHistory` também. Undo depois da troca devolve a cobrança de B.
  - troca ainda não feita (`pendingTrades`) passa para B.
  - mensagem de addon `MOVE|A|itemId|awardedAt|B` para a raide: cliente de outro oficial renomeia a linha
    do seu histórico (janela de 600 s, como o UNDO). MOVE de quem não é oficial é ignorado.
  - chat da raide: `[Loot] item moved from A to B` (mesma família das linhas de entregue/undo).
- Recusas com motivo: não oficial; mesmo jogador ou ninguém escolhido; entrega desfeita; entrega cobrada
  pelos oficiais para um ML que não é oficial (`award.pay`: desfazer e entregar de novo); core que não
  está mais neste cliente.
- Export do companion: cada entrada de loot movida leva `movedFrom` (até 5 chaves, cada uma com até 64
  caracteres). O site (guildos-web) usa isso para mover a linha dele em vez de mostrar A e B.

## Fora do escopo

- Mudar entregas de noites anteriores (a lista é a da noite, como o Undo).
- Undo no site (lacuna antiga: o site não apaga linha desfeita).

## Testes

- `tools/loot-move.lua`: DKP (preço vai e volta, recusas, duas trocas e volta para A, undo depois),
  +1 pela regra e pelo fallback, MOVE de oficial e de não oficial, troca pendente, lista da raide.
- `tools/companion-payload.lua`: `movedFrom` só na entrada movida, limpo e com até 5.
- Strings nos 10 arquivos de Locales (`tools/locales.lua`).
