# B32 Bora+ — como aplicar (Claude.ai, por MCP)

ISTO MEXE EM PAGAMENTO/DINHEIRO. Autorizado pelo Danilo a 05/12/2026 10:02 (preparar e aplicar
com os valores do bloco). Nada disto pede confirmação humana: não há DROP, não há ALTER FUNCTION,
não há REVOKE sobre objetos que já existem, não se muda assinatura nenhuma. O interruptor
`feature_bora_mais` nasce DESLIGADO: depois de aplicar, nenhum preço muda até alguém o ligar.

## Ordem e impressões digitais (sha256)

1. `supabase/migrations/PROPOSTA_20261206_nota90_b32_parte1_bora_mais.sql`
   `f7b29d79939df9cfa18c6dce3819bc4c945cd645d17215f458ac5ccb4e6377db`
   Só cria coisas novas (definições, 3 tabelas com RLS, funções). Sozinha não muda preço nenhum.
   Revisão 07/12 (2.ª): também cria o gatilho `admin_notifications_bora_mais_cobranca` (só se não
   existir) que tira o alarme 'high' das faturas do Bora+ no sininho (ver DINHEIRO.md § 7).
2. `supabase/migrations/PROPOSTA_20261206_nota90_b32_parte2_entrega_gratis.sql`
   `94334a4e705f2f6ce9f523d5dc9da2936576574671c789c8b321a53ea2e514d4`
   Uma troca de texto no `quote_order_pricing` e outra no `_create_order_core` (cópia dos corpos
   em `bkp_b32_funcoes_20261206` antes de trocar) + gatilho `orders_zz_bora_mais_beneficio`
   criado só se não existir. Se o texto procurado não aparecer EXATAMENTE 1 vez, a migração pára
   e nada fica aplicado (por exemplo, se outra missão mexeu entretanto no bloco da entrega grátis
   do 1.º pedido). Nesse caso: ler a função viva e ajustar o texto procurado.
3. Publicar a Edge Function `bora-mais` (`supabase/functions/bora-mais/`), com `verify_jwt`
   desligado como as outras que validam a sessão por dentro.
4. `supabase/migrations/PROPOSTA_20261206_nota90_b32_parte3_ronda.sql`
   `0516353ccf9a1ddb62914de924034623ccb2ffbf4b497de266716f457d4db18d`
   Ronda de hora a hora (pg_cron) que confere as assinaturas na Stripe (renovações e falhas).

## Antes de aplicar (SELECT, para confirmar que a produção ainda é a da prova)

```sql
-- tem de dar 1 e 1, e false (contado a 06/12/2026: 1, 1, false)
select (select count(*) from regexp_matches(pg_get_functiondef('public._create_order_core(jsonb)'::regprocedure),
         'v_free1 := public.entrega_gratis_1o_pedido\(v_user_id, v_pricing.delivery_fee\);', 'g')) c,
       (select count(*) from regexp_matches(pg_get_functiondef('public.quote_order_pricing(jsonb)'::regprocedure),
         'v_free1 := public.entrega_gratis_1o_pedido\(v_user_id, v_pricing.delivery_fee\);', 'g')) q,
       strpos(pg_get_functiondef('public._create_order_core(jsonb)'::regprocedure), 'bora_mais') > 0 ja;
-- md5 a 06/12/2026 (só para saber se mudaram; a guarda é o texto):
--   quote_order_pricing 313e160fd3aaa7e322535a2f5d369c96 · _create_order_core 776999505b5a8236e21f040def0d3531
select md5(pg_get_functiondef('public.quote_order_pricing(jsonb)'::regprocedure)),
       md5(pg_get_functiondef('public._create_order_core(jsonb)'::regprocedure));
```

## Conferir depois de aplicar (SELECT)

```sql
select key, value from platform_settings where key in ('feature_bora_mais', 'bora_mais_config');
-- feature_bora_mais = false
select count(*) from bkp_b32_funcoes_20261206;                                   -- 2
select proname, strpos(prosrc, 'bora_mais_desconto_entrega') > 0 from pg_proc
 where proname in ('quote_order_pricing', '_create_order_core');                 -- true, true
select count(*) from pg_trigger where tgname = 'orders_zz_bora_mais_beneficio';  -- 1
-- desligado = desconto 0 para qualquer pessoa
select public.bora_mais_desconto_entrega(user_id, 2.50, 20, 3, 'restaurant', false) from orders limit 3;
```

## O "Pronto" do bloco em produção (depois de ligar, com um cliente de teste)

1. Ligar: painel › Dinheiro › Bora+ (assinatura) › interruptor.
2. Subscrição de teste: na app (conta de teste) Perfil › Bora+ › Assinar. Com `BORA_STRIPE_MODE=test`
   na Edge Function a linha nasce com `teste = true` e paga-se com o cartão 4242.
   `select estado, plano, fim_periodo from bora_mais_assinaturas where teste order by criada_em desc limit 1;` → `ativa`
3. Pedido de 16 € (`is_test_order`) num parceiro a ≤ 4 km:
   `select delivery_fee, customer_total, driver_earnings from orders where id = '<pedido>';` → 0,00 · 17,10 · 4,40 (com 3 km)
   `select desconto from bora_mais_beneficios where order_id = '<pedido>';` → 2,50
4. Cancelar: Perfil › Bora+ › Cancelar Bora+.
   `select estado, cancelar_no_fim, fim_periodo from bora_mais_assinaturas where id = '<id>';` → `a_terminar`, true
5. Assinatura órfã (revisão 07/12): com outra conta de teste, Assinar, pagar com 4242 e fechar a
   app ANTES de voltar. Reabrir Perfil › Bora+: tem de aparecer "Bora+ ativo" (a app chama
   `confirmar`), nunca "Assinar". `select estado, stripe_subscription_id from bora_mais_assinaturas
   where user_id = '<teste>' order by criada_em;` → uma só linha, `ativa`, com `sub_…`.

## Prova local

`service postgresql start && bash docs/propostas/nota-90-2026-12-05/b32/correr_prova.sh`
Saída guardada em `saida_prova.txt`: 0 falhas, tudo em ROLLBACK. Contas em `DINHEIRO.md`.

## Reverter

Ver `DINHEIRO.md` › Reverter (desligar no painel chega para o preço voltar ao de antes).
