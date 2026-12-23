# Scanner de recrutas: memória de whispers, lista "não mandar whisper" e filtros salvos (issues #686 e #474)

## Por quê

No Discord, redbullandjager (1580601055245508659) e sven2604 (1581068836176920606): o scanner esquece quem já recebeu
whisper. O "cooldown" de 30 min vivia só na memória (um /reload zerava), era de cada oficial e um filtro trocado
listava as mesmas pessoas de novo: o mesmo jogador recebia dois whispers, do mesmo oficial ou de outro. Também não
havia como marcar "este jogador pediu para parar". Justice (#474) pediu modelos de whisper e filtros com nome.

## O quê

### Memória de contato (#686) — módulo `RecruitContacts`, domínio de sync `rcontact`

- Cada whisper ou convite que sai do scanner fica gravado: `db.recruitContacts.sent[key] = { at, by, n }` (quando,
  qual oficial, nome para mostrar). Por guilda (SavedVariables), sobrevive a /reload e logout.
- Lista **Não mandar whisper**: `block[key] = { v = true|false, at, by, n }`. Neutra: não é ban, não bloqueia convite
  manual nem auto-convite por palavra-chave. Quem está nela nunca aparece no scanner nem entra num lote.
- Sync entre oficiais pelo domínio `rcontact` (OFFICER_DOMAINS: só oficial escreve; vai pelo canal GUILD como os bans,
  porque o Forever não tem canal OFFICER de addon). Só nome, hora e oficial vão no fio; aplicado só no cliente de
  oficial. Mais recente (`at`) vence; desmarcar vira lápide (90 dias), com a hora guardada em `rev` para cópia velha
  não trazer de volta.
- Backfill no login/`/gos sync` (oficiais, no máximo a cada 30 min): toda a lista de bloqueio e os contatos dos
  últimos 90 dias (até 1500 mais recentes), em lotes de 80 a cada 2 s.
- Contatos com mais de 400 dias saem (o "nunca mais" vale por esse tempo).

### Scanner

- **Whisper de novo depois de**: 1, 3, 7, 14, 30 (padrão), 90 dias ou Nunca mais (`cfg.cooldownDays`, 0 = nunca).
- Resultados separados em pílulas: **Novos** (nunca contatados, ou o prazo já passou: mostra "último há 40 d") e
  **Já contatados** (dentro do prazo: "há 3 d · Bob"; sem caixa de seleção, não entram em lote). Mais **Respostas**
  (a caixa de entrada de antes) e **Não mandar whisper (N)** com Remover.
- "Não mandar whisper" em cada linha de resultado e de resposta (um clique, sem confirmação: desfaz na lista).
- Selecionar todos vale só para os Novos.
- A resposta que chega cai nas Respostas quando este oficial contatou a pessoa nos últimos 14 dias (antes: só na
  sessão).

### Filtros salvos e modelos (#474)

- **Modelos**: vários (`cfg.templates = { { id, name, text } }`, `cfg.templateId`), com `{NAME}`, `{GUILD}`,
  `{CLASS}`, `{LEVEL}` (e os antigos `[player] [class] [level]`). O modelo antigo vira "Default". Novo (pede nome),
  Excluir (confirma; sempre sobra um). Editar a caixa salva no modelo escolhido.
- **Classes**: várias (menu com marcas). Uma só: o /who já pede a classe; várias: filtra no cliente.
- **Modo**: Só whisper · Whisper + convite · Só convite. Convite = `Recruitment:_DoInvite` (fila de ações; no
  Forever a linha `/ginvite` para copiar). Convite também conta como contato.
- **Filtros salvos**: nome + nível min/max + classes + modelo + modo (`cfg.filters`). Escolher aplica tudo; Salvar
  pede o nome (mesmo nome sobrescreve); Excluir confirma.

## Fora do escopo

- Sync pelo companion/site (sven pediu "idealmente"): o sync entre oficiais no jogo cobre o caso; o site fica para
  depois se pedirem.

## Testes

`tools/recruit-contacts.lua`: gravar e persistir, prazo (dias e nunca), divisão Novos/Já contatados, bloqueio fora
do scan e do lote, sync (mais recente vence, lápide, rev, remetente não oficial, campos inválidos), backfill em lotes,
poda, captura de resposta, modelos (placeholders, migração, excluir), filtros salvos (aplicar, sobrescrever,
excluir), classes múltiplas e modo de convite.
