# Release do addon só às segundas (issue #600)

## Por quê

Regra do Daniel (2026-12-15): o addon vai para as lojas só às segundas, a não ser que seja um hotfix
importante. O site publica quando precisar. Até aqui cada push em `main` rodava o release inteiro
(versão, CHANGELOG, tag `vX.Y.Z`, `publish.yml` para CurseForge, Wago e o GitHub Release do companion),
então merge era release e a regra dependia de ninguém fazer merge fora da segunda.

## O quê

`.github/workflows/release.yml` decide, pelo `tools/release_plan.py`, entre **beta**, **estável** ou nada:

1. **Push em `main`** → beta. Lint e harnesses rodam como antes; depois o job `beta` cria a tag
   `vX.Y.Z-beta.N` (X.Y.Z é a próxima estável, pelas mesmas regras de bump; N passa do maior beta dessa
   versão) e dispara nela `beta.yml` (pre-release do GitHub) e `publish.yml` (canal beta do CurseForge e
   do Wago, decisão do Daniel em 2026-12-15; o packager marca como beta a tag com "beta"). Em tag beta,
   `publish.yml` grava a versão do beta no TOC e em `GuildOS.VERSION` e troca o RELEASE_NOTES.md pelo que
   mudou desde a última estável. O companion nunca vê beta (o job do GitHub Release recusa tag com
   sufixo). Merge pode acontecer em qualquer dia.
   Os jobs `beta` rodam um por vez, na ordem em que os lints terminam, que pode não ser a dos merges. Um
   commit que já está dentro de uma versão publicada a partir de um commit posterior não gera beta: o número
   maior nunca leva código mais antigo (issue #716).
2. **Agendamento de segunda** (15:00 UTC, 12:00 em Brasília) → estável, se entrou algo em `main` desde a
   última estável (o commit de bump não conta). Sem nada novo, nada sai.
3. **`workflow_dispatch`** → estável numa segunda (horário de Brasília, UTC-3), sem motivo. Fora da
   segunda só com o campo **`hotfix_reason`**; sem ele o job `plan` falha com a regra na mensagem.
4. **Merge de PR com o label `hotfix`** → estável na hora, motivo "hotfix: PR #n: título".

**Versões (issue #622, pedido do Daniel):** a release de segunda sobe o **minor** (`2.16.14` → `2.17.0`;
breaking change sobe o major), o hotfix sobe o **patch** (`2.17.0` → `2.17.1`), e os betas entre as
segundas são da próxima semanal, contando da última estável: `2.17.0-beta.N`, e depois de `2.17.0` ou de
`2.17.1`, `2.18.0-beta.N`. Os primeiros betas saíram como `2.16.15-beta.1..5` antes dessa correção.

O motivo (ou "Monday release") vai na mensagem da tag anotada, no corpo do commit de versão e no resumo
da execução. Não vai para o RELEASE_NOTES.md, que é o que jogadores leem nas lojas e no jogo.

Uma tag criada com o token do job não dispara workflows, por isso `beta.yml` ganhou `workflow_dispatch`;
o job só roda numa ref de tag beta. Tag beta empurrada à mão continua funcionando.

## Fora do escopo

- O site (`guildos-web`), que publica quando precisar.

## Testes

- `tools/release_plan_test.py`: versão, número do beta, decisão por evento e dia (inclusive a virada de
  dia em Brasília), recusa sem motivo, motivo com quebra de linha, e o script rodando num repositório git.
- `tools/beta-workflow.py`: o gatilho e a condição de `beta.yml`, os jobs de `release.yml`, que o job beta
  dispara `beta.yml` e `publish.yml` na tag beta, e o carimbo de beta do `publish.yml` rodando de verdade.
