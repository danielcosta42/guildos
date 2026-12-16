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

## Fora deste PR
- A faixa do GuildOS na janela de guilda da Blizzard (mock da UX, `/mnt/project-files/ux/addon-lite/`): PR seguinte.
- Wago: o Lite não vai ter projeto no Wago (Daniel, 16/12); só CurseForge e o GitHub Release.
- Companion (guildos-web): o caminho `AddOns/GuildOS` e o nome do zip ainda são fixos. Sem essa mudança, um oficial só
  com o Lite publica colando o export à mão.

## Critérios de aceite
- [x] `tools/lite-toc.lua`, `lite-locales.lua`, `lite-contract.lua`, `lite-boot.lua` passam.
- [x] Todos os `tools/*.lua` e `tools/*.py`, e o luacheck, passam.
- [x] Lite sozinho: heap ~6,5 MB após coleta contra ~12 MB do completo; 0 erros de handler.
- [x] Com os dois ligados o Lite descansa e avisa.
