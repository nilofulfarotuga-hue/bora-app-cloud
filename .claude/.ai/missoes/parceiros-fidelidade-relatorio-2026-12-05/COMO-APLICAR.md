# Como aplicar — missão parceiros-fidelidade-relatorio-2026-12-05

A sessão na nuvem não pôde aplicar migrações (permissão recusada). Tudo está pronto e provado em
Postgres de ensaio (`ensaio_01_resultado.txt`). Ordem para a Claude.ai (ou o Claude Code no PC):

1. Aplicar `supabase/migrations/PROPOSTA_20261205_relatorio_semanal_parceiro.sql` (apply_migration,
   nome `relatorio_semanal_parceiro_2026_12_05`). Depois renomear o ficheiro no repo com a versão
   que ficar em `supabase_migrations.schema_migrations`.
   - Não usa `whatsapp_saida`. O UPDATE de `restaurants.whatsapp` só preenche campos vazios.
   - Boom! Burger: o campo já tem `+351966810585` (WhatsApp pessoal do Emanuel). O Danilo deu
     `+351923177918` (telefone público). Não se trocou: perguntar ao Danilo qual quer.
2. Publicar a Edge `supabase/functions/partner-weekly-report/` (index.ts + logica.ts + `_shared/chaves.ts`
   + `_shared/keys.ts`), `verify_jwt=true` (a própria função também exige servidor ou admin).
3. Aplicar `supabase/migrations/PROPOSTA_20261205_cartao_fidelidade_loja.sql`
   (nome `cartao_fidelidade_loja_2026_12_05`). Cria tudo desligado e NÃO cria regra nenhuma em nome
   das lojas (Danilo, 05/12 09:32): cada parceiro escolhe a regra e liga no painel.
3b. Logo a seguir, aplicar `supabase/migrations/PROPOSTA_20261205_cartao_fidelidade_b4_pagamento.sql`
   (nome `cartao_fidelidade_b4_pagamento_2026_12_05`). AUTORIZO do Danilo 05/12/2026 09:18 (e2e_log 22999).
   Remenda `_create_order_core`, `quote_order_pricing` e `compute_partner_weekly_settlement` por âncora
   (para com erro se a função no ar já não for a que foi ensaiada) e liga
   `cartao_fidelidade_desconto_no_pagamento=true`. Provas no ensaio: `ensaio_b4_01_resultado.txt`
   (cliente paga 15 em vez de 25, loja recebe 7 em vez de 17, estafeta 4 e Bora 4 iguais; prémio só uma vez;
   nunca acima do que falta pagar; cancelado devolve o prémio).
   Como nenhuma loja liga sozinha, o B4 não muda nenhum pedido até um parceiro ligar o cartão.
4. Envio de teste real (vai ao boraappbora@gmail.com com [TESTE]):
   `select net.http_post(url := <url>/functions/v1/partner-weekly-report, body := '{"partner_id":"demo-parceiro-loja","modo":"teste","week_start":"2026-12-01"}', headers := <service>)`
   ou pelo painel admin → Parceiros → Relatório semanal → "Enviar teste".
5. Prévias sem enviar:
   `{"partner_id":"jyosmi-sushi-guarda","modo":"previa"}` (semana passada: inglês, não seria enviado — os 5 pedidos
   foram antes de ser parceiro) e `{"partner_id":"boom-burger-guarda","modo":"previa","week_start":"2026-12-01"}`
   (português, seria enviado). Prévia já renderizada com os dados reais em `previas_render.txt`.
6. Provas SELECT:
   ```sql
   select partner_id, modo, estado, idioma, canal, destino, motivo, assunto from partner_weekly_report_log order by id desc limit 5;
   select cron.schedule from cron.job where jobname = 'partner-weekly-report';
   -- cartão: ligar na Demo, entregar um pedido de teste NÃO conta (is_test_order); para a prova
   -- usar o cenário de ensaio_01_provas.sql (secção 2) numa transação desfeita, ou esperar um pedido real.
   select * from cartao_fidelidade_carimbos order by created_at desc limit 5;
   -- Prova obrigatória do Danilo (05/12 09:32), depois de publicar: tem de dar 0.
   select count(*) as lojas_com_cartao_ligado from cartao_fidelidade_regras where ligado;
   ```
7. Registar em e2e_log (fluxo `parceiros-fidelidade-relatorio-2026-12-05`) e no digest.
