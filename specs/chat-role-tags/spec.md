# Tags de cargo no chat (issue #683)

## Por quê

No Discord (max_morgan, sugestão 1581260481996263525, +1 da ley.zer): no chat só dá para marcar alts e mains. Não dá
para ver de relance quem é o GM, um oficial ou um líder de raide.

## O quê

O Chat Tweaks (Configurações › Chat e alertas) ganha uma tag de cargo na frente da linha de um membro da guilda, como a
tag de alt:

- **[GM]** na patente 0, **[O]** até o limite de oficiais da guilda (`officerMaxRank`, o mesmo de `GuildOS:IsOfficer`),
  **[RL]** para líder de raide: quem um core nomeia como líder (`core.leader`) ou uma patente marcada pelos oficiais como
  de líder de raide (`db.raidLeaderRanks`).
- Uma tag por membro, a mais alta (um oficial que lidera core é [O]).
- Cada jogador escolhe o texto de cada tag (até 6 caracteres, sem `|` nem colchetes); vazio esconde aquela tag.
- Liga junto com o Chat Tweaks (padrão ligado dentro dele), com chave própria. Vale também em sussurros e grupo/raide
  quando o jogador ligou essas opções.
- Nada é enviado: tudo vem do roster e dos cores que o cliente já tem. O papel é calculado na passada do roster
  (`_RefreshCache`), nunca por linha; mudar a patente de líder de raide marca o cache para ser lido de novo.

## Testes

`tools/chat-role-tags.lua`: quem recebe qual tag, texto limpo e cortado em caractere, tag escondida, chave desligada, e
de ponta a ponta pelo filtro do chat (GM, oficial, líder de core, patente de líder, membro comum e estranho).

---

# Nome curto escolhido pela guilda (issue #685)

madmathwizard (sugestão 1583264891366547640): com nome longo, cada linha da aliança/família quebra. Daniel escolheu
(20/12): a guilda define a sigla no guildos.me (guildos-web#1633, `Guild.chatShort`), e ela chega como `short` em cada
guilda de `GOSGILD1.alliance.guilds` e `.family.guilds`.

- `Alliance.ReadShort`: 2 a 6 caracteres UTF-8 inteiros, sem `|`, `#`, colchetes, controle ou espaço nas pontas.
  Fora do formato é ignorado (nunca a guilda nem o bloco).
- `Alliance.ShortFor(guild)`: a sigla da guilda (bloco da aliança em `db.allianceLinkSite`, depois a família), senão as
  iniciais (`ShortTag`). Usada no estilo "código curto" do addon completo e do Lite. "Nome inteiro" e "nada" não mudam.
- Testes: `tools/alliance-link.lua` (leitura, recusa, troca no chat) e `tools/family.lua` (bloco da família).
