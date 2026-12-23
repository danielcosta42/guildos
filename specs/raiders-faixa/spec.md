# Raiders: faixa de nível e grupos por função (issue #684)

## Por quê

No Discord (max_morgan, sugestão 1581389968939421716; ley.zer concordou): os líderes de raide querem ver quem está
perto de poder raidar (nível 55–60), agrupado por função (Tank / Heal / DPS) com classe e spec, e quantos há de cada,
para ver a falta (poucos healers). Hoje Raide › Raiders lista só o nível máximo, em ordem alfabética. As funções por
personagem já existem (o próprio jogador ou o oficial, várias por pessoa = dual spec).

## O quê

Em Raide › Raiders, para todo membro (visão local, nada é enviado):

- **Nível**: botão "Nível: 60" com menu: só o nível máximo (padrão), os últimos 5 ou os últimos 10 níveis
  (`db.settings.raiderSpan`). Quem está abaixo do máximo mostra o nível ao lado do nome. O filtro de patentes dos
  oficiais continua valendo.
- **Agrupar por função** (ligado por padrão, `db.settings.raiderGroup`): títulos Tanks, Healers, DPS e, se houver,
  "Sem função ainda", cada um com a contagem; contagem 0 em vermelho. Quem joga duas funções aparece nas duas.
- Os blocos de KPI seguem a faixa e contam cada pessoa uma vez.

## Testes

`tools/raider-groups.lua`: faixas, texto do botão, filtro de patentes dentro da faixa, ordem dos grupos, dual role nos
dois, título vazio com 0 e a ligação no painel. `tools/raider-ranks.lua` segue passando.
