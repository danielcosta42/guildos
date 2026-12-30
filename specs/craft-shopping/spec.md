# Lista de compras dos pedidos de craft (issue #766)

## Por quê

O pedido de craft diz o que falta, um pedido por vez. Quem tem três pedidos soma os materiais na mão, procura um por um
na casa de leilões e ainda passa no vendedor. A lista junta tudo e compra com o mínimo de cliques que o jogo aceita.

## O que o jogo permite

Conferido no código da interface do jogo (Gethe/wow-ui-source: forever 1.60.1.71619, classic_anniversary 2.5.6.71321,
live 12.1.7.71586) e em warcraft.wiki.gg.

| Cliente | Casa de leilões | Cliques |
|---|---|---|
| Forever, retail | `C_AuctionHouse`: `StartCommoditiesPurchase` e `PlaceBid` pedem um clique do jogador; buscar e `ConfirmCommoditiesPurchase` não | um por material que empilha, qualquer quantidade; um por leilão no que não empilha |
| Anniversary | a antiga: `PlaceAuctionBid` pede um clique | um por leilão (pilha) |
| Todos | vendedor: `BuyMerchantItem` | um para tudo o que ele vende da lista |

Nenhum addon compra tudo na casa de leilões com um clique só.

## O quê

1. **A lista** (Crafts › botão "Shopping list" embaixo dos pedidos, ou `/gos shop`).
   - Entram os pedidos que eu preciso abastecer: os meus com "I bring the materials", abertos ou aceitos, e os que
     aceitei com material meu. Sai quando os materiais foram entregues ou o pedido fechou.
   - "+ Shopping list" no cartão da receita soma uma receita avulsa, na quantidade escolhida (encantamento também).
   - Cada craft tem uma caixa: desmarcado, os materiais dele saem da conta. O avulso tem "Remove" e, se o pedido do mesmo item já está na lista, a linha diz que soma com ele.
   - Materiais somados por item, contados em crafts (uma receita que faz cinco leva um quinto dos crafts).
   - Do que precisa saem as bolsas, o banco e o que foi comprado e está no correio. O banco da guilda só é mostrado.
2. **Casa de leilões**: painel ao lado da janela do jogo quando falta algo.
   - Busca os preços sozinho, um material por vez. O botão diz o que compra e o total: "Buy 20 · 12g 40s".
   - Um clique compra e o próximo material já fica no botão. Menos à venda do que falta: compra o que há.
   - "Skip" pula o material nesta visita; clicar numa linha a escolhe.
   - Material de vendedor não entra na fila; clicar na linha dele o compra aqui mesmo assim.
3. **Vendedor**: barra com o que ele vende da lista, o total e um botão que compra tudo.
4. Settings › Interface desliga os dois painéis.

## Regras

- Nada é comprado sem clique. Um clique nunca paga mais do que o total escrito no botão: quando o preço final do
  servidor vem maior, a compra é cancelada e o novo total vai para o botão, à espera de outro clique.
- O botão ignora cliques por 0,5 s depois que muda de material ou de preço, para um clique repetido não comprar o
  que ainda não foi lido.
- Uma compra por vez. Sem resposta em 10 s, avisa para olhar o correio antes de comprar de novo.
- O que foi comprado entra em "no correio" até as bolsas crescerem com o correio aberto; some em 30 dias (o prazo do
  correio). Compras feitas pela janela do jogo ou por outro addon contam também (Forever e retail, só o que empilha).
- Leilões meus nunca são comprados. Itens que vinculam ao pegar não são procurados.
- Na casa antiga, o leilão é relido antes da compra (item, quantidade e preço); se a lista mudou, busca de novo.
- Vendedor: só ouro (nada com custo em outra moeda), em múltiplos do lote, até o que ele tem.
- Sabe o que é de vendedor por uma lista curta (linhas, frascos, corantes, fluxos) e pelo que já viu à venda sem
  limite de estoque.
- Fica neste cliente, por personagem; nada vai para a guilda nem para o site.

## Fora

- Lista no site: os pedidos de craft vivem só no jogo.
- Abrir as cartas do correio: o jogo já tem "Open All".
- Quebrar um material nos materiais dele (barra em minério).

## Testes

`tools/craft-shopping.lua` (lista, casa de leilões nova e antiga, vendedor, correio) e `tools/craft-shopping-panel.lua` (telas).
O que só o jogo prova está em `test-plan.md`.
