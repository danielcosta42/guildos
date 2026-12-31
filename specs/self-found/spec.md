# Self-Found (issue #788)

Os reinos Hardcore do WoW: Forever (4/02/2027) deixam o personagem ser **Self-Found**. O GuildOS oferecia a ele o que o
jogo recusa. Pedido do Daniel (31/12): adaptar antes da abertura.

## O que o jogo faz

Do anúncio oficial (news.blizzard.com 24319210) e do código da interface do teste (Gethe/wow-ui-source `forever_ptr`,
1.60.2.71567). Nada disto foi testado em jogo: os reinos ainda não existem.

- Escolhido na criação do personagem; dá para desligar num Apprentice Watcher e nunca volta.
- Sem leilão, sem correio de outros jogadores, sem troca nenhuma (nem item, nem encantamento) e sem banco da guilda
  (`ERR_GUILD_BANK_SELF_FOUND`).
- **Loot de raide**: nem o anúncio nem o código abrem exceção para o prazo de trade. O item só chega a um Self-Found
  pelo corpo aberto (`GiveMasterLoot`).
- Cliente: `C_GameRules.IsSelfFoundAllowed()`, `C_PlayerInfo.IsSelfFoundActive()` (eu),
  `C_PlayerInfo.IsUnitSelfFound(unit)` (quem está perto).

## Quem é Self-Found

`GuildOS.SelfFound` (`Modules/SelfFound.lua`, também no Lite): eu pelo cliente; quem está no grupo pelo cliente; os
outros pelo que o addon deles contou (`selfFound` no registro do membro). O campo só é enviado e exportado onde o jogo
tem Self-Found: nos outros reinos e jogos nada muda, nem um byte. `false` também vai, para a marca sair de quem desligou.

## Comportamento

Cada recusa diz o motivo.

| Onde | Eu sou Self-Found | O outro é Self-Found |
|---|---|---|
| Encomendas de craft | não encomenda nem aceita; as abertas não aparecem nem avisam; uma enviada a mim só pode ser recusada; as três listas vazias e a ficha da receita dizem o motivo | não recebe encomenda; se todos os crafters forem, o envio fica desligado |
| Quem fabrica (receita, busca, tooltip, `/gos craft`) | sem botão de encomendar | marcado "Self-Found" em linha própria, que nome longo não corta, por último, sem botão |
| Lista de compras | a lista e o painel do vendedor ficam; o do leilão não abre; não cita o banco da guilda | |
| Wanted | a tela diz o motivo no lugar do convite; não publica, não envia, não é avisado | não se envia a ele |
| Banco da guilda | não faz pedido | |
| Master Looter | aviso ao abrir o primeiro corpo; não rola item da bolsa; não entrega por trade | entrega pelo corpo normal; por trade é recusada e nada é gravado nem cobrado; fora das rolagens de item da bolsa |
| Banco e disenchanter do loot | | aviso ao escolher um Self-Found |
| Ficha do membro | "Self-Found" na linha extra | igual |

Os artesãos aliados vêm do site, que já deixa os Self-Found de fora (guildos-web).

## Fora

- Marca na linha do roster do addon: só na ficha.
- Presentes do Winter Veil: o próximo é em 12/2027.
- Freelance Crafting (o NPC que paga crafts a Self-Found): na thread da 1.60.2.

## Testes

`tools/self-found.lua`: quem é, cada recusa acima, e um cliente sem Self-Found igual ao de antes.
