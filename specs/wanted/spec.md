# Procura-se: pedidos de itens entre membros (issue #678)

## Por quê

No Discord (Max Hammerschlag, 19/12) a guilda dele começou a usar o addon GuildNeeds como "lista de desejos" da
guilda: o membro diz o que precisa (20 Wool Cloth, 50 Iron Ore — feito, comprado ou farmado), os colegas mandam e a
lista se atualiza sozinha. O GuildOS já tem as Necessidades do banco (oficiais) e os pedidos de craft (crafters), mas
nada de membro para membro.

## O quê

Uma tela **Procura-se** ("Wanted") na Oficina, para todo membro, no addon completo (o Lite não leva).

- **Pedir**: item (shift-clique, id ou nome), quantidade (1–10000) e nota opcional (80 bytes). Até 10 pedidos abertos
  por membro; pedir de novo um item que já está aberto soma à quantidade.
- **Sync** (domínio `wanted`, só GUILD): quem pede é sempre quem envia a mensagem. Só o autor muda quantidade,
  recebido, estado e créditos (`upd`). Login pergunta (`ask`) e cada autor responde pelos próprios (`have`).
- **Mandar**: o botão Mandar aparece para quem carrega o item. Com a caixa de correio aberta preenche destinatário,
  assunto e os itens (até o que falta); com uma troca aberta com o autor põe os itens na troca; sem nenhum dos dois
  tenta abrir a troca (alvo/grupo) ou diz o que fazer. Correio enviado pelo botão vira "a caminho" (`sent`) em todos.
- **Atualização automática** (no cliente do autor): conta o item nas bolsas + banco (`GetItemCount(id, true)`).
  Cada aumento baixa o pedido e é creditado a quem mandou: o remetente do correio aberto nos últimos segundos, o
  parceiro da troca recém-concluída, "banco da guilda" com o banco aberto, ou "você" (saque, compra, craft). Banco
  pessoal aberto e os primeiros 10 s do login só recalibram (o banco chega depois e não conta como recebido).
  Chegou a zero: atendido.
- **Filtros**: texto (nome do jogador ou do item) e Todos · Meus · Eu tenho.
- **Tooltip** do item: "Procura-se: Bob 12 · Ana 5" (o que falta).
- **Avisos no chat**: quando um colega pede um item que carrego; ao autor, quando alguém manda e quando completa.
- Prazos: aberto expira em 30 dias; fechado some em 7; "a caminho" some em 3 dias ou quando o autor credita quem mandou.

## Testes

`tools/wanted.lua`: pedir, limites, soma no mesmo item, autor = remetente, só o autor atualiza, "a caminho" e sua
limpeza, crédito por correio/troca/banco/você, banco pessoal e login sem crédito, fechar ao completar, ask/have,
filtros e tooltip.
