# A Aliança unificada no addon (#617, #618)

Épico guildos-web#1428. Contrato do site: guildos-web `specs/156-a-alianca-unificada.md` §4 e §6 (PRs #1432, #1436,
#1437, já no ar). Mocks aprovados pelo Daniel em 15/12: https://claude.ai/artifact/J2B95TdGYsTnZ4uLPHU26U. Auditoria do
chat (causas C1 a C8, U1 a U3): https://claude.ai/artifact/TzHCcWhHmAnqtHPqH9MTuq.

## 1. Decisões do Daniel (15/12)

- O código da aliança do site vai na nota pública do GM.
- A chave só vira quando uma guilda sai; 48 h de transição: ouvir os dois canais, falar só no novo.
- Aliança entre mundos diferentes só avisa, nunca recusa.
- Aberta: grátis, até 16 guildas. Família: nível Fortaleza, até 5 guildas; famílias antigas grátis para sempre.
- Os dois chats aparecem no /g por padrão, com etiqueta. Cada jogador manda cada chat para outra janela ou esconde.

## 2. O chat (#618)

### 2.1 Chave anterior (C3)

- `GOSGILD1.alliance.prev = { code, until }` e `GOSGILD1.family.prev = { key, until }`, lidos com a mesma forma do
  código e da chave atuais. Guardados com o bloco (`db.allianceLinkSite.prev`, `db.familySite.prev`).
- Enquanto `until` não passou, o cliente entra também no canal da chave anterior, só para ouvir: as linhas de lá são
  desenhadas como as do canal novo, com o mesmo dedupe. Nada é dito no canal antigo.
- Passado `until`, ou com um bloco sem `prev`, o canal antigo é deixado.

### 2.2 Código na nota do GM (C2)

- Um oficial cujo cliente lê o código do site no próprio bloco escreve `GOS=TAG:key` na nota pública do GM quando ela
  não tem esse código, por cima de um código colado antigo. Onde o jogo não deixa o addon escrever notas (retail e
  WoW: Forever), a aba Aliança mostra ao oficial o código para colar à mão.
- Quando o bloco do próprio oficial diz que a aliança acabou, ele tira da nota o código que acabou.
- Todo membro lê a nota com o roster, sem ninguém online (o caminho do código colado, `ReadGuildMasterNote`).

### 2.3 Eco de entrega na aliança (C5, C6)

- Cada parte que o jogador diz no canal da aliança espera o próprio eco por `ECHO_WAIT` segundos, como a família faz
  desde o #588. O status conta enviadas, confirmadas e perdidas.
- Uma segunda parte perdida depois de a primeira voltar marca "uma linha por Enter" sozinha.

### 2.4 Ordem no mesmo Enter (C6)

- Quando todas as outras guildas da família também estão na aliança (a família sentada como bloco), o Enter fala só no
  canal da aliança: ele chega a todas. As linhas da família ouvidas no canal da aliança contam como chat da família.
- Senão, com uma linha por Enter, os dois canais alternam (como hoje); com mais, a aliança fala primeiro quando a
  família falou primeiro no Enter anterior, e vice-versa, para nenhum perder sempre a segunda linha.

### 2.5 Todo cliente repassa (C1)

- Onde o canal aceita mensagem de addon de um timer (`Compat.ChannelAddonOK`: retail, Anniversary, Forever medido), todo
  cliente que vê uma linha de /g de um colega que não chegou ao canal em `RELAY_WAIT` segundos se oferece para repassá-la.
  Cada um espera um tempo aleatório; quem ouve o repasse de outro (ou a linha do próprio autor) desiste. O repasse é uma
  mensagem de addon (`GuildOSRly`) com o autor e o texto, desenhada como a linha dele, com o mesmo dedupe.
- Um repasse só vale para a guilda do próprio repassador e para um autor que não é ele.
- No WoW: Forever sem mensagem de addon: a parte do próprio jogador que não saiu (lockdown, limite) vai no próximo Enter.

### 2.6 Linhas de quem trocou de guilda (C7) e ocultar (C8)

- Uma linha cuja guilda declarada é da aliança aparece com essa guilda, mesmo que a lista do site ainda diga a guilda
  antiga do autor. Só cai a linha cuja guilda declarada não é da aliança, e ela é contada.
- Ocultar uma mensagem compara as duas versões limpas do texto.

### 2.7 Onde cada chat aparece (#618)

- Dois chats: `family` e `alliance`. Para cada um, por personagem (`GuildOSDB.chatRoutes[personagem]`): `guild` (junto
  do /g, padrão), o número de uma janela de chat, ou `off`.
- Cada linha leva a etiqueta do chat: só o nome da guilda (família, ex.: `[NdH]`; `[Família]` se o jogador escondeu a guilda) ou `[TAG]` da aliança seguida do nome da guilda como o jogador
  escolheu (#589).
- "Nova janela" cria uma janela de chat do jogo com o nome do chat e manda o chat para ela.
- Chattynator e Ellesmere Chat continuam como no #540/#551/#559: o número é a janela deles.
- Migração: quem tinha escondido o /g aliado ou o da família continua com `off`; quem tinha escolhido uma janela
  continua nela.
- O sussurro de um membro de guilda aliada leva a mesma etiqueta da escolha "Nome da guilda no /g aliado" (#589):
  nome completo, código curto ou nada (#705).

### 2.8 Lista de ignorados (#705)

- A linha de um autor na lista de ignorados não aparece, na aliança e na família. O chat escreve o nome de um jeito
  ("Ana-Lima" no WoW: Forever, "Nome-Reino" nos outros) e a lista de outro: `Compat.IsIgnored` pergunta ao jogo pelas
  duas grafias e, se ele disser não, lê a lista e compara cada entrada na grafia do roster, sem o reino deste cliente.
  No WoW: Forever, uma entrada só com o primeiro nome vale para esse primeiro nome.
- **Cor da classe (#708).** O nome de quem fala sai na cor da classe, com a tag da guilda visível ou escondida. A classe
  vem do GUID da linha; sem GUID (linha carregada por um colega) ou com um GUID que o jogo ainda não conhece, vem de
  uma linha anterior da mesma pessoa e, por fim, do diretório do site, se ele a tem na mesma guilda
  (`Link.ClassOf`). Quando só nós sabemos a classe e o chat do jogador colore por classe, a linha é escrita pelo addon,
  com o relógio do chat. Sem nenhuma das fontes, o nome sai sem cor.
- **Cor da classe na família (#726).** A família não tem diretório, e a linha carregada por um colega nunca tem GUID. Quem
  carrega a linha diz antes a classe de quem falou (ChatRelay, mensagem "2", no máximo uma vez a cada 10 minutos por
  pessoa e canal; clientes antigos a ignoram). A classe aprendida fica guardada entre sessões (`db.alliedClasses`, até
  1000 nomes), o GUID que o jogo ainda não conhecia é perguntado de novo 2 segundos depois, e a palavra de outro cliente
  nunca troca uma classe já sabida. `/gos family status` conta os nomes que saíram sem cor e o motivo.

## 3. A aba Aliança (#617)

- **Uma entrada só:** Salão › Aliança, para todos, com as abas Visão geral, Gestão, Família (numa família) e Código e
  bans (oficiais). A entrada da Sala dos Oficiais abre a Gestão. A entrada Família do Salão sai.
- **Quem decide no jogo (Daniel, 2026-12-15):** o GM e os oficiais com permissão. O site aceita os pedidos da exportação
  do próprio GM ou do código de um oficial que decide pela guilda no site (GUILD_MANAGE, PERMISSIONS_MANAGE ou Manage
  Server no servidor principal; guildos-web `codeOwnerDecides`), e diz isso no `allianceDesk.decides`; o addon libera os
  cartões ao personagem oficial desse dono (`Desk.Decides`). Os demais veem tudo em leitura, com a frase de quem decide.
- **Estados:** sem aliança (criar, tenho um código), convite pendente (aceitar, recusar), membro, líder, modo família,
  família dentro de uma aliança aberta (bloco).
- **Só o código (#794):** com uma aliança em vigor e nenhum bloco do site lido aqui, a Gestão diz em qual aliança a guilda
  está e de onde veio o código (nota pública do mestre da guilda, ou colado por um oficial). Nunca "sem aliança".
- **Pedidos:** `GOSCOMP1.allianceOps`, até 10 por envio, cada `{ id, at, op, ... }`, guardados em `db.allianceOps` até a
  resposta da mesa (`GOSGILD1.allianceDesk.replies`) ou 7 dias. Recusar um convite nomeado é só escondê-lo neste
  cliente (o site não tem op de recusa).
- **Pendente:** a tela diz o que espera o companion ("chega às outras guildas no próximo envio"), o que o site recusou
  e por quê, e o código de um convite aberto quando ele volta.
- **Sem companion:** as mudanças ficam neste computador; o chat funciona; o link para o site.
- **Itens da aliança** (líder): os 8 itens; o create já leva os itens escolhidos num `items` logo depois.
- **Outro mundo:** um `accept` que volta com `otherWorld` diz que o chat do jogo pode não chegar lá.
- **Família:** o cartão do modo família (configurado no site) e a saúde da família (o que era a aba Família).
- **Migração:** um aviso, uma vez por oficial, de que a família virou o modo família da Aliança.

## 4. Testes

- `tools/alliance-link.lua`, `tools/family.lua`: chave anterior, nota do GM, eco, ordem, repasse, C7, C8, rotas.
- `tools/alliance-desk.lua`: fila de pedidos, exportação, mesa, estados.
- `tools/locales.lua`: as strings novas nos 10 idiomas. `luacheck` limpo.
