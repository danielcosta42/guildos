# Sync dos membros: prefixo recusado ou ausente (#664)

## Problema
Relato no Discord (beta, WoW: Forever, guilda Contrapuntal): no cliente do oficial, Sala dos Oficiais › Sem GuildOS lista dois personagens que rodam o addon beta, e o rodapé diz "not synced yet" depois de qualquer Sync. No cliente da outra jogadora o Sync funciona (ela guarda os dados do oficial).

"not synced yet" = `Agora:LastSync()` nil = nenhum broadcast de membro foi guardado naquele cliente, de ninguém. O caminho de recepção, rodado com nomes do Forever (remetente `Taizara-Skragbane`, receptor oficial `Brakk Shamann`), guarda os dados e marca a jogadora como tendo GuildOS. Então a lógica está certa; naquele cliente nenhuma mensagem do GuildOS chega, ou todas caem.

Uma causa silenciosa: `Compat.RegisterAddonPrefix` ignorava a resposta do jogo. Quando o cliente recusa o prefixo (`MaxPrefixes`: todos os addons juntos já registraram o máximo), nada do GuildOS é recebido e nada avisa.

## Comportamento
1. No carregamento, `GuildOS:RegisterSyncPrefix()` lê a resposta (`Compat.PrefixRefusal`). Recusa: registrada em `/guildos errors` e dita uma vez por sessão no chat, com o que fazer (desligar addons e /reload, no caso `max`).
2. Um Sync em que nada chegou consulta `C_ChatInfo.IsAddonMessagePrefixRegistered` (`Compat.PrefixRegistered`). Prefixo ausente: registra de novo e diz "GuildOS was not listening... press Sync again" no lugar da dica genérica.
3. Prefixo presente e nada chegou: a dica genérica continua e aponta também Sala dos Oficiais › Auditoria de dados (recebido / guardado / descartado na sessão), para separar "nada chegou" de "chegou e caiu".
4. Cliente que não sabe responder: dica genérica.

## Testes
`tools/sync-prefix.lua` (15 checks). `tools/compat-core.lua` segue vendo o registro em Core.lua.

## Fora do escopo
Se o relato tiver outra causa (mensagens descartadas, envio da outra jogadora falhando), os contadores da Auditoria de dados e `/guildos errors` dos dois lados dizem qual; o próximo passo sai deles.
