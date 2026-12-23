# Ranking de PvP da guilda (issue #694)

## Por quê

No Discord (z4c_h, suggestions 1580111651561013258) pediram um ranking de PvP de mundo da guilda, só com abates
honrosos, com recompensas (bounties) e nêmesis, no espírito da tela "PvP Leaderboard" do GuildDB.

## O quê

Uma tela **PvP** na Crônica (switch `pvp` em Configurações › Módulos; o Lite não leva).

- **Temporada** = mês do calendário em UTC; a cabeça diz "termina em N dias". Temporadas antigas são podadas.
- **Abates**: cada abate honroso no mundo aberto, lido da linha de honra do jogo (`CHAT_MSG_COMBAT_HONOR_GAIN`,
  formatos `COMBATLOG_HONORGAIN*` via `Compat.HonorGainFormats`). Dentro de instância (campo de batalha, arena,
  masmorra) não conta.
- **Pontos** = abates + bônus de recompensas. **Faixas**: Bronze, Prata (25), Ouro (75), Campeão (150).
- **K/D** = abates / mortes; com 0 mortes, K/D = abates.
- **Mortes e nêmesis**: só onde o addon lê o log de combate (TBC Anniversary, `Compat.CanReadCombatLog`). Um jogador
  hostil (flags via `Compat.HasFlag`) que me acertou nos últimos 15 s antes de `PLAYER_DEAD` é quem matou. No WoW:
  Forever o log chega como Secret Values: a tela avisa que mortes e nêmesis não são contadas lá.
- **Recompensas**: oficial põe recompensa num inimigo (nome, bônus 1–20, 7 dias). Cada membro que o abate ganha o
  bônus uma vez. Expirada não conta. Só oficial cria ou cancela; cancelar é definitivo.
- **Nêmesis**: os inimigos que mais mataram gente da guilda (soma dos membros) e o meu nêmesis.
- **Sync** (domínio `pvp`, só GUILD): cada cliente fala só pelos próprios números (`stat`, juntados em 20 s);
  recompensas só aceitas de oficiais (`bounty`); login pergunta (`ask`) e cada um responde pela própria linha.

## Tela

Cartão de cabeça: temporada, avisos, chips (pontos, posição, abates, K/D) e pílulas Ranking · Recompensas · Nêmesis.
Um cartão por vista. Oficiais veem o formulário de recompensa.

## Testes

`tools/pvp-board.lua` (temporada, faixas, instância, bônus uma vez, expiração, só oficial, nêmesis, ordem, sync).
`tools/probe.lua` (+2 eventos) e `tools/rooms.lua` (Crônica = Atividade + PvP no Anniversary).
