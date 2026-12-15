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
   versão) e dispara `beta.yml` nela. `beta.yml` faz o pre-release do GitHub. Nunca lojas, nunca companion
   (`publish.yml` já recusa tag com sufixo). Merge pode acontecer em qualquer dia.
2. **Agendamento de segunda** (15:00 UTC, 12:00 em Brasília) → estável, se entrou algo em `main` desde a
   última estável (o commit de bump não conta). Sem nada novo, nada sai.
3. **`workflow_dispatch`** → estável numa segunda (horário de Brasília, UTC-3), sem motivo. Fora da
   segunda só com o campo **`hotfix_reason`**; sem ele o job `plan` falha com a regra na mensagem.
4. **Merge de PR com o label `hotfix`** → estável na hora, motivo "hotfix: PR #n: título".

O motivo (ou "Monday release") vai na mensagem da tag anotada, no corpo do commit de versão e no resumo
da execução. Não vai para o RELEASE_NOTES.md, que é o que jogadores leem nas lojas e no jogo.

Uma tag criada com o token do job não dispara workflows, por isso `beta.yml` ganhou `workflow_dispatch`;
o job só roda numa ref de tag beta. Tag beta empurrada à mão continua funcionando.

## Fora do escopo

- Beta nos canais beta do CurseForge/Wago (pergunta aberta para o Daniel).
- O site (`guildos-web`), que publica quando precisar.

## Testes

- `tools/release_plan_test.py`: versão, número do beta, decisão por evento e dia (inclusive a virada de
  dia em Brasília), recusa sem motivo, motivo com quebra de linha, e o script rodando num repositório git.
- `tools/beta-workflow.py`: o gatilho e a condição de `beta.yml`, os jobs de `release.yml` e que só o job
  estável dispara `publish.yml`.
