# GuildOS Lite (issue #480)

## Problema
Parte dos raiders e oficiais não instala addon "grande". Os oficiais ainda precisam dos dados deles, e um jogador
pediu um GuildOS que use a própria tela de guilda da Blizzard.

## O que entra neste PR
O Lite que estava pronto na branch `claude/lite` (parada na 2.9.8), trazido para o main atual (2.16):
- `GuildOSLite.toc` e `.pkgmeta-lite`: o mesmo código-fonte, menos arquivos. Sem `UI/`, sem skin, sem os extras do jogo.
- `Lite/`: identidade (`GuildOSLiteDB`, `IS_LITE`), o gate (o Lite descansa quando o GuildOS completo está ligado),
  popups e prompts com peças da própria Blizzard, página nas Opções do jogo, botão no minimapa, `/gos lite`.
- Mesmo protocolo (`PREFIX`, `COMM_VERSION`): no fio, quem usa o Lite é um usuário do GuildOS.
- Exportação para o companion sem nada vazio de um Lite recém-instalado (`rosterComplete`, prioridades, reservas,
  pontos, penalidades sem carimbo), checado por `tools/lite-contract.lua`.
- Publicação: job `publish-lite` (projeto CurseForge 1842195), com o carimbo de beta como o do GuildOS; o GitHub
  Release estável leva o zip do Lite ao lado.

## Módulos novos desde a 2.9.8
- Entram: `Absences` (dado do site), `ChatRelay` e `AllianceDesk` (aliança/família, mantidas pela decisão D1).
- Ficam fora: `Core/MemWho`, `Core/Spikes` (depuração), `CoreInvite` e `FamilyHealth` (telas do addon completo).

## Na janela de guilda da Blizzard (`Lite/GuildWindow.lua`)
Mock aprovado pela UX: `/mnt/project-files/ux/addon-lite/` (pedido do jogador tulpa88).
- Opção "GuildOS na janela de guilda": só **Mínimo** (padrão) e **Escondido**. Esc > Opções > AddOns > GuildOS Lite,
  ou `/gos lite hide` e `/gos lite show`. Escondido avisa no chat como voltar (`/gos lite show`).
- Mínimo: uma faixa de 28px colada embaixo da janela (CommunitiesFrame ou GuildFrame): próxima raide + Inscrever,
  minha presença e o botão "GuildOS Lite ▾" (copiar o link do site da guilda, Opções, Esconder da janela de guilda).
  Título longo de raide (#668) é cortado com "..." para caber o botão e a presença (`GW.RaidWidth`); o título inteiro
  aparece no tooltip. Se a janela for estreita demais, a presença sai antes do título.
- Tag das guildas aliadas no chat: Sigla (padrão), ponto (●) ou nada.
- ADR-0046: a faixa é nossa, filha de UIParent, ancorada na janela; só getters, nenhum SetScript em frame da Blizzard
  (só `hooksecurefunc("ToggleGuildFrame")` e um poll de 0,2 s no nosso frame enquanto a janela está aberta); some em
  combate. Com o GuildOS completo ligado, o Lite cede e nada disso aparece.
- Ajustes da UX (16/12): a presença diz a base ("Sua presença: 92% (10 raides)", noites gravadas do core menos as
  justificadas, a base do `GetAttendancePercent`); sem slug conhecido não há link genérico, o menu tira "Copiar link
  do site da guilda"; numa raide do site o botão já diz "Inscrever no site" e abre a caixa com `/r/<id>` selecionado
  (o jogo não tem área de transferência) e o chat diz "Ctrl+C e cole no navegador".

## Fora deste PR
- Roster da aliança na aba Roster da Blizzard: espera o Daniel escolher o escopo.
- Wago: o Lite não vai ter projeto no Wago (Daniel, 16/12); só CurseForge e o GitHub Release.
- Companion (guildos-web): o caminho `AddOns/GuildOS` e o nome do zip ainda são fixos. Sem essa mudança, um oficial só
  com o Lite publica colando o export à mão.

## Critérios de aceite
- [x] `tools/lite-toc.lua`, `lite-locales.lua`, `lite-contract.lua`, `lite-boot.lua` passam.
- [x] Todos os `tools/*.lua` e `tools/*.py`, e o luacheck, passam.
- [x] Lite sozinho: heap ~6,5 MB após coleta contra ~12 MB do completo; 0 erros de handler.
- [x] Com os dois ligados o Lite descansa e avisa.
- [x] Faixa: abre com a janela, some com ela, `/gos lite hide|show`, tag Sigla/ponto/nada (`tools/lite-boot.lua`).
- [x] Título longo de raide não empurra "Inscrever no site" para cima da presença (#668, `tools/lite-boot.lua`).
