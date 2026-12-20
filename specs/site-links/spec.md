# Os endereços do site levam a origem (#624)

O guildos.me grava o primeiro canal que trouxe cada guilda (guildos-web#1438, specs/157 de lá). Todo endereço do
guildos.me que o addon entrega para copiar (botões Copiar, caixas de exportação, Configurações › Links e Ajuda, o
começo, a sala de Cores, a regra de loot, o localizador de guildas) termina em `?utm_source=addon`, para a visita contar
como vinda do addon.

- Só o endereço que a pessoa copia. Uma frase que só cita guildos.me fica como está (nenhuma mudança em Locales).
- Nada mais muda: os mesmos botões, as mesmas páginas.
- Os testes em `tools/` conferem o endereço exato com a marca.
