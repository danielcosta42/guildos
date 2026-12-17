# Importar do softres.it (issue #652)

## Por quê

Um jogador (Discord, addon 2.26.14, cliente alemão) não conseguiu importar nem o export Gargul nem o CSV do
softres.it, e a janela de importação tinha o texto ilegível.

- O CSV do softres.it hoje começa com cabeçalho e colunas que mudam: a API manda
  `Item,ItemId,From,Name,Class,Spec,Note,Plus,Date`; o diálogo de export usa os nomes de exibição
  (`Item Name,Item ID,From,Raider Name,Raider Class,Raider Spec,Raider Note,Extra Reserves,Date`), em qualquer
  ordem, com colunas que a pessoa tira, e valores entre aspas. O addon só reconhecia CSV que começasse por
  `ItemId,` (ou por número); o resto ia para o caminho Gargul e falhava com "decompression failed".
- O export Gargul lista cada reserva como objeto `{ "id": 12345, ... }` (o Gargul lê `Item.id`). O addon lia o
  objeto como número, descartava todas as soft reserves e só ficavam as hard reserves.
- A janela usa a moldura `.fw` (#449), mas punha título e dica à mão em y -10/-28, embaixo da faixa do cabeçalho.

## O quê

- **Detecção**: texto com vírgula é CSV (a regra do Gargul; base64 nunca tem vírgula); o resto é Gargul.
- **CSV**: colunas achadas pelo nome do cabeçalho, sem diferenciar maiúsculas: `ItemId`/`Item ID`,
  `Name`/`Raider Name`, `Class`/`Raider Class`, `Note`/`Raider Note`, `Plus`/`Extra Reserves`. Campos entre aspas
  (vírgula dentro, `""` = `"`). Sem cabeçalho reconhecível (sem coluna de item), a linha é lida na ordem antiga
  `ItemId,Name,Class,Note,Plus`. CSV sem nenhuma reserva válida é recusado com mensagem dizendo quais colunas
  exportar, e nada é salvo.
- **Gargul**: cada item da reserva é `{id=...}` ou o id puro; `plusOnes` aceita número ou texto, nunca negativo.
- **Janelas de colar/copiar** (importar SoftRes, roster do site, export): título via `UI:CreateTitle` (no
  cabeçalho), dica logo abaixo de `Kit.HEADER_H`, quebrando linha na largura da janela; a área de texto começa
  abaixo da dica.

## Testes

`tools/softres-import.lua`: Gargul com objetos e com ids puros, CSV da API, CSV do diálogo reordenado e com
aspas, cabeçalho antigo, sem cabeçalho, e recusa de CSV sem coluna de item ou sem reservas.
