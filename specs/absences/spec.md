# A ausência declarada (guildos-web#1400)

A regra, o fio e o encontro das cópias são os da spec 154 do site (`specs/154-a-ausencia-declarada.md` em
guildos-web). Aqui, o que o addon faz.

- **O registro** (`Modules/Absences.lua`, `db.absences[id]`): de um dia a outro, em UTC, no máximo 60 dias
  contando os dois. O membro declara pelo perfil (Configurações › Perfil › Ausência): De, Até e um motivo
  opcional, que só os oficiais leem no guildos.me. "Voltei" a encerra e "Renovar" faz outra a partir do dia
  seguinte, do mesmo tamanho.
- **Três escritores** (o site, o `/ausencia` e o addon). Duas cópias da mesma ausência (`id`) se encontram
  pela mudança mais nova, e no empate pela encerrada. Uma encerrada por oficial só é desfeita pela cópia de
  um oficial.
- **De onde vêm as cópias:**
  - deste cliente;
  - da guilda, pelo domínio `absence` (GUILD), onde um membro escreve só pelos próprios personagens e um
    oficial por qualquer um. Nunca com o motivo;
  - do site, no GOSGILD1 (`absences`, `CompanionImport:Absences`), também sem motivo.
- **O que sobe:**
  - `GOSCOMP1.absences` leva o que o cliente guarda, com os campos que a porta do site aceita
    (`tools/absences.lua` confere com os exemplos do site);
  - o pacote do próprio personagem leva só as dele, com o motivo que ele escreveu.
- **Enquanto ela corre** (do primeiro dia 00:00 UTC ao fim do último, ou até `endedAt`, e acaba sozinha,
  offline também):
  - fica fora da remoção e do rebaixamento nas ações em massa (`m.away`, como `m.safe`);
  - fica fora dos presets "Purge inactive" e "Trial cleanup" e da lista de Inatividade;
  - promover continua.
- **Presença:** uma lockout que conta, à qual a pessoa não foi e cuja primeira gravação começou dentro de
  uma ausência dela, sai do denominador dela (`RaidTracker:ExcusedLockouts`). Sem ausência, a conta é a de
  antes.
- **Oficiais:**
  - a coluna "Ausente" no roster ("Ausente até <data>");
  - a Sala dos Oficiais › Membros › Ausências, com "Encerrar agora" atrás de uma confirmação.
