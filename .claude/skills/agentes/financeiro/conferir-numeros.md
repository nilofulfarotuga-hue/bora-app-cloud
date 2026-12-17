# conferir-numeros — nenhum número sai para o Hugo sem SELECT

Regra do Danilo (prova material): "feito" só com SELECT, log, ficheiro ou captura. Para o financeiro: cada número que
entra num texto para o contabilista (ou para o Danilo) tem o SELECT que o produziu guardado no e2e_log (fluxo
`financeiro`, passo `<assunto>-sql`, estado `info`, detalhe = a consulta e o resultado). Sem isso o número não sai.

Como:
1. Antes de escrever o texto, correr todos os SELECTs pela porta (`hermes_porta_sql_ler`, uma instrução por chamada,
   statement_timeout 5 s, sem count(*) sobre tabelas inteiras: filtrar sempre pelo mês).
2. Guardar cada par (consulta, resultado) no e2e_log. Um SELECT por número ou um que devolva a linha inteira.
3. Escrever o texto só com os valores devolvidos; arredondar a 2 casas, vírgula decimal, € depois do número (ex.:
   "380,45 €").
4. Somas: a soma dos blocos bate com o total? Se não bater em mais de 0,01 €, o texto diz "POR CONFIRMAR" e a diferença
   vai ao Emerson com os dois SELECTs.
5. Nomes: cada prestador confere-se contra a tabela de origem (drivers, cleaning_professionals); grafia igual à da
   tabela. NIF e IBAN nunca vão para o livro em claro: ficam no e2e_log (detalhe) e no ficheiro para o Hugo.

Fontes por tema (as mesmas do email de dia 1 de fecho@boraguarda.com):
- Receita própria do mês: `fecho_mensal_contabilista_log` (resumo) ou a Edge fecho-mensal-contabilista em dry_run.
- Prestadores: as funções de fecho semanal (`livro-areas-fecho-semanal`), nunca a tabela payouts (tem lixo, 30/11).
- Stripe: `stripe_extrato_resumo` só pela Claude.ai (guarda session_user); o financeiro usa o que o fecho já traz.
- Custos de IA: `ia_gastos` por robô e por dia.

O que nunca se faz: inventar um valor "aproximado", copiar números de um texto antigo sem os refazer, somar à mão,
mandar o texto com um "cerca de". Um erro já custou: fecho de outubro dizia 2.717 € dos sites e eram corridas do Jai
com 974,85 € devolvidos (mensagem-hugo-2026-11-01).
