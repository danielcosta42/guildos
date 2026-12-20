# Engajamento de recrutamento: recrutas por membro (issue #572)

## Por quê

Sala dos Oficiais › Recrutamento › Engajamento mostrava Posts (uma guilda: 1115 na semana), mas **Convites 0 e
Entradas 0 para todo mundo**. `Modules/RecruitEngagement.lua` só contava o que cada cliente com Guild OS via dos
próprios convites feitos pelo Guild OS (`RecordInvite` em `RecruitmentSystem._DoInvite` e `/gos recruit invite`;
`RecordJoin` só com convite pendente deste cliente nos últimos 30 min). Convite por `/ginvite`, pelos menus do jogo ou
de quem não roda o addon nunca contava.

O jogo não avisa aos outros membros "X convidou Y": a única linha é a do próprio convidador ("You have invited X to
join your guild.", `ERR_GUILD_INVITE_S`). A fonte para todos é o Guild Log do jogo, que `Modules/GuildEventLog.lua`
já lia (`Compat.GuildEventLog()`, tipos `invite` p1→p2 e `join`) e dobrava na linha de entrada do log de auditoria
(RosterLog) como `author`.

## O quê

- **Recrutas** por membro a partir das linhas `join` do log de auditoria que nomeiam um convidador: Entradas da
  semana, semana anterior e um total **Recrutados** de 90 dias (`LOG_AGE`). Vale para todo membro, com ou sem Guild
  OS, qualquer que seja o jeito do convite. Cada entrada conta uma vez: duas linhas do mesmo membro a menos de 2 h
  (ou dentro da `tol` da linha) são a mesma entrada, creditada ao primeiro convidador. Quem saiu e foi recrutado de
  novo depois conta de novo. Entrada sem convidador não credita ninguém.
- **Convites**: o maior entre o auto-relato e os convites que o Guild Log (de qualquer membro, via
  `GuildEventLog:Merge`) ou a linha do próprio cliente mostram (`db.recruitSeenInvites`, até 1000, `NoteInvite`).
  Nunca a soma.
- Recrutados nunca fica abaixo das entradas auto-relatadas de 14 dias.
- Ordem: Recrutados desc, Entradas da semana desc, Posts desc, nome asc (ordem total).
- Topo: recrutas da guilda nesta semana vs a anterior e até 3 maiores recrutadores.
- O chip "Opted out" vira "Off rotation" (fora do rodízio de posts, não das contagens). Tooltip no cabeçalho diz de
  onde vem cada número.
- Cliente sem Guild Log e sem nenhum convidador no log de auditoria: uma nota curta no lugar de zeros que parecem
  dado (`totals.noLog`).
- Segurança: o auto-relato segue preso ao remetente do envelope, só por GUILD, com teto por número. O lado do Guild
  Log é só leitura do que o jogo já registra.

## Clientes

Depende de `Compat.HasGuildEventLog()` (`QueryGuildEventLog`, `GetNumGuildEvents`, `GetGuildEventInfo`). Onde não
existe, só o auto-relato e a linha do próprio convite contam, e a nota aparece.

## Testes

- `tools/recruit-engagement.lua` (28): janelas de semana, recrutas do log de auditoria (dedupe, recrutado de novo,
  sem convidador), convites vistos e seu dedupe, maior e nunca soma, ordem, topo, `known`/`noLog`.
- `tools/engagement-panel.lua` (50): a tela monta, colunas e chip, tooltip, nota sem log.
- `tools/guild-event-log.lua` (38): leitura do log e o `author` na linha de entrada.
- `tools/stored-names.lua`: "Off rotation".

## Estado

Implementado em main no PR #575 (15/12; o corpo do PR ficou com o texto do #574 por engano, por isso #572 não fechou).
Em beta desde 2.16.15-beta.2; vai no estável 2.17.0 (segunda 21/12).
