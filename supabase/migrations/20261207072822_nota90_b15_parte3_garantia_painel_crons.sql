-- Aplicada em produção a 2026-12-07; ficheiro recuperado de supabase_migrations.schema_migrations pela missão fecho-tudo-2026-12-07
-- Origem: supabase/migrations/PROPOSTA_20261206_nota90_b15_parte3_garantia_painel_crons.sql (texto igual ao de produção).
-- =============================================================================
-- PROPOSTA · nota-90 · B15 + adendo 3 · Tempos justos e garantia de pontualidade
-- VERSÃO SEM APAGAR NADA (06/12/2026, ordem da Claude.ai das 21:15) · PARTE 3 de 3: garantia de pontualidade, painel, crons e fecho do contabilista
--
-- ISTO MEXE EM PAGAMENTO/DINHEIRO (a garantia dá tokens ao cliente). NÃO APLICADA.
-- Autorização: Danilo, 05/12/2026 10:02 ("Eu autorizo fazer o que mexe com o dinheiro aí")
-- e adendo 3 das 10:27. Nasce tudo DESLIGADO.
--
-- ESTA PARTE
--   Garantia de pontualidade (DINHEIRO: tokens só pela função oficial add_tokens; nasce
--   DESLIGADA), as 3 funções do painel, os 2 crons e a linha nova no fecho do
--   contabilista (CREATE OR REPLACE da função que lá está, mesma assinatura).
--
-- PORQUÊ ESTA VERSÃO
--   A versão de 05/12 trocava os gatilhos (apagava e recriava). Esta não apaga nada:
--   as funções são CREATE OR REPLACE (todas novas), os gatilhos e as políticas só nascem
--   se ainda não existirem, e só se fecham permissões de funções e tabelas NOVAS (que no
--   Supabase nascem abertas). Idempotente: cada parte pode correr duas vezes.
--
-- ORDEM DE APLICAÇÃO (impressões digitais em
--   docs/propostas/nota-90-2026-12-05/b14-b15-*/PARTES.md)
--   1. PROPOSTA_20261206_nota90_b15_parte1_tabelas_promessa.sql
--   2. PROPOSTA_20261206_nota90_b15_parte2_gatilhos_pedido.sql
--   3. PROPOSTA_20261206_nota90_b15_parte3_garantia_painel_crons.sql
--   Depois: prova em rollback (b14-b15-*/PROVA_EM_ROLLBACK_b15.sql).
--
-- NÃO TOCA em: _create_order_core, quote_order_pricing, post_order_to_ledger,
-- apply_order_financial_split, dispatch, preços, taxas, comissões, ganhos, carteira,
-- finalizePurchase, stripe-webhook. Não escreve em orders, drivers, wallets,
-- ledger_entries. Em bora_tokens só entra pela função oficial add_tokens.
--
-- COMO SE REVERTE
--   Parar já: update public.platform_settings set value = 'false'::jsonb
--              where key in ('feature_garantia_pontualidade', 'feature_tempos_justos');
--   Desfazer o esquema: b14-b15-*/REVERTER_b15.sql (os tokens já dados anulam-se
--   um a um com a função oficial admin_revoke_token_grant).
-- =============================================================================

-- ── 7. Garantia de pontualidade (DINHEIRO) ───────────────────────────────────
-- Estado da garantia, com os números. "A horas" = entregue até ao fim que conta para a garantia.
create or replace function public._garantia_pontualidade_estado()
returns jsonb
language plpgsql stable security definer set search_path to 'public'
as $$
declare
  v_interruptor boolean := public._tj_bool('feature_garantia_pontualidade');
  v_tempos      boolean := public._tj_bool('feature_tempos_justos');
  v_min_dias    integer := public._tj_int('garantia_pontualidade_min_dias_dados', 7, 1, 60);
  v_min_pct     integer := public._tj_int('garantia_pontualidade_min_pct_a_horas', 85, 1, 100);
  v_min_ped     integer := public._tj_int('garantia_pontualidade_min_pedidos_7d', 10, 1, 1000);
  v_teto        integer := public._tj_int('garantia_pontualidade_teto_mensal_tokens', 12000, 0, 200000);
  v_tokens      integer := public._tj_int('garantia_pontualidade_tokens', 200, 1, 1000);
  v_mes_atual   date    := (date_trunc('month', now() at time zone 'Europe/Lisbon'))::date;
  v_dias        integer;
  v_ped         integer;
  v_a_horas     integer;
  v_pct         numeric;
  v_mes         integer;
  v_motivo      text;
begin
  select count(distinct c.dia_lisboa) into v_dias from public.tempos_justos_corridas c;
  select count(*), count(*) filter (where o.delivered_at <= p.prometido_ate_garantia)
    into v_ped, v_a_horas
    from public.pedido_promessas p
    join public.orders o on o.id = p.order_id
   where o.status = 'delivered'
     and o.delivered_at >= now() - interval '7 days'
     and not coalesce(o.is_test_order, false)
     and not public.is_demo_user(o.user_id)
     and not public.is_demo_restaurant(o.restaurant_id)
     and not p.hora_marcada_loja;
  v_pct := case when v_ped > 0 then round(100.0 * v_a_horas / v_ped, 1) end;
  select coalesce(sum(g.tokens), 0)::integer into v_mes
    from public.garantia_pontualidade_pagamentos g
   where g.estado = 'pago'
     and g.mes_pago = v_mes_atual;
  v_motivo := case
    when not v_interruptor then 'interruptor_desligado'
    when not v_tempos then 'tempos_justos_desligado'
    when v_dias < v_min_dias then 'faltam_dias_de_dados'
    when v_ped < v_min_ped then 'poucos_pedidos'
    when v_pct < v_min_pct then 'abaixo_da_percentagem'
    else null end;
  return jsonb_build_object(
    'interruptor', v_interruptor,
    'tempos_justos', v_tempos,
    'ativa', v_motivo is null,
    'motivo', v_motivo,
    'dias_dados', v_dias, 'min_dias', v_min_dias,
    'pedidos_7d', v_ped, 'a_horas_7d', v_a_horas, 'min_pedidos_7d', v_min_ped,
    'pct_a_horas', v_pct, 'min_pct', v_min_pct,
    'tokens_por_pedido', v_tokens,
    'mes_tokens', v_mes, 'mes_euros', round(v_mes * 0.005, 2),
    'teto_tokens', v_teto, 'teto_euros', round(v_teto * 0.005, 2),
    'teto_atingido', v_mes + v_tokens > v_teto);
end $$;

-- Cron de 5 em 5 minutos (e não um gatilho na entrega: o que corre dentro da transação da
-- entrega pode fazê-la falhar; aqui o pedido já está entregue e fechado).
-- Cada pedido atrasado é decidido UMA vez (linha própria, chave = pedido):
--   pago | limite_diario | teto_mensal | garantia_desligada | culpa_cliente | teste | demo | agendado | sem_cliente
create or replace function public.garantia_pontualidade_processar()
returns jsonb
language plpgsql security definer set search_path to 'public'
as $$
declare
  v_estado   jsonb;
  v_ativa    boolean;
  v_tokens   integer := public._tj_int('garantia_pontualidade_tokens', 200, 1, 1000);
  v_atraso   integer := public._tj_int('garantia_pontualidade_atraso_min', 15, 1, 240);
  v_teto     integer := public._tj_int('garantia_pontualidade_teto_mensal_tokens', 12000, 0, 200000);
  r          record;
  v_dia      date;
  -- Teto do mês: mês de Lisboa em que o token é DADO (agora), não o da entrega. É o mês em que
  -- o fecho do contabilista o conta (bora_tokens.created_at). Um pedido entregue a 31 às 23:55
  -- e pago pelo cron a 1 às 00:03 conta para o mês novo.
  v_mes_atual date := (date_trunc('month', now() at time zone 'Europe/Lisbon'))::date;
  v_mes      integer;
  v_res      text;
  v_token_id uuid;
  v_chave    text;
  v_vistos   integer := 0;
  v_pagos    integer := 0;
begin
  -- Guarda: admin pelo JWT, ou ligação direta (cron). Nunca current_user.
  if not (coalesce(public.is_admin(), false) or session_user = 'postgres') then
    raise exception 'so_admin' using errcode = '42501';
  end if;
  -- O teto do mês e o limite do dia leem-se com dados acabados de gravar: só corre em READ
  -- COMMITTED (o normal do cron e do painel). Noutro nível de isolamento recusa, em vez de
  -- arriscar ler somas antigas e passar do teto.
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'garantia_pontualidade_processar: so corre em read committed' using errcode = '0A000';
  end if;
  -- Interruptor desligado: não avalia nem escreve nada.
  if not public._tj_bool('feature_garantia_pontualidade') then
    return jsonb_build_object('ok', true, 'vistos', 0, 'pagos', 0, 'motivo', 'interruptor_desligado');
  end if;
  -- Uma corrida de cada vez: o teto do mês e o limite do dia leem-se sem corridas a par.
  perform pg_advisory_xact_lock(hashtextextended('garantia_pontualidade', 0));
  v_estado := public._garantia_pontualidade_estado();
  v_ativa := coalesce((v_estado ->> 'ativa')::boolean, false);

  for r in
    select o.id, o.user_id, o.restaurant_id, o.assigned_driver_id, o.delivered_at, o.scheduled_for,
           coalesce(o.is_test_order, false) as teste,
           p.prometido_ate_garantia, p.hora_marcada_loja,
           round((extract(epoch from (o.delivered_at - p.prometido_ate_garantia)) / 60.0)::numeric, 1) as atraso
      from public.pedido_promessas p
      join public.orders o on o.id = p.order_id
     where o.status = 'delivered'
       and o.delivered_at is not null
       and o.delivered_at >= now() - interval '48 hours'
       -- 10 min de espera: dá tempo ao estafeta de reportar "cliente não atende / morada errada".
       and o.delivered_at <= now() - interval '10 minutes'
       and o.delivered_at > p.prometido_ate_garantia + make_interval(mins => v_atraso)
       and not exists (select 1 from public.garantia_pontualidade_pagamentos g where g.order_id = o.id)
     order by o.delivered_at
  loop
    v_vistos := v_vistos + 1;
    begin
      v_dia := (r.delivered_at at time zone 'Europe/Lisbon')::date;
      select coalesce(sum(g.tokens), 0)::integer into v_mes
        from public.garantia_pontualidade_pagamentos g
       where g.estado = 'pago' and g.mes_pago = v_mes_atual;
      v_res := case
        when r.scheduled_for is not null or r.hora_marcada_loja then 'agendado'
        when r.teste then 'teste'
        when r.user_id is null then 'sem_cliente'
        when public.is_demo_user(r.user_id) or public.is_demo_restaurant(r.restaurant_id)
             or public.is_demo_driver(r.assigned_driver_id) then 'demo'
        when public._tj_culpa_cliente(r.id) then 'culpa_cliente'
        when not v_ativa then 'garantia_desligada'
        when exists (select 1 from public.garantia_pontualidade_pagamentos g
                      where g.user_id = r.user_id and g.dia_lisboa = v_dia and g.estado = 'pago') then 'limite_diario'
        when v_mes + v_tokens > v_teto then 'teto_mensal'
        else 'pago' end;

      insert into public.garantia_pontualidade_pagamentos
        (order_id, user_id, restaurant_id, dia_lisboa, mes_pago, estado, tokens, atraso_min, detalhe)
      values
        (r.id, r.user_id, r.restaurant_id, v_dia, v_mes_atual, v_res, case when v_res = 'pago' then v_tokens else 0 end, r.atraso,
         jsonb_build_object('prometido_ate', r.prometido_ate_garantia, 'entregue_em', r.delivered_at,
                            'motivo_desligada', case when v_res = 'garantia_desligada' then v_estado ->> 'motivo' end,
                            'mes_tokens_antes', v_mes, 'teto_tokens', v_teto));

      if v_res = 'pago' then
        -- Crédito pela função oficial dos tokens (a mesma da entrega: 60 dias de validade).
        -- A chave 'garantia-pontualidade-<pedido>' é única em bora_tokens (source_order_id, role):
        -- mesmo que esta linha se repetisse, a função não daria tokens segunda vez.
        v_chave := 'garantia-pontualidade-' || r.id;
        v_token_id := public.add_tokens(r.user_id, 'client', v_tokens, v_chave);
        if v_token_id is null then
          select b.id into v_token_id from public.bora_tokens b
           where b.source_order_id = v_chave and b.role = 'client';
        end if;
        update public.garantia_pontualidade_pagamentos set token_id = v_token_id where order_id = r.id;
        v_pagos := v_pagos + 1;
        begin
          perform public._pedido_avisar_cliente(r.id, 'garantia_pontualidade',
            'Chegámos atrasados. Desculpa!',
            'O teu pedido chegou depois da hora prometida. Pusemos ' || v_tokens || ' tokens ('
            || replace(to_char(v_tokens * 0.005, 'FM999990.00'), '.', ',')
            || ' €) na tua conta para usares no próximo pedido.');
        exception when others then
          perform public._tj_erro('garantia_aviso_cliente', r.id, sqlerrm);
        end;
      elsif v_res = 'teto_mensal' then
        -- "Teto atingido": um aviso por mês no painel.
        if not exists (select 1 from public.admin_notifications n
                        where n.event_type = 'garantia_pontualidade_teto'
                          and n.entity_id = to_char(v_mes_atual, 'YYYY-MM')) then
          insert into public.admin_notifications (event_type, severity, entity_type, entity_id, summary, payload, deep_link)
          values ('garantia_pontualidade_teto', 'medium', 'garantia_pontualidade', to_char(v_mes_atual, 'YYYY-MM'),
                  'Garantia de pontualidade: teto do mês atingido (' || v_mes || ' de ' || v_teto
                  || ' tokens). Não paga mais neste mês.',
                  jsonb_build_object('mes', to_char(v_mes_atual, 'YYYY-MM'), 'mes_tokens', v_mes, 'teto_tokens', v_teto,
                                     'primeiro_pedido_sem_pagar', r.id),
                  '/admin/tempos-justos');
        end if;
      end if;
    exception when others then
      -- Um pedido com erro não trava os outros; a linha dele desfaz-se e o erro fica registado.
      perform public._tj_erro('garantia_processar', r.id, sqlerrm);
    end;
  end loop;

  return jsonb_build_object('ok', true, 'vistos', v_vistos, 'pagos', v_pagos, 'ativa', v_ativa,
                            'motivo', v_estado ->> 'motivo');
end $$;

-- ── 8. Painel admin ──────────────────────────────────────────────────────────
create or replace function public.admin_tempos_justos_painel()
returns jsonb
language plpgsql stable security definer set search_path to 'public'
as $$
begin
  if not coalesce(public.is_admin(), false) then
    raise exception 'so_admin' using errcode = '42501';
  end if;
  return jsonb_build_object(
    'estado', public._garantia_pontualidade_estado(),
    'definicoes', (select coalesce(jsonb_object_agg(s.key, s.value), '{}'::jsonb)
                     from public.platform_settings s where s.category = 'tempos_justos'),
    'ultima_corrida', (select to_jsonb(c) from public.tempos_justos_corridas c order by c.correu_em desc limit 1),
    'lojas', (select coalesce(jsonb_agg(x order by x.nome, x.dia_semana, x.faixa), '[]'::jsonb) from (
                select l.restaurant_id, coalesce(r.name, l.restaurant_id) as nome, r.category as tipo,
                       public._tj_cadeia(l.restaurant_id) as cadeia,
                       l.dia_semana, l.faixa, l.n,
                       l.aceit_med, l.aceit_p80, l.prep_med, l.prep_p80, l.recolha_med, l.recolha_p80,
                       l.total_med, l.total_p80, l.semestrada_med, l.semestrada_p80,
                       to_char(l.calculado_em at time zone 'Europe/Lisbon', 'DD/MM HH24:MI') as calculado
                  from public.tempos_justos_lojas l
                  left join public.restaurants r on r.id = l.restaurant_id) x),
    'promessas_agora', (select coalesce(jsonb_agg(y order by y.nome), '[]'::jsonb) from (
                select r.id as restaurant_id, r.name as nome, r.category as tipo,
                       public._tj_cadeia(r.id) as cadeia,
                       public._promessa_entrega_calcular(r.id, null, null) as promessa
                  from public.restaurants r
                 where coalesce(r.is_active_admin, true)) y),
    'referencias', (select coalesce(jsonb_agg(z order by z.tipo_loja nulls last, z.nome), '[]'::jsonb) from (
                select f.id, f.restaurant_id, f.tipo_loja, coalesce(r.name, f.restaurant_id) as nome,
                       f.de_min, f.ate_min, f.fonte, f.conferido, f.nota,
                       to_char(f.atualizado_em at time zone 'Europe/Lisbon', 'DD/MM/YYYY') as atualizado
                  from public.tempos_justos_referencias f
                  left join public.restaurants r on r.id = f.restaurant_id) z),
    'compensados', (select coalesce(jsonb_agg(w order by w.criado_em desc), '[]'::jsonb) from (
                select g.order_id, g.estado, g.tokens, g.atraso_min, g.criado_em,
                       to_char(g.criado_em at time zone 'Europe/Lisbon', 'DD/MM HH24:MI') as quando,
                       coalesce(r.name, g.restaurant_id) as loja, g.detalhe ->> 'motivo_desligada' as motivo_desligada
                  from public.garantia_pontualidade_pagamentos g
                  left join public.restaurants r on r.id = g.restaurant_id
                 order by g.criado_em desc limit 200) w),
    'erros_7d', (select count(*) from public.tempos_justos_erros e where e.criado_em > now() - interval '7 days'));
end $$;

-- Referência pública de uma loja ou de um tipo de loja (painel, ou o robô que lê a Glovo).
create or replace function public.admin_tempos_justos_referencia_gravar(
  p_restaurant_id text,
  p_tipo_loja     text,
  p_de_min        integer,
  p_ate_min       integer,
  p_fonte         text default 'manual',
  p_conferido     boolean default true,
  p_nota          text default null)
returns jsonb
language plpgsql security definer set search_path to 'public'
as $$
declare
  v_id bigint;
begin
  if not (coalesce(public.is_admin(), false) or session_user = 'postgres' or auth.role() = 'service_role') then
    raise exception 'so_admin' using errcode = '42501';
  end if;
  if (nullif(trim(coalesce(p_restaurant_id, '')), '') is null) = (nullif(trim(coalesce(p_tipo_loja, '')), '') is null) then
    return jsonb_build_object('ok', false, 'error', 'indicar_loja_ou_tipo');
  end if;
  if p_de_min is null or p_ate_min is null or p_de_min < 5 or p_de_min > 240 or p_ate_min > 300 or p_ate_min <= p_de_min then
    return jsonb_build_object('ok', false, 'error', 'minutos_invalidos');
  end if;
  if nullif(trim(coalesce(p_restaurant_id, '')), '') is not null then
    if not exists (select 1 from public.restaurants r where r.id = trim(p_restaurant_id)) then
      return jsonb_build_object('ok', false, 'error', 'loja_nao_encontrada');
    end if;
    insert into public.tempos_justos_referencias (restaurant_id, de_min, ate_min, fonte, conferido, nota, atualizado_por)
    values (trim(p_restaurant_id), p_de_min, p_ate_min, coalesce(nullif(trim(p_fonte), ''), 'manual'),
            coalesce(p_conferido, true), p_nota, auth.uid())
    on conflict (restaurant_id) where restaurant_id is not null do update
      set de_min = excluded.de_min, ate_min = excluded.ate_min, fonte = excluded.fonte,
          conferido = excluded.conferido, nota = excluded.nota, atualizado_em = now(), atualizado_por = auth.uid()
    returning id into v_id;
  else
    insert into public.tempos_justos_referencias (tipo_loja, de_min, ate_min, fonte, conferido, nota, atualizado_por)
    values (trim(p_tipo_loja), p_de_min, p_ate_min, coalesce(nullif(trim(p_fonte), ''), 'manual'),
            coalesce(p_conferido, true), p_nota, auth.uid())
    on conflict (tipo_loja) where tipo_loja is not null do update
      set de_min = excluded.de_min, ate_min = excluded.ate_min, fonte = excluded.fonte,
          conferido = excluded.conferido, nota = excluded.nota, atualizado_em = now(), atualizado_por = auth.uid()
    returning id into v_id;
  end if;
  return jsonb_build_object('ok', true, 'id', v_id);
end $$;

create or replace function public.admin_tempos_justos_referencia_apagar(p_id bigint)
returns jsonb
language plpgsql security definer set search_path to 'public'
as $$
declare
  v_n integer;
begin
  if not coalesce(public.is_admin(), false) then
    raise exception 'so_admin' using errcode = '42501';
  end if;
  delete from public.tempos_justos_referencias where id = p_id;
  get diagnostics v_n = row_count;
  return jsonb_build_object('ok', v_n > 0);
end $$;

-- Quem pode chamar o quê (só as funções NOVAS desta parte). No Supabase as funções novas
-- nascem abertas a "authenticated": fecha-se a todos e só depois se abre o que a app e o
-- painel chamam.
revoke all on function public._garantia_pontualidade_estado() from public, anon, authenticated;
revoke all on function public.garantia_pontualidade_processar() from public, anon, authenticated;
revoke all on function public.admin_tempos_justos_painel() from public, anon, authenticated;
revoke all on function public.admin_tempos_justos_referencia_gravar(text, text, integer, integer, text, boolean, text) from public, anon, authenticated;
revoke all on function public.admin_tempos_justos_referencia_apagar(bigint) from public, anon, authenticated;
grant execute on function public.admin_tempos_justos_painel() to authenticated;
grant execute on function public.admin_tempos_justos_referencia_gravar(text, text, integer, integer, text, boolean, text) to authenticated, service_role;
grant execute on function public.admin_tempos_justos_referencia_apagar(bigint) to authenticated;
grant execute on function public.garantia_pontualidade_processar() to authenticated, service_role;

-- ── 10. Crons ────────────────────────────────────────────────────────────────
-- O robô corre todas as noites (03:40 UTC); a garantia de 5 em 5 minutos.
do $crons$
begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    perform cron.schedule('tempos-justos-recalcular', '40 3 * * *', 'select public.tempos_justos_recalcular()');
    perform cron.schedule('garantia-pontualidade', '3-59/5 * * * *', 'select public.garantia_pontualidade_processar()');
  end if;
end $crons$;

-- ── 11. Fecho do contabilista: categoria própria para os tokens da garantia ─────────
-- fecho_contabilista_extras (de outra área: o fecho mensal) classifica os tokens dados aos
-- clientes pela chave bora_tokens.source_order_id. 'garantia-pontualidade-<pedido>' não é
-- um id de pedido, por isso caía em "outros". Aqui só se ACRESCENTA uma linha ao CASE, antes
-- da linha dos "pedidos":
--     when bt.source_order_id like 'garantia-pontualidade-%' then 'garantia_pontualidade'
-- Não se reescreve a função à mão: lê-se a definição que estiver em produção, acrescenta-se a
-- linha e volta-se a criar (mantém dono e permissões). Se a função não existir, se a linha já
-- lá estiver, ou se o sítio onde entra não aparecer exatamente uma vez, NÃO mexe e avisa.
-- O e-mail do fecho (fecho-mensal-contabilista) e o painel já mostram qualquer origem nova
-- ("garantia pontualidade"); não precisam de mudar.
do $fecho$
declare
  v_def  text;
  v_novo text;
  v_n    integer;
begin
  if to_regprocedure('public.fecho_contabilista_extras(integer,integer)') is null then
    raise notice 'fecho_contabilista_extras não existe: categoria da garantia não acrescentada';
    return;
  end if;
  v_def := pg_get_functiondef('public.fecho_contabilista_extras(integer,integer)'::regprocedure);
  if position('garantia-pontualidade-' in v_def) > 0 then
    raise notice 'fecho_contabilista_extras já tem a categoria da garantia';
    return;
  end if;
  select count(*) into v_n
    from regexp_matches(v_def, '\n(\s*)when bt\.source_order_id is not null', 'g');
  if v_n <> 1 then
    raise notice 'fecho_contabilista_extras: sítio da linha nova encontrado % vezes (esperava 1): não mexi', v_n;
    return;
  end if;
  v_novo := regexp_replace(v_def,
    '\n(\s*)(when bt\.source_order_id is not null)',
    E'\n\\1when bt.source_order_id like ''garantia-pontualidade-%'' then ''garantia_pontualidade''\n\\1\\2');
  execute v_novo;
end $fecho$;

