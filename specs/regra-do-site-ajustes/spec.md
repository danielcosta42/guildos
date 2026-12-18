# Ajustes do saque com a regra do site (issue #660)

## Problema
Core com regra de saque vinda do guildos.me (ex.: EPGP): Saque › Regra mostrava só "Modelo: …". O card de ajustes inteiro sumia (`not siteRule`), inclusive o **Desencantador** e o **personagem do banco**, que o site não envia nem tem. O oficial não tinha onde definir o desencantador.

## Comportamento
- Oficial, com regra do site em vigor (core do Discord ou regra da guilda no site): card "2 · Ajustes do saque" com a nota "A regra do site decide quem leva cada item. Estes ajustes ficam aqui, no jogo." e os campos que o site não decide:
  - Duração da rolagem, só quando a regra do site não traz `time`;
  - Anunciar o saque ao abrir a janela; o addon do ML sorteia as rolagens;
  - Limiar de raridade; Desencantador; Personagem do banco.
- Ficam escondidos (a regra decide): presença mínima, desempates (presença, recebidos), conselho por lista de desejos, lance mínimo/tempo de DKP, respostas, exceções.
- Membro: sem card de ajustes (igual antes). Sem regra do site: igual antes.
- Os valores ficam por core (`core.lootMaster`), como sempre.

## Teste
`tools/loot-cores.lua`: campos presentes/ausentes com regra do site, duração some quando a regra tem `time`, desencantador salvo no core, membro sem campos.
