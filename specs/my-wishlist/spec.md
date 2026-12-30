# A própria wishlist, para todo membro (#742)

## Problema
Quem não é oficial não tinha como abrir a própria wishlist. O botão de Settings saiu com a reorganização (#367), porque Loot › Lists já tinha um para todos (#346). Esse saiu em #371 como repetido, mas o que ficou está na lista da guilda, que só oficial vê. O `/gos wish` recusava quem não é oficial desde o começo.

## O que vale
- **Loot › Lists › Wishlists**, para quem não é oficial: a frase que diz de quem é a lista e, embaixo, um botão principal **My Wishlist**. O oficial continua com o dele ao lado de Manage Prios, um só (#371).
- **`/gos wish`** abre a própria lista para qualquer membro; `/gos wish [item]` e `/gos wish remove [item]` mexem só nela. O `/gos help` mostra o comando.
- A lista da guilda e as prioridades continuam só dos oficiais.
- Quando o site manda a lista da pessoa, a janela mostra a do site, só leitura, com "Edit on the site" (#385).
- Vale em todos os clientes em que a wishlist existe: Forever, Retail e Anniversary.

## Testes
`tools/loot-window.lua` (o membro tem um botão, que abre a lista; nenhum Manage Prios) e `tools/retail-wishlist.lua` (o comando abre, põe e tira para quem não é oficial).
