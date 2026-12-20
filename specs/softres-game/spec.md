# Soft reserves no jogo, sem o softres.it (issue #544)

## Por quê

max_morgan (Discord, suporte 1579169046480298116, 06/12) pediu duas coisas: escolher as reservas numa lista com os
itens da raide em vez de digitar ids, e o loot master poder abrir uma janela de reservas no começo da raide, para
quem esqueceu de reservar. No addon, hoje, soft reserve só existe colando o export do softres.it (Gargul ou CSV) ou
pela folha do site. A guilda que não usa o site depende de um concorrente para cada noite.

Regra do Daniel (20/12): ler dados de terceiros pode; exibir a marca ou mandar tráfego para eles, só com parceria.
A importação do softres.it continua (é leitura), mas o caminho principal passa a ser o do GuildOS.

## O quê

### Janela de reservas no jogo
- **Quem abre**: o loot master ou o líder da raide (`SoftResGame:CanHost`). Em Listas › Soft Reserves, botão
  "Open reserves": escolhe a raide (a do mapa atual vem marcada), quantas reservas por jogador (1 a 5, padrão 2) e
  por quanto tempo (10, 20, 30, 60 min ou até fechar).
- **Abrir** é um clique: o anúncio vai no chat da raide (em inglês do cliente, pelo Locale) dizendo a raide, o
  limite, até quando, e como reservar (GuildOS: `/gos sr`; sem addon: sussurrar `!sr [item]` ao anfitrião).
- **Quem tem GuildOS** recebe o aviso e abre o seletor: os itens da raide agrupados por chefe, busca por nome, clique
  para reservar ou tirar, contador "x/N". O pedido vai ao anfitrião por mensagem de addon; o anfitrião valida e
  devolve a lista aceita para a raide inteira.
- **Sem GuildOS**: `!sr [link]` ou `!sr nome` (um item só que bata com o nome), `!sr` mostra as suas, `!sr clear`
  tira todas. No TBC Anniversary o anfitrião responde por sussurro; no WoW: Forever, que derruba chat sem clique, a
  resposta só aparece no chat do anfitrião.
- **Fechar**: botão "Close reserves" ou o fim do tempo. Reabrir mantém as reservas (a janela "para quem esqueceu").
- **Postar a lista**: botão "Post to raid" (clique) manda ao chat da raide as reservas, item por item, em linhas de
  até 255 bytes.

### Regras
- O livro do jogo fica em `GuildOSDB.softResGame` em todos os clientes da raide (o anfitrião manda; cada um guarda a
  cópia). Vale na mesma janela de noite das outras folhas (`LootRule.InWindow` a partir de quando abriu).
- `SoftRes:ActiveItems` junta a folha base (a do site, ou a importada) com as reservas do jogo. Cada jogador fica com
  no máximo N itens contando os da folha base: quem já reservou N no softres.it ou no site não reserva mais.
- O anfitrião só aceita itens da lista da raide aberta, de quem está na raide, e só com a janela aberta.
- Mensagens só valem do anfitrião (loot master ou líder da raide) para os clientes, e de membros da raide para o
  anfitrião. Prefixo próprio `GuildOSSR`, canal RAID (e WHISPER de addon só para o pedido ao anfitrião).
- Folha do site escondida (R8): o jogo não abre janela por cima dela (o site decide quem vê o quê).

### Lista de itens
`Data/SoftResLootForever.lua` e `Data/SoftResLootAnniversary.lua`, gerados por `tools/softres-loot-gen.py` a partir
do catálogo do site (guildos-web `apps/web/lib/data/loot-forever.json` + itens do jogo, `loot-anniversary.json`).
Nome em inglês e qualidade de cada item: no Forever os itens ficam ofuscados no cliente até alguém ver cair, então o
nome do arquivo é o que aparece até o cliente conhecer o item; quando conhece, vale o nome do cliente (no idioma dele).

### Pontos (SR+)
As reservas do jogo daquela noite entram na folha que os pontos leem depois da raide (`Points.lua`, `sheetOf`), junto da
do site ou da importada: quem reserva pelo jogo cresce no SR+ como quem reservou no softres.it.

### Importação
"Import from softres.it" continua igual (#652), renomeado para "Import (Gargul / CSV)" no botão para não promover a
marca. O texto da janela de importação mantém o nome do site só onde explica de onde vem o export.

## Fora do escopo
- Escrever as reservas do jogo de volta na folha do site (precisa do companion e de API nova).
- Retail (loot pessoal; o módulo não existe lá).

## Testes
`tools/softres-game.lua`: abrir/fechar, pedido pelo addon aceito e recusado (fora da lista, acima do limite, janela
fechada, fora da raide), limite contando a folha base, `!sr` por link, por nome, ambíguo, `clear`, mensagens de quem
não é anfitrião ignoradas, livro do cliente a partir de OPEN/HAS/CLOSE, `ActiveItems` juntando base e jogo, linhas do
"Post to raid" até 255 bytes. `tools/softres-loot.lua`: os dois arquivos de dados carregam no cliente certo e todo
item de chefe tem nome.
