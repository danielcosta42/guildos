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
