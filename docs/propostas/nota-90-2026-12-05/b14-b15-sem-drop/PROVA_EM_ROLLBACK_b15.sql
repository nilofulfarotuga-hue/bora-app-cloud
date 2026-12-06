-- B15 (versão sem apagar nada, 06/12/2026) · PROVA EM ROLLBACK
-- Para correr à mão em produção DEPOIS de aplicar as 3 partes. Não deixa nada escrito.
-- Usa os 2 pedidos verdadeiros entregues mais recentes, de clientes diferentes (precisa de 2
-- clientes com entrega nas últimas 47 horas), fabrica-lhes uma promessa (um 16 min atrasado,
-- um a horas), liga os interruptores só dentro da transação, corre a garantia duas vezes e
-- desfaz tudo com a exceção final (tokens, promessas e definições voltam ao que eram).
-- Esperado: RESULT TUDO CERTO | pedidos_na_prova=2 atrasado=pago tokens=200 token_criado=t
--           a_horas=sem linha (certo) segunda_corrida_pagos=0
do $prova$
declare
  v_r1 jsonb; v_r2 jsonb; v_n integer; v_atrasado text; v_tokens integer; v_token uuid; v_a_horas text;
begin
  update public.platform_settings set value = 'true'::jsonb
   where key in ('feature_tempos_justos', 'feature_garantia_pontualidade');
  update public.platform_settings set value = '1'::jsonb
   where key in ('garantia_pontualidade_min_dias_dados', 'garantia_pontualidade_min_pedidos_7d',
                 'garantia_pontualidade_min_pct_a_horas');
  insert into public.tempos_justos_corridas (pedidos, lojas, linhas) values (0, 0, 0);
  insert into public.pedido_promessas (order_id, restaurant_id, user_id, criado_em, de_min, ate_min,
         prometido_de, prometido_ate, prometido_ate_mostrado, prometido_ate_garantia, fonte)
  select o.id, o.restaurant_id, o.user_id, o.created_at, 30, 40, o.created_at + interval '30 minutes',
         x.fim, x.fim, x.fim, case when o.k = 1 then 'prova_atrasado' else 'prova_a_horas' end
    from (select d.*, row_number() over (order by d.delivered_at desc) as k
            from (select distinct on (o.user_id) o.id, o.restaurant_id, o.user_id, o.created_at, o.delivered_at
                    from public.orders o
                   where o.status = 'delivered' and o.restaurant_id is not null and o.user_id is not null
                     and not coalesce(o.is_test_order, false) and o.scheduled_for is null
                     and not public.is_demo_user(o.user_id) and not public.is_demo_restaurant(o.restaurant_id)
                     and not public.is_demo_driver(o.assigned_driver_id)
                     and o.delivered_at between now() - interval '47 hours' and now() - interval '11 minutes'
                   order by o.user_id, o.delivered_at desc) d) o
    cross join lateral (select case when o.k = 1 then o.delivered_at - interval '16 minutes'
                                    else o.delivered_at + interval '5 minutes' end as fim) x
   where o.k <= 2
  on conflict (order_id) do nothing;
  get diagnostics v_n = row_count;
  v_r1 := public.garantia_pontualidade_processar();
  v_r2 := public.garantia_pontualidade_processar();
  select g.estado, g.tokens, g.token_id into v_atrasado, v_tokens, v_token
    from public.garantia_pontualidade_pagamentos g
    join public.pedido_promessas p on p.order_id = g.order_id and p.fonte = 'prova_atrasado';
  select coalesce(max(g.estado), 'sem linha (certo)') into v_a_horas
    from public.pedido_promessas p
    left join public.garantia_pontualidade_pagamentos g on g.order_id = p.order_id
   where p.fonte = 'prova_a_horas';
  raise exception 'RESULT % | pedidos_na_prova=% atrasado=% tokens=% token_criado=% a_horas=% segunda_corrida_pagos=% (1.a corrida: %)',
    case when v_n = 2 and v_atrasado = 'pago' and v_tokens = 200 and v_token is not null
              and v_a_horas = 'sem linha (certo)' and (v_r2 ->> 'pagos')::integer = 0
         then 'TUDO CERTO' else 'FALHOU' end,
    v_n, coalesce(v_atrasado, 'sem linha'), v_tokens, v_token is not null, v_a_horas, v_r2 ->> 'pagos', v_r1;
end $prova$;
