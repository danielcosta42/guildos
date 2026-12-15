# Popups esperam fora de masmorra, raide e campo de batalha (issue #612)

## Por quê

Jogadores recebiam popups do GuildOS entre os pulls em raides e masmorras (bird.man_, tulpa88 no Discord).
A fila de popups (`GuildOS:_PumpPopups`, `Core/Utils.lua`) só esperava o combate acabar; entre um pull e outro
o jogador está fora de combate e a janela abria. Só o recrutamento e o Call to Arms tinham um "silêncio em
instância" próprio.

## O quê

- **A fila segura tudo em instância.** Com o jogador numa masmorra, raide, campo de batalha, arena ou cenário
  (`Compat.InstanceState`; resposta secreta conta como dentro), `_PumpPopups` não abre nada e registra
  `PLAYER_ENTERING_WORLD` e `ZONE_CHANGED_NEW_AREA`. Ao sair, os popups abrem um de cada vez, na ordem da fila
  (os de login na ordem fixa, os outros na ordem em que chegaram). Combate continua segurando como antes.
- **Exceção:** `GuildOS.POPUP_IN_INSTANCE = { raidprompt = true }`. O aviso de início da raide é do líder, para a
  raide em que ele está; esperar sair dela não faz sentido.
- **Chave por personagem**, junto das outras chaves de popup: `db.settings.popups[playerKey].instanceQuiet`,
  ligada por padrão (`GuildOS:InstanceQuietOn`, `GuildOS:SetInstanceQuietOn`). Desligar abre na hora o que
  estava esperando.
- **Call to Arms:** onde a fila segura, um chamado vira linha no chat (um popup que só abre depois da raide
  chega tarde). Com as duas chaves desligadas (a do Call to Arms e a de instância), volta a ser popup lá dentro.
- **Boas-vindas:** `Recruitment:_DropPending` abria a janela direto, fora da fila, quando ainda havia nomes.
  Agora redesenha a janela que já está na tela ou passa pela fila.
- **Tela Notificações** (Settings › Notifications): junta as chaves de popup. Seções: "In dungeons, raids and
  battlegrounds" (segurar popups até sair; recrutamento quieto em instância), "Popups" (join, leave, alt; saiu do
  Profile) e "Call to Arms" (mostrar popups; quieto em instância e combate — as mesmas chaves da aba do Call to
  Arms, que continuam lá).

- **Revisão de UX (thread de UX, 2026-12-15):**
  - Busca: `Search.SETTINGS_SECTIONS` ganha as 3 seções da página nova (`sub = "notifications"`), e "popup,
    notification" sai das palavras de Notices. O menu do botão Settings (`UI/Rooms.lua`) ganha a entrada
    Notifications.
  - Com "Hold popups until I leave" ligado, a chave de recrutamento aparece marcada e desabilitada, com o motivo
    "Already held by 'Hold popups until I leave'." no tooltip. `RecruitPopupQuietNow` segue a chave de instância.
  - Os textos dizem que o Call to Arms vira linha no chat.

## Testes

- `tools/popup-queue.lua`: segura em party/raid/pvp/arena/scenario/secreto; raidprompt abre dentro; ao sair
  (`PLAYER_ENTERING_WORLD`) abre na ordem, um por vez; fim de combate dentro não abre; chave desligada abre o
  que esperava.
- `tools/popup-gate.lua` (novo, roda no CI com os outros `tools/*.lua`): lê Core, Modules e UI e falha quando uma
  função que abre popup de evento/login é chamada fora da função passada a `ShowWhenClear`, salvo redesenho
  (`IsShown`) ou clique do jogador listado em `ALLOWED`; e falha com qualquer `StaticPopup_Show`.
- `tools/search-strip.lua`: "popup" abre Notifications (não Profile); "battleground" acha as chaves de instância.
- `tools/recruit-quiet-instance.lua`: com a chave de instância ligada, o recrutamento fica quieto dentro mesmo com
  a chave própria desligada; com as duas desligadas, abre.
- `tools/call-to-arms.lua`, `tools/settings-panel.lua`: ajustados ao novo comportamento e à nova aba.
- Strings novas nos 10 arquivos de `Locales/` (`tools/locales.lua`).

## Fora do escopo

- Diálogos que respondem a um clique (`GuildOS:ShowDialog`) não passam pela fila.
- O resumo de login ("Notices") continua em Profile.
