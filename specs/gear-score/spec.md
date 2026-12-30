# GuildOS Score no addon (issue #756)

## Por quê

O GuildOS tem uma nota própria de equipamento (guildos-web #1741, spec 180-a-nota-de-gear), grátis em todos os planos.
Decisão do Daniel (29/12/2026): a nota aparece também no addon, "nas tooltips e tudo mais", e tudo que for possível anda
junto com esse número; a janela de roll avisa se o item ajuda a nota.

## A regra

- A conta é a do site (`apps/web/lib/gear-score/rules.ts`): aproveitamento dos atributos x quantidade de equipamento,
  1000 = conjunto completo de item level 70 com os atributos perfeitos. **O mesmo equipamento dá a mesma nota nos dois.**
  Mudança na conta começa no site; aqui se regenera.
- Só WoW: Forever, só no nível máximo. Sem talentos lidos ou com menos de 8 peças mensuráveis não há nota: aparece "—"
  (ou nada, no tooltip), nunca zero.
- Os pesos de tanque valem para quem declarou tanque como primeira função, como no site.
- A nota do site pode vir da Armory, mais nova que os dados do addon: os números só batem para o mesmo equipamento.
- Na tela o nome é sempre "GuildOS Score": a regra de loot já usa a palavra "score".

## Os dados

- `Data/GearScoreForever.lua`, gerado por `python3 tools/gear_score.py ../guildos-web`; textos compactos, abertos sob demanda.
- `Modules/GearScore.lua`: a conta. A nota fica guardada pela tabela de equipamento da pessoa, então nunca envelhece.
  Listas são calculadas aos poucos (`Warm`, 2 ms por quadro) para não travar.
- `tools/gear-score.lua` confere 449 personagens com as notas que o site deu (`tools/gear-score-fixture.txt`).
- Fora do Lite.

## Fatias

1. **O jogador** (PR #757): tooltip de qualquer nível 60, coluna na lista de membros, cartão da linha, ficha do membro,
   opção em Configurações › Interface.
2. **O item**: ganho no tooltip do item, na janela de roll, nos candidatos da mesa de loot, no conselho, na wishlist e nas
   reservas do jogo.
3. **O grupo**: prontidão da raide, core, PUG, trial, exportação e `/gos score`.

## Fatia 1

- **Tooltip**: "GuildOS Score N" e "X% of the right stats for <spec>". Membro da guilda com GuildOS: pelos dados que o
  próprio cliente mandou. Qualquer outro: por inspeção, só com o mouse parado 0,3 s, fora de combate, sem a janela de
  inspeção aberta nem a varredura do grupo rodando, no máximo uma a cada 1,5 s. A resposta fica 10 min na memória; nada é
  salvo nem enviado. Desliga em Configurações › Interface.
- **Lista de membros**: coluna SCORE, ordenável, depois do iLVL. Quem já escolheu colunas não muda; ela está em Columns.
- **Ficha**: o número, o aproveitamento e, por atributo, quanto a pessoa tem e quanto seria o perfeito, com o que não pôde
  ser medido escrito embaixo.

## Fatia 2

- **Ganho** (`GearScore:Gain`): a nota da pessoa com o item no lugar, menos a nota de agora, no melhor dos lugares em que ele
  cabe. O encantamento que já estava ali passa para o item novo (outro tipo de arma: o melhor do lugar). Uma arma de duas
  mãos tira a mão esquerda. É a mesma nota que a pessoa teria vestindo o item (`tools/gear-score.lua` confere).
- **Sem número**: item que a classe não usa, já vestido ou fora da base (nada é dito); de uma mão para quem segura arma de duas
  ("depends on what goes in your other hand"); atributos aleatórios. Item com efeito mostra o número e avisa que o efeito
  fica de fora.
- **Onde**: tooltip de item (opção própria em Configurações › Interface, ligada por padrão, sem precisar de Shift), janela de
  roll, coluna na mesa do master looter e dica da linha, dica do candidato no conselho, wishlist e seletor de reservas.
  Na janela de roll, "You wear" mostra a peça do lugar em que a nota poria o item, e o que não tem número diz por quê
  ("not for your class", "you already wear it", "this item is not measured yet"); o item level de outra classe fica cinza.
- O ganho dos outros usa o equipamento que o cliente deles mandou; sem GuildOS, "-".
- **É só informação**: não muda a ordem da regra de loot.
- O conselho por troca (`TradeCouncil`) é só do retail, onde não há nota: fica de fora.

## Fatia 3

- **Coluna Score**: Raiders, membros do core, prontidão da raide e trials (na trial, com a diferença desde o começo, contada
  do primeiro registro que tem nota). Sem nota, "-". A nota não muda o estado de prontidão.
- **"Do I know this pug?"**: nota de cada um do grupo. Quem é da guilda, pelos dados que já temos; os outros, por inspect, um a
  cada 1,6 s, só com a janela aberta e fora de combate, no máximo três tentativas cada um ("..." enquanto espera, "-" quando não há nota); vale por 10 minutos e não é salvo.
- **Ficha do membro**: na trial, a nota no começo e agora.
- **Exportação** (lista de membros): `GuildOSScore` é a última coluna, para nenhuma outra mudar de lugar.
- **`/gos score [nome]`**: a nota, o encaixe e os três atributos que mais somariam.

## Limites conhecidos

- Nada disto foi testado no jogo: a leitura de talentos de quem é inspecionado depende do que o cliente do Forever entrega;
  se ele não entregar, a linha não aparece.
- A nota não foi comparada com logs de DPS.
