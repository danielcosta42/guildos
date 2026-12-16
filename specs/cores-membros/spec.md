# Cores criados no jogo chegam aos membros (#642)

## Problema
Relato no Discord (siegedave): os membros não veem os cores que os oficiais criaram no jogo, nem depois de sync,
/reload e relog. Por desenho (#293) um core do jogo fica só no cliente de quem criou. O backfill de login
(`CoreManager:BackfillDiscord`) só mandava cores do Discord, e um core do jogo só ia à guilda no `update` de uma
edição de roster, para quem estava online. Guilda sem o bot do Discord não tinha outro caminho.

## Decisão
- O oficial manda a lista inteira dos seus cores do jogo (`core.roster`, ação `gameList`: nome, tamanho, membros com
  `name/class/role/note/status`) no backfill de login e 2 s depois de criar, renomear, apagar, mudar o tamanho ou
  mexer no roster (uma só mensagem para uma rajada).
- Só membros aplicam, como cópia só leitura marcada com o oficial (`mirrorOf`). A lista de um oficial substitui as
  cópias dele: core que ele não manda mais some, se a cópia foi feita por uma lista (`mirrorMade`); um core que o
  membro já tinha só perde a marca.
- Nunca mexe em core do Discord nem em cópia de outro oficial. Oficial ignora a lista (oficiais seguem com os seus,
  #293/#170). Uma cópia nunca é reenviada, nem se o membro virar oficial.
- Cliente antigo ignora a ação (não tem `coreName`).
- A mensagem ao criar core no jogo diz que os membros veem; outros oficiais e o site só pelo /core no Discord.

## Aceite
- Membro que loga depois recebe os cores do jogo de um oficial online.
- Criar, renomear, apagar, tamanho e roster atualizam os membros online.
- Testes: tools/core-members.lua (TBC e Forever); luacheck e todos os tools/*.lua.
