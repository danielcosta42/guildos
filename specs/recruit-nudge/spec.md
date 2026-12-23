# O lembrete de recrutamento no jogo (#714)

Par da spec 178 do site (guildos-web#1667): só 6,5% das guildas estão com o recrutamento ligado no guildos.me, e no jogo
nada dizia ao oficial que o da guilda dele está desligado.

- **O site decide.** `GOSGILD1.recruitNudge = { key }` chega só no código de oficial e só enquanto a guilda está fora da
  lista. Sem o campo (site antigo, sem companion, guilda recrutando) nada aparece. Ao lado de `recruitAd`, o anúncio ganha.
- **Quem vê:** oficial (`GuildOS:IsOfficer`), com a sala Recrutamento ligada para ele. Membro nunca.
- **Onde:** uma linha em "Para você" (sem número, ninguém está esperando) que abre a folha Recrutamento, e nela um cartão
  no topo com "Copiar o endereço da página" e "Agora não".
- **O endereço** é `/guild/<key>/recruiting?from=addon&utm_source=addon`, a tela curta já preenchida. O addon não abre o
  recrutamento: o site é a fonte (spec 071 de lá), e só publica quando o oficial confirma.
- **"Agora não"** esconde a linha e o cartão por 14 dias (`db.recruitNudgeHiddenUntil`), como no site.
- Fora do Lite.

Teste: `tools/recruit-nudge.lua`.
