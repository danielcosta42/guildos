# Falar com os oficiais: ticket pelo jogo (#700)

Parte 2 de guildos-web#1626 (pedido de max_morgan no Discord, sugestão 1580935060897538068). Grátis.

## O que o membro faz
- Configurações › Perfil › "Ask the officers": escolhe o tipo (Question, Concern, Idea), escreve assunto (até 100
  caracteres) e mensagem (até 1500, até 30 linhas) e clica "Send to the officers". `/gos ticket` abre essa seção.
- O ticket fica guardado nos dados desta guilda por 2 dias e sobe no próximo export do companion (GOSCOMP1 `tickets`).
- A resposta dos oficiais chega por DM do bot do GuildOS no Discord. Nada volta para o jogo.
- Para chegar, o personagem precisa estar ligado ao Discord da pessoa no guildos.me (o site só aceita personagens de
  quem envia).

## Regras
- Recusas no addon, com texto: sem guilda, tipo inválido, sem assunto, sem mensagem, 5 tickets nos últimos 2 dias.
- O texto é limpo como o site guarda: escapes do jogo removidos (cores, links viram o texto, texturas), `||` vira `|`,
  caracteres de controle removidos, corte por caractere UTF-8.
- O addon não sabe o que já subiu, por isso não existe "desfazer": no Discord, os oficiais fecham o ticket.
- Nenhum envio pelo canal do addon na guilda: o ticket é só entre o membro e os oficiais.

## Fio (GOSCOMP1)
`tickets: [{ id: "g:…", key, kind, subject, body, at, locale }]`, no export de oficial e no pacote do próprio membro.
`locale` é o idioma do jogo no formato do Discord (ptBR → pt-BR; itIT → en-US, que o site não tem). O site conta cada
`id` uma vez por guilda (guildos-web#1646).

## Testes
`tools/tickets.lua` (regras, limpeza, export, fiação). Orçamento de frames de Configurações: 100 (91 medido).
