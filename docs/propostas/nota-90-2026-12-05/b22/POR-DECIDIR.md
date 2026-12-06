# B22 · POR DECIDIR — o cupão da loja a descontar no checkout

⚠️ ISTO MEXE EM PAGAMENTO/DINHEIRO. Está tudo pronto — confirma que eu aplico.

## O que falta e porquê ficou aqui

A PROPOSTA (`supabase/migrations/PROPOSTA_20261206_nota90_b22_depois_da_entrega.sql`) já tem
tudo o que o cupão precisa **menos a ligação ao checkout**: o `_create_order_core` (o que cria o
pedido e decide o valor cobrado) e o `quote_order_pricing` (o valor do PaymentIntent do cartão e
do carrinho) têm de chamar as funções do cupão. Isso é mexer no valor cobrado ao cliente, ao lado
do `finalizePurchase`, por isso não entrou sem o "autorizo".

Sem esta ligação o interruptor de servidor `cupoes_loja_desconto_no_pagamento` fica `false`, o
painel mostra "DESLIGADO" e o `parceiro_criar_cupao` **recusa** (motivo `pagamento_desligado`),
mesmo com `feature_cupoes_loja` ligado: nenhum cliente recebe a promessa de um desconto que o
checkout não dá (revisão de 06/12/2026). Na app do parceiro o "Criar cupão" fica parado com a
frase "Os cupões abrem quando o desconto no pagamento estiver ligado.".

## O desenho exato (o mesmo caminho do cartão de fidelidade, já em produção)

A conta, cupão C em cêntimos: cliente paga total − C; loja recebe a sua parte − C (linha
`cupao_loja` negativa no razão, já na PROPOSTA); Bora e estafeta iguais. C nunca passa do que
falta pagar depois de saldo, crédito de menu, prémio de fidelidade e tokens.

O cupão soma-se a `menu_credit_applied_cents` (como o prémio de fidelidade). Assim o cartão, o
`cash_total_due` do estafeta, o `finalize_storeshopping_purchase`, o `order_cash_in_hand`, o
`post_order_to_ledger` (dívida do estafeta), o código de entrega e o recibo já o descontam **sem
mudar nada neles**. "Ir buscar" (takeaway) fica de fora, como o prémio.

Âncoras conferidas por SELECT na produção a 06/12/2026 (cada uma aparece **uma** vez):

- `_create_order_core(jsonb)` md5 `776999505b5a8236e21f040def0d3531`
- `quote_order_pricing(jsonb)` md5 `313e160fd3aaa7e322535a2f5d369c96`

Acrescentar ao fim da PROPOSTA do B22 (usa o mesmo `pg_temp._remendar` que ela já define; se o
md5 tiver mudado, a âncora que falhar rebenta e nada é aplicado):

```sql
-- B22-checkout a. create_order: gasta o cupão (depois do prémio de fidelidade) e soma-o ao crédito de menu.
SELECT pg_temp._remendar('public._create_order_core(jsonb)'::regprocedure, 'cupao_loja_usar_no_pedido', ARRAY[
E'  v_fid_cents          INTEGER := 0;\n',
E'  v_fid_cents          INTEGER := 0;\n  v_cupao_result       JSONB;            -- 06/12/2026 B22 cupão da loja\n  v_cupao_cents        INTEGER := 0;\n',

E'  v_charge_total := GREATEST(0, v_customer_total - v_wallet_eur - (v_credit_cents / 100.0) - (v_token_cents / 100.0));',
E'  -- 06/12/2026 B22 cupão da loja (pago pela loja, sai do acerto na linha cupao_loja).\n' ||
E'  IF v_restaurant_id IS NOT NULL AND v_is_partner_store AND NOT v_is_takeaway THEN\n' ||
E'    v_cupao_result := public.cupao_loja_usar_no_pedido(\n' ||
E'      v_user_id, v_restaurant_id, v_order_id,\n' ||
E'      ROUND(v_subtotal_server * 100)::int,\n' ||
E'      GREATEST(0, ROUND((v_customer_total - v_wallet_eur - v_credit_cents / 100.0 - v_token_cents / 100.0) * 100))::int);\n' ||
E'    v_cupao_cents := COALESCE((v_cupao_result->>''desconto_cents'')::int, 0);\n' ||
E'    v_credit_cents := v_credit_cents + v_cupao_cents;\n' ||
E'  END IF;\n\n' ||
E'  v_charge_total := GREATEST(0, v_customer_total - v_wallet_eur - (v_credit_cents / 100.0) - (v_token_cents / 100.0));',

E'    ''cartao_fidelidade_desconto_cents'', v_fid_cents,\n',
E'    ''cartao_fidelidade_desconto_cents'', v_fid_cents,\n    ''cupao_loja_desconto_cents'', v_cupao_cents,\n'
]);

-- B22-checkout b. quote: o mesmo desconto, sem gastar.
SELECT pg_temp._remendar('public.quote_order_pricing(jsonb)'::regprocedure, 'cupao_loja_desconto_previsto', ARRAY[
E'  v_fid_cents INTEGER := 0;   -- 05/12/2026 cartão de fidelidade (B4)\n',
E'  v_fid_cents INTEGER := 0;   -- 05/12/2026 cartão de fidelidade (B4)\n  v_cupao_cents INTEGER := 0; -- 06/12/2026 B22 cupão da loja\n',

E'  IF v_include_debt THEN\n',
E'  -- 06/12/2026 B22 cupão da loja: a mesma conta do create_order, sem gastar o cupão.\n' ||
E'  IF v_restaurant_id IS NOT NULL AND v_is_partner_store AND NOT v_is_takeaway THEN\n' ||
E'    v_cupao_cents := public.cupao_loja_desconto_previsto(v_user_id, v_restaurant_id,\n' ||
E'      ROUND(v_subtotal_server * 100)::int, GREATEST(0, ROUND(v_charge_total * 100))::int);\n' ||
E'    v_charge_total := GREATEST(0, v_charge_total - v_cupao_cents / 100.0);\n' ||
E'  END IF;\n\n' ||
E'  IF v_include_debt THEN\n',

E'    ''cartao_fidelidade_desconto_cents'', v_fid_cents,\n',
E'    ''cartao_fidelidade_desconto_cents'', v_fid_cents,\n    ''cupao_loja_desconto_cents'', v_cupao_cents,\n'
]);

-- B22-checkout c. Ligar (só com o autorizo, com data).
UPDATE public.platform_settings SET value = 'true'::jsonb
 WHERE key = 'cupoes_loja_desconto_no_pagamento';
```

Nota: no quote, a âncora `IF v_include_debt THEN` fica a seguir ao bloco do prémio de fidelidade
(que usa a mesma âncora e já foi aplicado), por isso o cupão é calculado sobre o que falta depois
do prémio, tal como no create_order.

## O que a prova local já mostra (sem a ligação)

`saida_prova.txt`, passo 9 (em rollback): o `cupao_loja_usar_no_pedido` gasta o cupão de 2,50 €
num pedido de teste de 17,00 € (o valor cobrado, 14,50 €, é posto À MÃO por UPDATE: nenhum
create_order nem quote passa ainda pelo cupão, por isso a conta do cliente NÃO está provada), o pedido entregue põe `-2.50` em `ledger_entries` (tipo
`cupao_loja`), e o `compute_partner_weekly_settlement` remendado dá `cupoes_loja_total = -2.50`
e o líquido da loja 11,20 − 2,50 = 8,70. Depois do rollback nada ficou.

## Também por decidir (pequeno, sem dinheiro)

- O cartão do acerto semanal na app do parceiro (`partner_weekly_closeout_card.dart`) e o extrato
  ainda não mostram a linha "Cupões da loja" — o valor já vem no JSON (`cupoes_loja_total`) e na
  coluna nova. Fazer junto com a ligação acima.
- O cliente vê o cupão nas notificações; uma lista "Os meus cupões" no perfil fica para depois
  (a RLS já deixa o cliente ler as suas linhas de `cupoes_loja_clientes`).

## Revisão de 06/12/2026 — o que é do dono decidir (não decidi)

- **Os números do B22 não têm dono.** Nem o PROMPT da nota-90 nem a ESPEC.md da missão dão
  valores; fui eu que os escolhi: 10 € máx. por cupão, 30 % máx., 3 cupões ativos por loja,
  50 agradecimentos por loja em 24 h, 7 dias para agradecer, mínimos de 0,50 € e 5 %, público de
  7 a 365 dias, validade de 1 a 60 dias, pedido mínimo até 100 €. Os 5 primeiros mudam-se no
  painel; os outros estão no `parceiro_criar_cupao`. Confirmar ou dar outros antes de ligar.
- **Pedido cancelado com dívida (`payment_status = 'cancelled_with_debt'`).** Hoje o cupão
  volta em qualquer cancelamento, também neste (3 casos na produção em 120 dias). A loja não
  perde nada (o acerto só conta entregues), mas o cliente que pagou a dívida fica outra vez com
  o cupão. Devolver ou não nesse caso é escolha de produto.
- **Linha "Cupões da loja" no cartão do acerto do parceiro e no painel de acertos.** Tem de vir
  junto com a ligação ao checkout, antes de haver um cêntimo descontado a uma loja (o líquido
  desce e a loja tem de ver porquê).
