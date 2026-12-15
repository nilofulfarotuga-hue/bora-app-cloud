# As mudanças da semana (no máximo 5)

Cada mudança tem: o erro ou o número que resolve (com o valor de partida), o que muda (ficheiro, skill, página),
como se prova na semana seguinte e como se desfaz. Pelo menos 1 das 5 **corta ou junta algo velho**: uma skill
duplicada (ex.: duas que fazem o mesmo), uma regra ultrapassada (ex.: o reembolso 80/20 que acabou a 31/10), uma
rotina ou relatório que ninguém lê, um agente arquivado que ainda gasta.

Ordem de escolha: 1) correções repetidas do Danilo; 2) o número do placar que mais piorou; 3) a causa com mais
casos; 4) uma novidade do radar que resolve uma destas.

Como se faz:
- **Zona verde** (skills, almas dos agentes, checklists, páginas do livro, textos, rotinas sem dinheiro): faz-se num
  ramo `ai/AAAA-MM-DD-melhoria-semanal`, pedido de revisão, Juiz (`juiz-revisor`) e `skills-doctor` verdes, e
  publica-se com `node .claude/tools/publicar/publicar-pedido.mjs <número>`. Código só com teste.
- **Zona vermelha** (dinheiro, preços, comissões, ganhos, Stripe, tokens, carteiras, dispatch, RLS, zonas
  protegidas): só proposta em `melhoria-semanal-propostas`.
- Skills: o `evolution-engine` propõe criar, reescrever, juntar ou arquivar; esta skill só deixa entrar 5 por semana.

Conferência (semana seguinte, passo 1): o número que a mudança prometia melhorar melhorou? Não melhorou e não
piorou: fica e diz-se. Piorou: desfaz-se e escreve-se porquê no histórico.
