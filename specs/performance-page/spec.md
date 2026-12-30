# Configurações › Performance (issue #753)

## Por quê
Daniel, 29/12: "podemos colocar essa probe em uma tela dentro das configs do addon? mostrando o consumo em tempo real e
os maiores picos? fica mais fácil pra reportar algo". Hoje são dois comandos (`/gos debug spikes`, `/gos debug perf`),
linhas no chat e um print.

## A página (`UI/PerfPanel.lua`, no formulário de `UI/SettingsPanel.lua`), para membros e oficiais
| Cartão | O que tem |
|---|---|
| Usage now | ms por quadro agora, média, pior quadro, memória; o último minuto em barras (o pior quadro de cada segundo); quantos quadros passaram de 10, 50 e 100 ms |
| Report a problem | os três passos, Copy the report e o Discord |
| Biggest spikes | a chave do gravador (a mesma do comando: vale já e nos próximos logins), as chamadas mais lentas e Clear the list |
| Last login | quanto o GuildOS levou para carregar, ler os dados, no login e ao entrar no mundo |

## Regras
- Os números "Usage now" são do medidor do próprio jogo (`C_AddOnProfiler`, só pelo Compat). Sem ele, as barras mostram
  o que o gravador mede (`Spikes.total`, só a chamada de fora, para não contar duas vezes) e a página diz isso.
- Só mede com a página aberta: um OnUpdate num frame filho dela, que o jogo não roda escondido. É um frame do jogo, não
  um contado, então o gravador não mede a própria tela. Redesenha uma vez por segundo, sem criar nada.
- A memória é lida só ao abrir: para responder, o jogo soma todos os addons.
- O relatório não leva nomes nem chat: versão, jogo, idioma, onde está (tipo de instância), tamanho do grupo e da
  guilda, o minuto, as linhas do gravador e as do `/gos debug perf`.
- O relatório vem antes dos picos: em uma coluna, o botão fica dentro da janela ao abrir.
- Cor nunca sozinha: a altura da barra, o número e o texto dizem o mesmo.

## Não muda
Os comandos, o que o gravador mede e a correção da travada do export (outra tarefa). GuildOS Lite não tem a página.

## Testes
`tools/perf-panel.lua`, `tools/settings-panel.lua`, `tools/commands-in-ui.lua`, `tools/locales.lua`.
