# Os caídos do Hardcore (issue #786)

A regra, o fio e o encontro das cópias são os da spec 208 do site (`specs/208-os-caidos-do-hardcore.md` em
guildos-web). Aqui, o que o addon faz. Fora de um reino Hardcore (`Compat.IsHardcore`) nada disto existe.

- **Por que existe:** a morte no Hardcore é para sempre. O personagem fica na guilda como fantasma, e a lista da
  guilda do jogo não diz que ele morreu.
- **O registro** (`Modules/Fallen.lua`, `db.fallen[key]`): um por personagem, `{ key, at, changedAt, by, how, level?,
  undone? }`, em segundos, e o `guid` que só este cliente guarda.
- **Como se fica sabendo:**
  - o próprio jogo do jogador: `PLAYER_DEAD`, ou fantasma ao entrar (`self`);
  - o aviso de morte do jogo, `HARDCORE_DEATHS`, só para quem está na lista da guilda (`heard`). Ouvido por um
    membro, fica no cliente dele; ouvido por um oficial, vai para a guilda;
  - um oficial, pelo menu do roster, com confirmação (`officer`);
  - o site, pelo perfil da Blizzard, no GOSGILD1 (`armory`).
- **Como se desfaz:**
  - o próprio cliente, vendo o personagem vivo, menos quando a marca é de um oficial;
  - um oficial, pelo menu, com confirmação;
  - um personagem novo com o mesmo nome: outro GUID ou, sem os dois GUIDs, nível menor que o da morte, passada 1
    hora dela (`reborn`, no cliente de um oficial).
- **Encontro de cópias:** vale a mudança mais nova, e no empate a desfeita. Uma desfeita só volta a ser morte pela mão
  de um oficial ou por uma morte depois dela. A marca de um oficial só cede à palavra de um oficial (ou a um personagem
  novo com o mesmo nome): vale de quem é a palavra (`how`), não quem a repassa, e a cópia de um membro é sempre `self`.
  Se dois clientes receberem a marca do oficial e um desfazer do jogador em ordens diferentes, ficam diferentes até um
  oficial marcar ou desfazer de novo.
- **Pela guilda:** domínio `fallen`, só no canal GUILD. Um membro fala só pelos próprios personagens.
- **O que muda para quem caiu:**
  - o roster diz "Fell on <data>" na coluna Ausente e na dica; com a janela estreita, que esconde a Ausente, a palavra
    "Fallen" vai na coluna Visto por último;
  - fica fora dos convites de raide (Raid Tools, "Invite all" do core e o botão de iniciar a raide do site), que dizem
    quem ficou de fora;
  - no core aparece como "Fallen" (na coluna Lugar ou, sem espaço para ela, ao lado do nome) e a vaga dele volta a contar como aberta;
  - sai das sugestões de promoção.
  - O histórico (presença, loot, pontos) não muda, e ninguém é removido da guilda.
- **O que sobe:** `GOSCOMP1.fallen`, sem o `guid`; o pacote do próprio personagem leva só os dele.

## A conferir no jogo (Hardcore abre em 04/02/2027)

Nada disto foi visto num reino Hardcore de verdade:

- `C_GameRules.IsHardcoreActive` responde verdadeiro no Forever Hardcore;
- `HARDCORE_DEATHS` chega com as opções padrão de aviso (`hardcoreDeathAlertType`, `hardcoreDeathChatType`) e com o nome
  em link. O addon não mexe nessas opções. Se não chegar, a morte ainda é marcada pelo cliente do próprio jogador, pelo
  oficial e pelo site;
- o fantasma continua na lista da guilda com o mesmo GUID e nível.

## Testes

`tools/fallen.lua` (regra, morte própria, aviso, guilda, personagem novo, convites, core, Compat).
