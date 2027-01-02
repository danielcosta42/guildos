# Um número de presença só (issue #795)

yazrakh (Discord, 01/01/2027): 100% em Members > List, 63% (5/8) em Raids > Sessions, 70% (3/4) no jogo de um amigo.

## Regra

- A presença é por core. As noites sem core são um grupo à parte ("no group").
- **Members > List e a ficha** mostram o core em que a pessoa tem mais noites que contam (#134). Empate: o nome que vem
  primeiro em ordem alfabética, como no site.
- **O card ao passar o mouse** na lista diz de que core é o número e quantas noites, e dá uma linha para cada outro core
  da pessoa. São as mesmas linhas de Raids > Sessions.
- O "x/y" ao lado da porcentagem já vem sem as noites que uma ausência justifica.
- Uma raide da semana (lockout) é julgada inteira: o maior tamanho e a foto com mais gente entre as gravações, tanto na
  conta das noites quanto na de cada jogador. Igual ao site.
- Quando a presença muda, a lista aberta é redesenhada.

Toda tela lê `RaidTracker:AttendanceFigure` / `AttendanceFigures` / `AttendanceLine`.

## Fica de fora

- O jogo de quem não é oficial só conhece as noites que ele mesmo gravou: lá o número continua diferente.
- Atraso e saída antes do fim não viajam entre oficiais: a noite recebida de outro oficial vale 100.
- Contar da entrada na guilda e tirar o "10+": o site usa a mesma regra, então muda nos dois juntos.

## Testes

`tools/attendance-figure.lua`.
