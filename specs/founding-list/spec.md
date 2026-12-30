# A lista de fundadores que o GM editou no site (issue #744, site guildos-web#1707)

## Por quê
O jogo não diz quando alguém entrou na guilda. A data sugerida é o dia em que o Guild OS viu o roster pela primeira
vez, então numa guilda que o ligou tarde quase todo mundo cai nos 14 dias e ganha o selo. No site o GM edita a lista;
aqui o selo segue essa lista.

## O quê
- O bloco do site traz `founding.list = { closedAt, off = {...} }` ou `{ closedAt, only = {...} }` (o menor dos dois).
  Guardado em `db.founding.list` como conjunto de chaves deste cliente. Malformado, ou com mais de 1000 nomes: ignorado,
  e a fundação continua valendo.
- Com lista: `only` diz quem é fundador; `off` tira o selo de quem está nela, e quem entrou depois de `closedAt` não é
  fundador. O rank 0 e as inclusões à mão (`manual`) são sempre. Quem saiu da guilda e voltou continua sem o selo.
- O cliente do GM passa a lista à guilda junto da fundação (`founding`/`set`). Uma data corrigida no jogo mantém a lista.
- Uma fundação mais nova do site, sem lista, volta aos 14 dias ("Voltar à lista automática").
- O mesmo registro (mesma hora e revisão) é aceito de novo quando traz uma lista e este cliente não tem nenhuma: a 2.18
  guardou o registro e jogou a lista fora.
- Com lista, o resumo de login não fala da janela nem de quem entrou nela; o aniversário continua.

## Limite
A lista só chega ao jogo pelo companion do GM (ou do próprio membro). Um GM numa versão anterior repassa a fundação sem
a lista.

## Teste
`tools/founding.lua`, última seção.
