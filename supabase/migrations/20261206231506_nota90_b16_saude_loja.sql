-- Aplicada em produção a 2026-12-06; ficheiro recuperado de supabase_migrations.schema_migrations pela missão fecho-tudo-2026-12-07
-- Origem: supabase/migrations/PROPOSTA_20261206_nota90_b16_saude_loja.sql (texto igual ao de produção).
-- =============================================================================
-- nota-90 · B16 (06/12/2026) — SAÚDE DA LOJA E RELATÓRIOS.
-- PROPOSTA: NÃO aplicada em produção. Prova local em
-- docs/propostas/nota-90-2026-12-05/b16/ (correr_prova.sh → saida_prova.txt).
--
-- Só LEITURA: nenhuma tabela nova, nenhum UPDATE/INSERT em pedidos, carteiras,
-- ledger ou tokens. Não mexe em nenhum valor cobrado ou pago.
--
--   1. platform_settings.feature_saude_loja (DESLIGADO) — página "Saúde da loja"
--      na app do parceiro. Desligado: o parceiro recebe {ok:false,
--      error:'desligado'}; o admin continua a ver.
--   2. _loja_saude_numeros(loja, de, ate) — os números de uma janela (interna,
--      fechada a todos os papéis da app).
--   3. loja_saude(loja, dias, ate) — a página toda em JSON: janela atual e a
--      anterior do mesmo tamanho, vendas por hora e por dia da semana,
--      cancelamentos por motivo, pratos vistos e pouco pedidos, avaliações.
--      Só a própria loja (restaurants.user_ OU user_id = auth.uid()) ou admin.
--   4. admin_lojas_saude(dias, ate) — todas as lojas com pedidos, PIOR primeiro
--      (nota de saúde 0–100, só admin).
--
-- Definições (iguais na app e no SELECT direto da prova com dados reais):
--   · pedidos      = pedidos criados na janela, sem pedidos de teste
--                    (orders.is_test_order) e sem os checkouts que nunca
--                    chegaram à loja: pagamento falhado ou abandonado
--                    (payment_status 'failed' / 'cancelled_no_charge') e nunca
--                    aceites (accepted_at nulo). Em produção, nos 60 dias até
--                    06/12/2026, eram 20 dos 41 cancelamentos — não são culpa
--                    da loja e não contam em lado nenhum.
--   · entregues    = status 'delivered'; cancelados = 'cancelled' ou 'rejected'.
--   · faturação    = soma de orders.subtotal (valor dos produtos) dos entregues.
--   · ticket médio = faturação / entregues.
--   · cliente novo = cliente com pedido entregue na janela e nenhum pedido
--                    entregue antes nesta loja; repetido = os outros.
--   · aceitação    = minutos entre o pedido criado e o 1.º 'preparing' em
--                    order_status_events (pedidos agendados ficam de fora).
--   · preparação   = minutos entre o 1.º 'preparing' e o 1.º
--                    'callingDriver' ou 'readyForPickup' depois dele (a loja
--                    marca pronto / chama o estafeta). NÃO inclui a procura do
--                    estafeta nem a viagem dele até à loja. Pedidos agendados
--                    ficam de fora, e também os que passam a 'callingDriver'
--                    em menos de 1 min (chamada automática na aceitação: não
--                    mede a cozinha).
--   · avaliações   = ratings subject_type='partner' da loja, criadas na janela.
--   · hora / dia   = hora de Lisboa da criação do pedido (dia 1 = segunda).
--   · pratos       = vistas de product_view_daily (o funil, feature_funil_pratos)
--                    contra quantidade pedida nos pedidos não cancelados.
--
-- Desfazer:
--   drop function if exists public.admin_lojas_saude(integer, timestamptz);
--   drop function if exists public.loja_saude(text, integer, timestamptz);
--   drop function if exists public._loja_saude_numeros(text, timestamptz, timestamptz);
--   delete from public.platform_settings where key = 'feature_saude_loja';
-- =============================================================================

-- 1. Interruptor ---------------------------------------------------------------
insert into public.platform_settings (key, value, description, category)
values ('feature_saude_loja', 'false'::jsonb,
        'Página "Saúde da loja" na app do parceiro (pedidos, faturação, ticket médio, clientes novos e repetidos, horas, tempos, cancelamentos, pratos pouco pedidos, avaliações, comparação com a semana anterior, 3 conselhos, exportar CSV). Desligado: o parceiro não vê a página; o admin continua a ver. Só leitura, não muda valores cobrados ou pagos.',
        'parceiros')
on conflict (key) do nothing;

-- 2. Números de uma janela -----------------------------------------------------
create or replace function public._loja_saude_numeros(
  p_restaurant_id text, p_de timestamptz, p_ate timestamptz
) returns jsonb
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  with base as (
    select o.id, o.user_id, o.status, o.subtotal, o.created_at, o.scheduled_for
      from public.orders o
     where o.restaurant_id = p_restaurant_id
       and coalesce(o.is_test_order, false) = false
       and not (coalesce(o.payment_status, '') in ('failed', 'cancelled_no_charge')
                and o.accepted_at is null)
       and o.created_at >= p_de and o.created_at < p_ate
  ),
  entregues as (select * from base where status = 'delivered'),
  clientes as (
    select distinct e.user_id,
           exists (select 1 from public.orders a
                    where a.restaurant_id = p_restaurant_id
                      and a.user_id = e.user_id
                      and a.status = 'delivered'
                      and coalesce(a.is_test_order, false) = false
                      and a.created_at < p_de) as ja_era
      from entregues e
     where e.user_id is not null
  ),
  tempos as (
    select b.id, b.created_at, b.scheduled_for,
           (select min(ev.occurred_at) from public.order_status_events ev
             where ev.order_id = b.id and ev.to_status = 'preparing') as aceite
      from base b
  ),
  tempos2 as (
    select t.*,
           (select min(ev.occurred_at) from public.order_status_events ev
             where ev.order_id = t.id and ev.to_status in ('callingDriver', 'readyForPickup')
               and ev.occurred_at >= t.aceite) as pronto
      from tempos t
     where t.aceite is not null
  ),
  prep as (
    select * from tempos2
     where pronto is not null and scheduled_for is null
       and pronto - aceite >= interval '1 minute'
  ),
  aval as (
    select coalesce(r.stars::numeric, r.rating) as nota
      from public.ratings r
     where r.subject_type = 'partner'
       and r.subject_id = p_restaurant_id
       and r.created_at >= p_de and r.created_at < p_ate
  )
  select jsonb_build_object(
    'pedidos',      (select count(*) from base),
    'entregues',    (select count(*) from entregues),
    'cancelados',   (select count(*) from base where status in ('cancelled', 'rejected')),
    'faturacao',    (select round(coalesce(sum(subtotal), 0), 2) from entregues),
    'ticket_medio', (select case when count(*) = 0 then 0
                                 else round(coalesce(sum(subtotal), 0) / count(*), 2) end
                       from entregues),
    'clientes_novos',     (select count(*) from clientes where not ja_era),
    'clientes_repetidos', (select count(*) from clientes where ja_era),
    'aceitacao_min',  (select round(avg(extract(epoch from (aceite - created_at)) / 60.0)::numeric, 1)
                         from tempos2 where scheduled_for is null),
    'aceitacao_n',    (select count(*) from tempos2 where scheduled_for is null),
    'preparacao_min', (select round(avg(extract(epoch from (pronto - aceite)) / 60.0)::numeric, 1)
                         from prep),
    'preparacao_n',   (select count(*) from prep),
    'avaliacao_media', (select round(avg(nota), 2) from aval where nota is not null),
    'avaliacoes_n',    (select count(*) from aval where nota is not null)
  );
$$;
revoke all on function public._loja_saude_numeros(text, timestamptz, timestamptz)
  from public, anon, authenticated;

-- 3. A página do parceiro ------------------------------------------------------
create or replace function public.loja_saude(
  p_restaurant_id text,
  p_dias integer default 7,
  p_ate timestamptz default null
) returns jsonb
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
declare
  v_uid   uuid := auth.uid();
  v_admin boolean := public.is_admin();
  v_dias  integer := greatest(1, least(coalesce(p_dias, 7), 90));
  v_ate   timestamptz := coalesce(p_ate, now());
  v_de    timestamptz;
  v_nome  text;
  v_on    boolean;
begin
  if v_uid is null then
    raise exception 'not_authenticated' using errcode = '42501';
  end if;
  if not (v_admin or exists (
            select 1 from public.restaurants r
             where r.id = p_restaurant_id
               and (r.user_ = v_uid or r.user_id = v_uid))) then
    raise exception 'forbidden' using errcode = '42501';
  end if;

  v_on := coalesce((select (s.value #>> '{}') <> 'false' from public.platform_settings s
                     where s.key = 'feature_saude_loja'), false);
  if not v_on and not v_admin then
    return jsonb_build_object('ok', false, 'error', 'desligado');
  end if;

  select r.name into v_nome from public.restaurants r where r.id = p_restaurant_id;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'loja_inexistente');
  end if;
  v_de := v_ate - make_interval(days => v_dias);

  return jsonb_build_object(
    'ok', true,
    'loja', jsonb_build_object('id', p_restaurant_id, 'nome', v_nome),
    'periodo', jsonb_build_object('dias', v_dias, 'de', v_de, 'ate', v_ate),
    'atual', public._loja_saude_numeros(p_restaurant_id, v_de, v_ate),
    'anterior', public._loja_saude_numeros(p_restaurant_id,
                                           v_de - make_interval(days => v_dias), v_de),
    'por_hora', (
      select jsonb_agg(jsonb_build_object('hora', h, 'pedidos', coalesce(x.n, 0),
                                          'faturacao', coalesce(x.f, 0)) order by h)
        from generate_series(0, 23) h
        left join (
          select extract(hour from (o.created_at at time zone 'Europe/Lisbon'))::int as hh,
                 count(*) as n, round(coalesce(sum(o.subtotal), 0), 2) as f
            from public.orders o
           where o.restaurant_id = p_restaurant_id and o.status = 'delivered'
             and coalesce(o.is_test_order, false) = false
             and o.created_at >= v_de and o.created_at < v_ate
           group by 1) x on x.hh = h),
    'por_dia', (
      select jsonb_agg(jsonb_build_object('dia', d, 'pedidos', coalesce(x.n, 0),
                                          'faturacao', coalesce(x.f, 0)) order by d)
        from generate_series(1, 7) d
        left join (
          select extract(isodow from (o.created_at at time zone 'Europe/Lisbon'))::int as dd,
                 count(*) as n, round(coalesce(sum(o.subtotal), 0), 2) as f
            from public.orders o
           where o.restaurant_id = p_restaurant_id and o.status = 'delivered'
             and coalesce(o.is_test_order, false) = false
             and o.created_at >= v_de and o.created_at < v_ate
           group by 1) x on x.dd = d),
    'cancelamentos', coalesce((
      select jsonb_agg(jsonb_build_object('motivo', m, 'n', n) order by n desc, m)
        from (select coalesce(o.cancellation_reason_code::text,
                              case when o.status = 'rejected' then 'partner_rejected' end,
                              'sem_motivo') as m,
                     count(*) as n
                from public.orders o
               where o.restaurant_id = p_restaurant_id
                 and o.status in ('cancelled', 'rejected')
                 and coalesce(o.is_test_order, false) = false
                 and not (coalesce(o.payment_status, '') in ('failed', 'cancelled_no_charge')
                          and o.accepted_at is null)
                 and o.created_at >= v_de and o.created_at < v_ate
               group by 1) c), '[]'::jsonb),
    'pratos_pouco_pedidos', coalesce((
      select jsonb_agg(jsonb_build_object('product_id', z.pid, 'nome', z.nome,
                                          'vistas', z.vistas, 'pedidos', z.pedidos)
                       order by z.vistas - z.pedidos desc, z.nome)
        from (
          select p.id as pid, p.name as nome,
                 coalesce(vi.n, 0) as vistas, coalesce(pe.n, 0) as pedidos
            from public.products p
            join (select v.product_id, count(*)::bigint as n
                    from public.product_view_daily v
                   where v.restaurant_id = p_restaurant_id
                     and v.day > (v_de at time zone 'Europe/Lisbon')::date  -- 7 (ou 30) dias certos, como os pedidos
                     and v.day <= (v_ate at time zone 'Europe/Lisbon')::date
                   group by 1) vi on vi.product_id = p.id
            left join (select (i.item ->> 'productId') as pid,
                              sum(coalesce(nullif(i.item ->> 'quantity', '')::numeric, 1))::bigint as n
                         from public.orders o
                        cross join lateral jsonb_array_elements(o.items) as i(item)
                        where o.restaurant_id = p_restaurant_id
                          and jsonb_typeof(o.items) = 'array'
                          and o.status not in ('cancelled', 'rejected')
                          and coalesce(o.is_test_order, false) = false
                          and o.created_at >= v_de and o.created_at < v_ate
                        group by 1) pe on pe.pid = p.id
           where p.restaurant_id = p_restaurant_id
             and coalesce(vi.n, 0) >= 3
             and coalesce(pe.n, 0) * 5 < coalesce(vi.n, 0)
           order by coalesce(vi.n, 0) - coalesce(pe.n, 0) desc, p.name
           limit 5) z), '[]'::jsonb),
    'estrelas', (
      select jsonb_agg(jsonb_build_object('estrelas', s, 'n', coalesce(x.n, 0)) order by s desc)
        from generate_series(1, 5) s
        left join (select round(coalesce(r.stars::numeric, r.rating))::int as ss, count(*) as n
                     from public.ratings r
                    where r.subject_type = 'partner' and r.subject_id = p_restaurant_id
                      and r.created_at >= v_de and r.created_at < v_ate
                    group by 1) x on x.ss = s)
  );
end;
$$;
revoke all on function public.loja_saude(text, integer, timestamptz) from public, anon;
grant execute on function public.loja_saude(text, integer, timestamptz) to authenticated;

-- 4. Admin: as lojas, pior primeiro --------------------------------------------
-- Nota de saúde 0–100 (regras simples, iguais às do ecrã):
--   100 − 50 × taxa de cancelamento
--       − até 20 pela aceitação acima de 5 min (2 pontos por minuto a mais)
--       − até 20 pela avaliação abaixo de 4,5 (20 pontos por estrela a menos)
--       − até 10 pela queda de pedidos face à janela anterior.
create or replace function public.admin_lojas_saude(
  p_dias integer default 7,
  p_ate timestamptz default null
) returns table (
  restaurant_id text, nome text, nota numeric,
  pedidos bigint, pedidos_anterior bigint, entregues bigint, cancelados bigint,
  taxa_cancelamento numeric, faturacao numeric, ticket_medio numeric,
  aceitacao_min numeric, preparacao_min numeric, avaliacao_media numeric
)
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
#variable_conflict use_column
declare
  v_dias integer := greatest(1, least(coalesce(p_dias, 7), 90));
  v_ate  timestamptz := coalesce(p_ate, now());
  v_de   timestamptz := v_ate - make_interval(days => v_dias);
begin
  if not public.is_admin() then
    raise exception 'forbidden' using errcode = '42501';
  end if;
  return query
  with lojas as (
    select r.id, r.name
      from public.restaurants r
     where not public.is_demo_restaurant(r.id)
       and exists (select 1 from public.orders o
                    where o.restaurant_id = r.id
                      and coalesce(o.is_test_order, false) = false
                      and not (coalesce(o.payment_status, '') in ('failed', 'cancelled_no_charge')
                               and o.accepted_at is null)
                      and o.created_at >= v_de - make_interval(days => v_dias)
                      and o.created_at < v_ate)
  ),
  n as (
    select l.id, l.name,
           public._loja_saude_numeros(l.id, v_de, v_ate) as a,
           public._loja_saude_numeros(l.id, v_de - make_interval(days => v_dias), v_de) as b
      from lojas l
  ),
  c as (
    select n.id, n.name,
           (a->>'pedidos')::bigint as ped, (b->>'pedidos')::bigint as ped_ant,
           (a->>'entregues')::bigint as ent, (a->>'cancelados')::bigint as canc,
           case when (a->>'pedidos')::int = 0 then 0
                else round((a->>'cancelados')::numeric / (a->>'pedidos')::numeric, 3) end as taxa,
           (a->>'faturacao')::numeric as fat, (a->>'ticket_medio')::numeric as tick,
           (a->>'aceitacao_min')::numeric as acc, (a->>'preparacao_min')::numeric as prep,
           (a->>'avaliacao_media')::numeric as aval
      from n
  )
  select c.id, c.name,
         greatest(0, round(100
           - 50 * c.taxa
           - least(20, greatest(0, (coalesce(c.acc, 0) - 5) * 2))
           - least(20, greatest(0, (4.5 - coalesce(c.aval, 4.5)) * 20))
           - case when c.ped_ant > 0 and c.ped < c.ped_ant
                  then least(10, (1 - c.ped::numeric / c.ped_ant) * 10) else 0 end, 0)),
         c.ped, c.ped_ant, c.ent, c.canc, c.taxa, c.fat, c.tick, c.acc, c.prep, c.aval
    from c
   order by 3 asc, c.ped desc, c.name;
end;
$$;
revoke all on function public.admin_lojas_saude(integer, timestamptz) from public, anon;
grant execute on function public.admin_lojas_saude(integer, timestamptz) to authenticated;
