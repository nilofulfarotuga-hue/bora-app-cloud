-- Missão equipa-reforco-2026-12-17, bloco 2.4 — rondas do agente financeiro do Hermes pelo pg_cron.
-- APLICADO pelo Claude Code a 17/12/2026 08:43 UTC pelo MCP (jobs 201 e 202). Não é dinheiro: só cria tarefas na tabela
-- despacho (origem 'relogio', para 'financeiro'). O agente lê o grupo do contabilista às 19:00 e faz o resumo da semana
-- à segunda às 08:00 (hora UTC; no verão fica 20:00/09:00 de Lisboa — aceite).
-- Também: linha em public.agentes_estado para 'financeiro' (ligado, departamento administracao, teto 0,25 €/dia,
-- substituto cobrador, horario_ligado=false porque as rondas vêm destes jobs e não da cadência do relógio).

SELECT cron.schedule('financeiro-ler-grupo-19h', '0 19 * * *',
$$insert into public.despacho (origem, para, tipo, titulo, tarefa, prioridade) values ('relogio', 'financeiro', 'tarefa', 'Ronda do financeiro: grupo do contabilista (19:00)', 'Ronda diária das 19:00 (skill ler-grupo-contabilidade): vê o que há de novo do Hugo (espelho na base ou pede à Claude.ai pela porta; se não houver forma de ler, diz isso, nunca inventes), atualiza a página contabilidade-caderno no livro e responde em 3 linhas: o que o Hugo pediu, o que já se pode fazer, o que precisa do Danilo. Em português de Portugal. Se não houver nada de novo e nada por fazer, começa por SEM-ACAO: com a data da última leitura.', 40)$$);

SELECT cron.schedule('financeiro-resumo-segunda-08h', '0 8 * * 1',
$$insert into public.despacho (origem, para, tipo, titulo, tarefa, prioridade) values ('relogio', 'financeiro', 'tarefa', 'Resumo da semana do financeiro para a Claude.ai (segunda 08:00)', 'Resumo semanal (skills conferir-numeros, custos-e-ia, pagamentos-estranhos): receita própria da semana passada, prestadores (quantos e quanto, sem NIF em claro), custos fixos e de IA contra a ração de 6,50 USD/dia, pagamentos estranhos, pedidos do Hugo em aberto (contabilidade-caderno). Cada número com o SELECT guardado no e2e_log (fluxo financeiro). Texto corrido em português de Portugal, 10 a 15 linhas, para a Claude.ai. Nada vai ao Hugo nem ao Danilo daqui.', 40)$$);

-- Prova: select jobid, jobname, schedule from cron.job where jobname like 'financeiro-%';  -> 201 e 202
