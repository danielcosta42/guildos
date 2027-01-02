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
- **Aprovação de um oficial** (desligada por padrão; uma chave da guilda na Sala dos Oficiais › Membros › Ausências):
  - com ela ligada, uma ausência só conta (exclusões, presença, dias offline, "Ausente até") depois que um oficial a
    aprova; até lá aparece na lista como "aguardando", e o perfil do membro diz isso;
  - a resposta é um registro à parte, `db.absenceOk[id] = { ok, from, to, by, at }`, no mesmo domínio com o ato `ok`; a
    chave vai no ato `cfg`. A ausência em si não muda: um addon anterior, o Discord e o site a leem como antes, e
    **o site ainda não sabe da aprovação**;
  - vale para os dias em que foi dada: voltar antes não pede outra, ficar mais pede. Só um oficial responde; a resposta
    mais nova vence;
  - ao ligar a chave, as que já estavam declaradas ficam aprovadas por quem a ligou; uma que terminou sem resposta fica
    30 dias na lista, para ser respondida;
  - as respostas e a chave vão a quem entra depois, junto com as ausências (`Absences:Backfill`, no login de alguém, no
    máximo a cada 10 minutos por oficial): um oficial que estava fora não vê como removível quem foi aprovado.
- **Um oficial registra pela pessoa** ("Adicionar uma para um membro"): mesmos limites, já aprovada, `by` é o oficial.
- **Dias offline:** os dias de uma ausência que conta saem dos dias offline nas ações em massa, nos presets e na
  Inatividade (`Absences:AwayDays`, cada dia uma vez), para quem volta atrasado não ser removido no primeiro dia. Por
  isso uma ausência fica guardada por um ano depois do fim, e não mais por 30 dias.
