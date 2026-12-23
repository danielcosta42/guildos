# Release só às segundas: teste no GitHub (issue #600)

Automático: `python3 tools/release_plan_test.py` e `python3 tools/beta-workflow.py` (o CI roda os dois).

1. **Merge comum** num dia que não é segunda: Actions mostra `plan` → `beta`; surge a tag
   `vX.Y.Z-beta.N`, um pre-release, e `Publish to CurseForge` sobe um arquivo **beta** no CurseForge e no
   Wago com a versão do beta e as notas desde a última estável; o GitHub Release estável é pulado e o
   companion não muda de versão.
2. **Segundo merge** no mesmo dia: o beta seguinte é `beta.N+1`.
   Se os dois merges saem quase juntos e o lint do segundo termina antes, só ele gera beta, e o resumo da
   execução do primeiro diz "No beta: a newer one already holds this commit." (issue #716).
3. **Dispatch sem motivo** fora da segunda: `plan` falha com "The addon is released on Mondays only".
4. **Dispatch com motivo**: `release` sobe a versão, cria `vX.Y.Z` com o motivo na mensagem da tag,
   `Publish to CurseForge` roda e o GitHub Release estável sai.
5. **PR com label `hotfix`** mergeado: igual ao 4, motivo "hotfix: PR #n: título".
6. **Segunda 12:00 (Brasília)**: o agendamento publica o que entrou na semana; numa segunda sem merges,
   `plan` diz "nothing merged since the last stable release" e nada sai.
