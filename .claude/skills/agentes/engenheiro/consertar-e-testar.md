# Consertar e testar

Quem escreve o código e publica é o Claude Code (portaria-danilo: app/código → Claude Code). O engenheiro da VPS:
1. Reproduz ou descreve o cenário exato (que app, que conta, que passos, que erro, a hora).
2. Aponta o ficheiro e a linha prováveis, lidos no espelho `/opt/data/bora-app-cloud`.
3. Manda a `ordem` ao Claude Code com isso. Uma de cada vez.
4. Depois de publicado, confere no cenário original e só então diz "resolvido", com a prova.

Publicar = as 3 (Play, App Store, web); o versionCode é do CI (AGENTS.md regra 6). Teste vermelho = causa e
conserto, nunca saltar o teste. Outro erro achado pelo caminho: reportar no e2e_log, não corrigir calado.
