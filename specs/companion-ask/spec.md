# Ligar o envio do roster: a pergunta única (#758)

Par do guildos-web#1761: a guilda entrava no site, instalava o companion, e o roster nunca chegava, porque o envio está
desligado no jogo até alguém digitar `/gos web on`, e nada no jogo dizia isso. Quem ligava dava `/reload` logo em
seguida, antes de o export ficar pronto, e nada subia.

- **O padrão continua desligado.** Ligado para todos, cada membro montaria o arquivo da guilda. A pergunta é do oficial.
- **Quem é perguntado** (`Modules/CompanionAsk.lua`, `Ask:Due`): oficial, envio desligado, nunca respondeu, com o companion
  neste computador (o inbox traz blocos dele) e o site ainda sem o roster da guilda (o ack não conta membro). Membro nunca.
  Mais estreito que a issue de propósito: quem não usa o site não recebe pergunta sobre ele.
- **Uma vez.** 25 s depois do login, pela fila de popups (`ShowWhenClear`). "Turn on" liga; "No thanks" ou Esc guarda a
  resposta e diz como ligar depois. Mexer na chave à mão também é resposta (`settings.companionAsked`). Enter não
  responde (`noEnter`): a janela abre sozinha e o jogador pode estar mandando uma mensagem no chat.
- **Quando dar /reload.** Ligar começa o preparo na hora (antes esperava até um minuto) e o chat diz para aguardar;
  quando o export fica pronto, uma linha diz para digitar `/reload`. Cada uma sai uma vez.
- **`/gos web`** com o envio ligado diz também se há export pronto. "Publish now" fica apagado, com o motivo, enquanto não
  há o que gravar: antes recarregava e não mandava nada.
- **Limite:** quem desligou à mão antes desta versão não deixou marca, e pode ser perguntado uma vez.
- Vale também no Lite.

Teste: `tools/companion-ask.lua`.
