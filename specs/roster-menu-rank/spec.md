# Menu do roster: Copiar nome, seção Posto e promover/rebaixar na hora (PR #470, issue #506)

## Por quê

- **#470 (Bennylavaa, 29/11):** o menu do botão direito do roster não tinha como copiar o nome, e Promover,
  Rebaixar e Remover ficavam no meio das ações do dia a dia. O rótulo do jogo `GUILD_PROMOTE` aparece como
  "Promote to Guildmaster" em alguns clientes, embora o botão mova só um posto.
- **#506 (Discord, Brakk, Retail):** oficiais querem promover ou rebaixar direto do menu, sem ir a Sala dos
  Oficiais › Postos › Ações em massa. Hoje a linha do menu põe o membro na fila de Ações em massa e abre a
  aba, onde é preciso clicar em Próximo.

O PR #470 ficou em conflito com a main: o menu deixou de usar `UIDropDownMenu` (contamina as listas do jogo,
#538) e passou a `Compat.ShowMenu`. Ele veio de um fork, então os commits dele entram por merge numa branch
nossa (sem rebase), com o autor preservado.

## O quê

1. **Copiar nome** (de #470), logo abaixo de Inspecionar, para qualquer membro, inclusive você e quem está
   offline. Abre uma caixa com o nome selecionado para Ctrl+C (addon não escreve na área de transferência);
   digitar na caixa devolve o nome; Enter ou Esc fecha.
2. **Seção Posto** (de #470), no fim do menu: divisória, título "Rank", "Promote one rank...",
   "Demote one rank...", divisória, "Remove from guild" sozinho, divisória, Cancel. Rótulos nossos, nunca
   `GUILD_PROMOTE` / `GUILD_DEMOTE`. Sem nenhuma ação permitida, nem título nem divisória.
3. **Divisória no menu.** `Compat.ShowMenu` aceita `{ divider = true }`: no Menu do jogo é `CreateDivider`;
   no menu próprio do addon, uma linha fina de 9 px, sem clique. `Compat.MenuEntries` arruma as divisórias:
   nunca a primeira, a última nem duas seguidas.
4. **Só quando pode** (#506). `GuildManager:MenuRankStep(action, nomeCompleto)` devolve o passo
   `{ action, fullName, name, key, from, to }` ou `nil` e o motivo: sem permissão do jogo; fora do roster por
   esse nome completo (aliado, quem saiu); ou o `BulkActions.Eligible` de sempre (nunca você, ninguém no seu
   posto ou acima, nunca promover ao seu posto, nunca rebaixar abaixo do último, nunca rebaixar quem está na
   lista segura ou ausente). A linha só aparece com passo.
5. **Na hora** (#506). A linha abre um cartão pequeno no cursor (`UI/RankCard.lua`): título "Promote X?",
   "Posto atual → posto novo" (o novo em dourado), dica "One click: the game makes the change at once.",
   botão Promover/Rebaixar e Cancel à direita (ordem dos diálogos). O botão é uma "face" de
   `RankButtons` (ADR-0068): o botão seguro compartilhado (o Próximo de Ações em massa) é emprestado por cima
   dele quando o ponteiro chega, e o clique roda o `/gpromote` ou `/gdemote` do próprio jogo para esse membro,
   inclusive no WoW: Forever (medido em 06/12). Nunca a função protegida.
   - A linha do menu não pode ser o botão seguro: o Menu do jogo desenha os próprios botões. Por isso o
     cartão, com um clique a mais, mas sem passar pela fila nem pela Sala dos Oficiais.
   - Depois do clique o cartão diz "sent" e desliga o botão (uma mudança por clique); quando o roster mostra,
     "Promoted to <posto>" com o ícone de ok, e fecha após `ROW_DONE_SHOWN` segundos. Sem confirmação em 10 s,
     "not confirmed, check it" em vermelho, e fica aberto.
   - Onde o cliente não roda a linha (um clique bloqueado nesta sessão), o botão põe o membro na fila de
     Ações em massa, como antes. Sem o cartão carregado, a linha do menu também cai na fila.
   - Em combate o botão fica desligado e o tooltip diz por quê (de `RankButtons`). Cancel ou Esc fecham sem
     rodar nada e devolvem o botão seguro.
   - O issue pedia no Forever uma linha `/gpromote` para copiar. Não precisa: o botão seguro roda a linha lá.
6. **Remover** continua pedindo confirmação (`ConfirmKick`), como antes.

## ui-ux-pro-max

- `Confirmation Dialogs`: o botão diz o verbo ("Promote", não "OK"); remover segue com confirmação de perigo.
- `Confirmation Messages` / feedback: "sent" e depois "Promoted to X" no cartão, com ícone (nunca só cor).
- Alvo de clique: botões de 24 px de altura (piso do addon), 8 px entre ação e Cancel.
- O botão do cartão nunca abre sob o cursor (um duplo clique no menu não pode promover): o cartão pende de 20 px acima
  do cursor; perto da borda de baixo (menos que a altura do cartão + 20 px), fica inteiro 20 px acima dele
  (`RankCard.Anchor`, pedido da revisão de layout). Com o resultado, Cancel vira Close.
- Sem dado novo para o site nem para outros clientes.

## Textos novos (10 idiomas)

"Promote %s?", "Demote %s?", "One click: the game makes the change at once." (#470 já trouxe "Copy name",
"Ctrl+C copies the name", "Promote one rank", "Demote one rank").

## Testes

- `tools/roster-rank-card.lua` (novo): `MenuRankStep` (abaixo do seu posto, nunca ao seu, nunca abaixo do
  último, nunca você, fora do roster, sem permissão, lista segura); o cartão abre com título e postos, empresta
  o botão seguro, roda `/gpromote` / `/gdemote`, diz "sent", não roda duas vezes, confirma "Promoted to
  Veteran" e fecha; Cancel não roda nada; sem linha segura cai na fila; o menu só oferece com passo e abre o
  cartão; nunca `GUILD_PROMOTE`; a TOC carrega o cartão.
- `tools/menu-taint.lua`: divisórias arrumadas; com MenuUtil a divisória é `CreateDivider`; um Menu sem
  `CreateDivider` ainda abre.
- `tools/retail-namesakes.lua`: o menu age pelo nome completo.
- Todos os `tools/*.lua`, luacheck e `tools/locales.lua` passam.

## Teste no jogo

1. `/reload`, abrir o roster do Guild OS, botão direito em outro membro.
2. Copy name logo abaixo de Inspect; a caixa abre com o nome selecionado.
3. Oficial com direito: no fim, "Rank", "Promote one rank...", "Demote one rank...", divisória, "Remove from
   guild", divisória, Cancel. Em alguém do seu posto ou acima, sem as linhas de posto.
4. "Promote one rank..." abre o cartão no cursor; um clique em Promote muda o posto; o cartão diz "sent",
   depois "Promoted to <posto>", e fecha.
5. Membro sem direito: sem seção Rank, sem divisória sobrando.
