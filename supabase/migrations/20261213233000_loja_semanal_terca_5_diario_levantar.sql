-- Missão loja-semanal-terca-2026-12-13 · parte 5 (adendo 2 do Danilo, 13/12 20:22 e 20:28).
-- Aplicar DEPOIS das partes 2, 3 e 4 (regra 15: a Claude.ai aplica depois das 22:30).
--  a) Modo DIÁRIO (loja dos ovos): entrega todos os dias, nas janelas da loja; cada janela pode escolher-se
--     até rota_antecedencia_min (60) antes de começar; o carrinho mostra os próximos 7 dias.
--     dias_semana = null mantém o modo semanal (Guarda FC: terça, corte de domingo 23:59).
--  b) Levantar na loja do clube (Guarda FC): modo 'levantar' — sem taxa de entrega, fica a taxa de serviço;
--     o texto vem da configuração (levantar_texto) para mudar sem publicar.
--  c) Número da camisola de 0 a 99 (como no site) e as mesmas opções no produto do guarda-redes.
-- Dinheiro: só tira a taxa de entrega no levantamento (autorização do Danilo para os valores registada pela
-- Claude.ai no e2e). Backup das funções de dinheiro: public.bkp_fn_loja_semanal_20261213.
-- Reverter: voltar a aplicar pricing_calculate_loja e _orders_entrega_semanal_ins da parte 2,
--   entrega_semanal_opcoes/client_preparar_entrega_semanal/_es_datas das partes 2 e 1;
--   update loja_entrega_semanal set dias_semana = null, levantar_ligado = false.

-- 1) Configuração ---------------------------------------------------------------------------------------
alter table public.loja_entrega_semanal add column if not exists dias_semana smallint[];
alter table public.loja_entrega_semanal add column if not exists levantar_ligado boolean not null default false;
alter table public.loja_entrega_semanal add column if not exists levantar_texto text;
comment on column public.loja_entrega_semanal.dias_semana is
  'Modo diário: dias ISO (1=segunda … 7=domingo) com entrega. null = modo semanal (dia_semana + corte).';
comment on column public.loja_entrega_semanal.levantar_texto is
  'Texto do "Levantar na loja" no carrinho (o sítio exato). Muda-se aqui, sem publicar a app.';

update public.loja_entrega_semanal set dias_semana = '{1,2,3,4,5,6,7}'
 where restaurant_id = 'ovos-frescos-guarda' and dias_semana is null;
update public.loja_entrega_semanal
   set levantar_ligado = true,
       levantar_texto = coalesce(levantar_texto, 'Levantar na loja do clube — Estádio Municipal da Guarda')
 where restaurant_id = 'guarda-fc-loja';

alter table public.pedido_entrega_semanal drop constraint if exists pedido_entrega_semanal_modo_check;
alter table public.pedido_entrega_semanal add constraint pedido_entrega_semanal_modo_check
  check (modo in ('terca', 'rapida', 'levantar'));
alter table public.pedido_entrega_semanal_pendente drop constraint if exists pedido_entrega_semanal_pendente_modo_check;
alter table public.pedido_entrega_semanal_pendente add constraint pedido_entrega_semanal_pendente_modo_check
  check (modo in ('terca', 'rapida', 'levantar'));

-- 2) Datas e janelas ---------------------------------------------------------------------------------------
-- Quantas datas o cliente vê: 7 no modo diário, 2 no semanal.
create or replace function public._es_n_datas(p_rid text)
returns integer language sql stable security definer set search_path to 'public' as $$
  select case when c.dias_semana is not null and cardinality(c.dias_semana) > 0 then 7 else 2 end
    from public.loja_entrega_semanal c where c.restaurant_id = p_rid;
$$;

-- Uma janela de um dia ainda se pode escolher? Diário: até a antecedência antes de começar. Semanal: até ao corte.
create or replace function public._es_janela_aberta(p_rid text, p_data date, p_janela jsonb, p_agora timestamptz default now())
returns boolean language plpgsql stable security definer set search_path to 'public' as $$
declare c record;
begin
  select * into c from public.loja_entrega_semanal where restaurant_id = p_rid;
  if c.restaurant_id is null or p_janela is null then return false; end if;
  if c.dias_semana is not null and cardinality(c.dias_semana) > 0 then
    return extract(isodow from p_data)::int = any (c.dias_semana)
       and public._es_ts(p_data, p_janela->>'inicio') - make_interval(mins => c.rota_antecedencia_min) > p_agora;
  end if;
  return extract(isodow from p_data)::int = c.dia_semana and p_agora <= public._es_corte(p_rid, p_data);
end $$;

-- Próximas datas ainda abertas. Modo diário: dias da lista com pelo menos uma janela aberta (corte = a última
-- janela do dia menos a antecedência), até p_n dias. Modo semanal: igual à parte 1.
create or replace function public._es_datas(p_rid text, p_agora timestamptz default now(), p_n integer default 2)
returns table(data_entrega date, corte timestamptz)
language plpgsql stable security definer set search_path to 'public' as $$
declare
  c record; d date; v_corte timestamptz; v_n int := 0; v_ult text;
begin
  select * into c from public.loja_entrega_semanal where restaurant_id = p_rid;
  if c.restaurant_id is null then return; end if;
  d := (p_agora at time zone 'Europe/Lisbon')::date;
  if c.dias_semana is not null and cardinality(c.dias_semana) > 0 then
    select max(j->>'inicio') into v_ult from jsonb_array_elements(c.janelas) j;
    for i in 0..20 loop
      if extract(isodow from d + i)::int = any (c.dias_semana) then
        v_corte := public._es_ts(d + i, v_ult) - make_interval(mins => c.rota_antecedencia_min);
        if p_agora < v_corte then
          data_entrega := d + i; corte := v_corte; v_n := v_n + 1;
          return next;
          exit when v_n >= p_n;
        end if;
      end if;
    end loop;
    return;
  end if;
  for i in 0..35 loop
    if extract(isodow from d + i)::int = c.dia_semana then
      v_corte := public._es_corte(p_rid, d + i);
      if p_agora <= v_corte then
        data_entrega := d + i; corte := v_corte; v_n := v_n + 1;
        return next;
        exit when v_n >= p_n;
      end if;
    end if;
  end loop;
end $$;

-- 3) O que a app pergunta ---------------------------------------------------------------------------------
create or replace function public.entrega_semanal_opcoes(p_restaurant_id text)
returns jsonb language plpgsql stable security definer set search_path to 'public' as $$
declare
  c record; v_datas jsonb := '[]'::jsonb; d record; v_jan jsonb; v_rap boolean; v_motivo text; v_diario boolean;
  v_dias text[] := array['segunda-feira','terça-feira','quarta-feira','quinta-feira','sexta-feira','sábado','domingo'];
begin
  select * into c from public.loja_entrega_semanal where restaurant_id = p_restaurant_id;
  if c.restaurant_id is null or not c.ligado then
    return jsonb_build_object('ligado', false);
  end if;
  v_diario := c.dias_semana is not null and cardinality(c.dias_semana) > 0;
  for d in select * from public._es_datas(p_restaurant_id, now(), public._es_n_datas(p_restaurant_id)) loop
    select coalesce(jsonb_agg(jsonb_build_object(
             'id', j->>'id', 'nome', j->>'nome', 'inicio', j->>'inicio', 'fim', j->>'fim',
             'inicio_ts', public._es_ts(d.data_entrega, j->>'inicio'),
             'fim_ts', public._es_ts(d.data_entrega, j->>'fim')) order by j->>'inicio'), '[]'::jsonb)
      into v_jan from jsonb_array_elements(c.janelas) j
     where public._es_janela_aberta(p_restaurant_id, d.data_entrega, j, now());
    if jsonb_array_length(v_jan) > 0 then
      v_datas := v_datas || jsonb_build_array(jsonb_build_object(
        'data', d.data_entrega, 'rotulo', public._es_rotulo_data(d.data_entrega),
        'corte', d.corte, 'janelas', v_jan));
    end if;
  end loop;

  v_rap := c.entrega_rapida_ligada;
  if not v_rap then v_motivo := 'desligada';
  elsif not coalesce((public.is_partner_open(p_restaurant_id, now())->>'is_open')::boolean, false) then
    v_rap := false; v_motivo := 'loja_fechada';
  end if;

  return jsonb_build_object(
    'ligado', true,
    'restaurant_id', p_restaurant_id,
    'modo_diario', v_diario,
    'taxa_entrega', round(c.taxa_entrega_cents / 100.0, 2),
    'taxa_servico', round(c.taxa_servico_cents / 100.0, 2),
    'corte_texto', case when v_diario
                     then 'Cada janela fecha ' || c.rota_antecedencia_min || ' minutos antes de começar.'
                     else 'Encomendas até ' || v_dias[c.corte_dia] || ' às ' || to_char(c.corte_hora, 'HH24:MI')
                          || ' seguem na ' || v_dias[c.dia_semana] || ' seguinte.' end,
    'datas', v_datas,
    'rapida', jsonb_build_object('ligada', c.entrega_rapida_ligada, 'disponivel', v_rap,
                                 'taxa', round(c.taxa_rapida_cents / 100.0, 2), 'motivo', v_motivo),
    'levantar', jsonb_build_object('disponivel', coalesce(c.levantar_ligado, false),
                                   'texto', coalesce(nullif(btrim(c.levantar_texto), ''), 'Levantar na loja')));
end $$;
revoke all on function public.entrega_semanal_opcoes(text) from public, anon;
grant execute on function public.entrega_semanal_opcoes(text) to authenticated, service_role;

-- 4) O cliente escolhe (terça/dia + janela, rápida ou levantar) ----------------------------------------------
create or replace function public.client_preparar_entrega_semanal(
  p_restaurant_id text, p_modo text, p_data date default null, p_janela text default null)
returns jsonb language plpgsql volatile security definer set search_path to 'public' as $$
declare
  v_uid uuid := auth.uid(); c record; v_j jsonb; v_ini timestamptz; v_fim timestamptz; v_id uuid;
begin
  if v_uid is null then return jsonb_build_object('ok', false, 'error', 'sem_sessao'); end if;
  select * into c from public.loja_entrega_semanal where restaurant_id = p_restaurant_id and ligado;
  if c.restaurant_id is null then return jsonb_build_object('ok', false, 'error', 'loja_sem_entrega_semanal'); end if;
  if p_modo not in ('terca', 'rapida', 'levantar') then return jsonb_build_object('ok', false, 'error', 'modo_invalido'); end if;

  if p_modo = 'terca' then
    if p_data is null or not exists (select 1 from public._es_datas(p_restaurant_id, now(), public._es_n_datas(p_restaurant_id)) d
                                      where d.data_entrega = p_data) then
      return jsonb_build_object('ok', false, 'error', 'data_fora_do_prazo');
    end if;
    v_j := public._es_janela(p_restaurant_id, p_janela);
    if v_j is null then return jsonb_build_object('ok', false, 'error', 'janela_invalida'); end if;
    if not public._es_janela_aberta(p_restaurant_id, p_data, v_j, now()) then
      return jsonb_build_object('ok', false, 'error', 'janela_fechada');
    end if;
    v_ini := public._es_ts(p_data, v_j->>'inicio');
    v_fim := public._es_ts(p_data, v_j->>'fim');
  elsif p_modo = 'rapida' and not c.entrega_rapida_ligada then
    return jsonb_build_object('ok', false, 'error', 'rapida_desligada');
  elsif p_modo = 'levantar' and not coalesce(c.levantar_ligado, false) then
    return jsonb_build_object('ok', false, 'error', 'levantar_desligado');
  end if;

  update public.pedido_entrega_semanal_pendente set substituida_em = now()
   where user_id = v_uid and restaurant_id = p_restaurant_id and usado_em is null and substituida_em is null;
  insert into public.pedido_entrega_semanal_pendente
    (user_id, restaurant_id, modo, data_entrega, janela_id, inicio, fim)
  values (v_uid, p_restaurant_id, p_modo,
          case when p_modo = 'terca' then p_data end,
          case when p_modo = 'terca' then p_janela end, v_ini, v_fim)
  returning id into v_id;

  return jsonb_build_object('ok', true, 'id', v_id, 'modo', p_modo, 'data', p_data, 'janela', p_janela,
    'scheduled_for', v_ini,
    'taxa_entrega', round((case when p_modo = 'rapida' then c.taxa_rapida_cents
                                when p_modo = 'levantar' then 0 else c.taxa_entrega_cents end) / 100.0, 2),
    'taxa_servico', round(c.taxa_servico_cents / 100.0, 2));
end $$;

-- 5) Preço: o levantamento não paga entrega (cópia da parte 2 + o caso 'levantar') -------------------------
CREATE OR REPLACE FUNCTION public.pricing_calculate_loja(p_service_type text, p_subtotal numeric, p_distance_km numeric, p_is_partner_store boolean, p_apartment_delivery boolean, p_is_stacked_partner boolean, p_bag_count integer, p_restaurant_id text)
 RETURNS TABLE(delivery_fee numeric, service_fee numeric, platform_commission numeric, driver_earnings numeric, customer_total numeric, partner_markup_hidden numeric, bag_fee numeric)
 LANGUAGE plpgsql
 STABLE
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  r RECORD;
  s jsonb;
  v_sub NUMERIC;
  v_apt NUMERIC := 0;
  v_apt_driver NUMERIC := 0;
  v_poupado NUMERIC;
  v_fixo NUMERIC;
  v_liquido NUMERIC;
  v_min_parceiro INTEGER;
  v_emb NUMERIC;
  v_markup NUMERIC;
  v_sem public.loja_entrega_semanal;
  v_modo TEXT;
BEGIN
  SELECT * INTO r FROM public.pricing_calculate(p_service_type, p_subtotal, p_distance_km,
    p_is_partner_store, p_apartment_delivery, p_is_stacked_partner, COALESCE(p_bag_count, 0));

  v_sub := GREATEST(0.0, ROUND(COALESCE(p_subtotal, 0.0), 2));

  IF NOT COALESCE(p_is_partner_store, false)
     AND p_service_type IN ('restaurant', 'storeShopping')
     AND p_restaurant_id IS NOT NULL
     AND EXISTS (SELECT 1 FROM public.restaurants x
                  WHERE x.id = p_restaurant_id
                    AND x.free_delivery_min_cents IS NOT NULL
                    AND NOT COALESCE(x.is_partner, false)
                    AND ROUND(v_sub * 100) >= x.free_delivery_min_cents) THEN
    SELECT jsonb_object_agg(key, value) INTO s FROM public.platform_settings;
    IF p_apartment_delivery THEN
      v_apt        := ((s->>'apartment_surcharge_total_cents')::NUMERIC) / 100.0;
      v_apt_driver := ((s->>'apartment_driver_share_cents')::NUMERIC) / 100.0;
    END IF;
    -- só a taxa base (primeiros 4 km) é grátis; km extra e suplemento de apartamento pagam-se
    v_poupado := LEAST(GREATEST(0, r.delivery_fee - COALESCE(v_apt, 0)),
                       COALESCE(((s->>'delivery_base_fee_cents')::NUMERIC) / 100.0, 0));
    v_fixo := ROUND(((s->>'driver_base_fee_cents')::NUMERIC) / 100.0
                  + CASE WHEN p_service_type = 'storeShopping'
                         THEN ((s->>'driver_surcharge_cents')::NUMERIC) / 100.0 ELSE 0 END
                  + ((s->>'driver_per_km_cents')::NUMERIC) / 100.0 * GREATEST(1.0, COALESCE(p_distance_km, 1.0))
                  + COALESCE(v_apt_driver, 0), 2);
    v_liquido := GREATEST(0, ROUND(v_sub * (s->>'non_partner_markup_pct')::NUMERIC, 2)
                           + (r.delivery_fee - v_poupado) + r.service_fee - v_fixo);
    r.driver_earnings := ROUND(v_fixo + ROUND(v_liquido * (s->>'driver_profit_share_pct')::NUMERIC, 2), 2);
    r.delivery_fee    := ROUND(r.delivery_fee - v_poupado, 2);
    r.customer_total  := ROUND(r.customer_total - v_poupado, 2);
  END IF;

  -- 28/10/2026: loja PARCEIRA com entrega grátis a partir de um valor — só a taxa base sai.
  IF COALESCE(p_is_partner_store, false)
     AND NOT COALESCE(p_is_stacked_partner, false)
     AND p_service_type IN ('restaurant', 'storeShopping')
     AND p_restaurant_id IS NOT NULL THEN
    SELECT x.free_delivery_min_cents INTO v_min_parceiro
      FROM public.restaurants x
     WHERE x.id = p_restaurant_id AND COALESCE(x.is_partner, false);
    IF v_min_parceiro IS NOT NULL AND ROUND(v_sub * 100) >= v_min_parceiro THEN
      SELECT jsonb_object_agg(key, value) INTO s FROM public.platform_settings;
      v_poupado := LEAST(GREATEST(r.delivery_fee, 0),
                         COALESCE(((s->>'delivery_base_fee_cents')::NUMERIC) / 100.0, 0));
      r.delivery_fee   := ROUND(r.delivery_fee - v_poupado, 2);
      r.customer_total := ROUND(r.customer_total - v_poupado, 2);
    END IF;
  END IF;

  -- 14/11/2026 farmácias parceiras (AUTORIZO do Danilo 13/11 e 14/11 11:44/11:48): o preço dos produtos é o da
  -- Glovo e vai todo para a farmácia (sem markup oculto nem comissão no pedido). O cliente paga subtotal + taxa
  -- de serviço (pharmacy_service_fee_fixed_cents + client_service_fee_pct do subtotal, numa linha só) + entrega
  -- (a mesma de sempre). Sem saco. A taxa de pedido pequeno soma-se à parte (small_order_fee_calc).
  IF COALESCE(p_is_partner_store, false)
     AND p_service_type IN ('restaurant', 'storeShopping')
     AND public._e_farmacia_parceira(p_restaurant_id) THEN
    SELECT jsonb_object_agg(key, value) INTO s FROM public.platform_settings;
    SELECT COALESCE(x.app_markup_pct, 0) INTO v_markup FROM public.restaurants x WHERE x.id = p_restaurant_id;
    IF v_markup > 0 THEN
      -- 23/11/2026 farmácia com markup (Rego, AUTORIZO do Danilo 23/11 13:36): o markup já vem dentro do preço
      -- do produto (balcão × (1 + markup)) e fica para a Bora; taxa de serviço = só client_service_fee_pct do
      -- subtotal (sem os 0,99 € fixos); sem saco; entrega igual; pedido pequeno à parte, como nas farmácias.
      r.service_fee := ROUND(v_sub * COALESCE((s->>'client_service_fee_pct')::NUMERIC, 0), 2);
      r.partner_markup_hidden := 0;
      r.platform_commission := ROUND(v_sub - ROUND(v_sub / (1 + v_markup), 2), 2)
                             + CASE WHEN COALESCE(p_apartment_delivery, false)
                                    THEN ROUND(COALESCE((s->>'apartment_platform_share_cents')::NUMERIC, 0) / 100.0, 2)
                                    ELSE 0 END;
    ELSE
      r.service_fee := ROUND(COALESCE((s->>'pharmacy_service_fee_fixed_cents')::NUMERIC, 0) / 100.0
                             + v_sub * COALESCE((s->>'client_service_fee_pct')::NUMERIC, 0), 2);
      r.partner_markup_hidden := 0;
      r.platform_commission := CASE WHEN COALESCE(p_apartment_delivery, false)
                                    THEN ROUND(COALESCE((s->>'apartment_platform_share_cents')::NUMERIC, 0) / 100.0, 2)
                                    ELSE 0 END;
    END IF;
    r.bag_fee := 0;
    r.customer_total := ROUND(v_sub + r.service_fee + r.delivery_fee + r.bag_fee, 2);
  END IF;

  -- 23/11/2026 embalagem da loja (AUTORIZO do Danilo 23/11 10:44): em vez do saco, o valor da loja; vai 100 % para a loja.
  IF p_service_type = 'restaurant' AND p_restaurant_id IS NOT NULL THEN
    v_emb := public.embalagem_loja_valor(p_restaurant_id, v_sub);
    IF v_emb IS NOT NULL THEN
      r.customer_total := ROUND(r.customer_total - COALESCE(r.bag_fee, 0) + v_emb, 2);
      r.bag_fee := v_emb;
    END IF;
  END IF;

  -- 13/12/2026 loja semanal de terça (missão loja-semanal-terca-2026-12-13 + adendo 1, autorização do Danilo):
  -- preço de balcão sem margem nem comissão; entrega fixa (terça) ou rápida; taxa de serviço fixa; sem saco
  -- nem embalagem. O modo vem da marcação do cliente (_es_modo). Na terça o estafeta não ganha aqui: a rota
  -- paga-se pela tabela quando é atribuída. Na rápida o estafeta ganha o valor fixo da loja.
  IF p_restaurant_id IS NOT NULL AND public._e_loja_semanal(p_restaurant_id) THEN
    v_sem := public._es_cfg(p_restaurant_id);
    v_modo := public._es_modo(p_restaurant_id);
    -- Adendo 2 (13/12): 'levantar' = Levantar na loja do clube, sem taxa de entrega (fica o serviço).
    r.delivery_fee := ROUND((CASE WHEN v_modo = 'rapida' THEN v_sem.taxa_rapida_cents
                                  WHEN v_modo = 'levantar' THEN 0
                                  ELSE v_sem.taxa_entrega_cents END) / 100.0, 2);
    r.service_fee := ROUND(v_sem.taxa_servico_cents / 100.0, 2);
    r.platform_commission := 0;
    r.partner_markup_hidden := 0;
    r.bag_fee := 0;
    r.driver_earnings := CASE WHEN v_modo = 'rapida' THEN ROUND(v_sem.ganho_rapida_cents / 100.0, 2) ELSE 0 END;
    r.customer_total := ROUND(v_sub + r.delivery_fee + r.service_fee, 2);
  END IF;

  RETURN QUERY SELECT r.delivery_fee, r.service_fee, r.platform_commission, r.driver_earnings,
                      r.customer_total, r.partner_markup_hidden, r.bag_fee;
END;
$function$;

-- 6) O pedido: 'levantar' segue como ir buscar; datas do modo diário -----------------------------------------
create or replace function public._orders_entrega_semanal_ins()
returns trigger language plpgsql security definer set search_path to 'public' as $$
declare
  c record; p record; v_paid boolean; v_modo text; v_data date; v_jan text; v_j jsonb;
  v_ini timestamptz; v_fim timestamptz; v_mov date; v_delta numeric;
  v_items jsonb := '[]'::jsonb; v_it jsonb; v_opts jsonb; v_o jsonb; v_g record; v_txt text; v_mudou boolean := false;
begin
  if NEW.restaurant_id is null or not public._e_loja_semanal(NEW.restaurant_id) then return NEW; end if;
  select * into c from public.loja_entrega_semanal where restaurant_id = NEW.restaurant_id;
  v_paid := NEW.payment_intent_id is not null and coalesce(NEW.payment_status, '') = 'paid';

  select * into p from public.pedido_entrega_semanal_pendente x
   where x.user_id = NEW.user_id and x.restaurant_id = NEW.restaurant_id
     and x.usado_em is null and x.substituida_em is null
     and (x.expira_em > now() or (v_paid and x.criado_em > now() - interval '1 day'))
   order by x.criado_em desc limit 1;

  if p.id is null then
    if not v_paid then
      raise exception 'ENTREGA_SEMANAL_SEM_ESCOLHA: Escolha o dia e a hora da entrega antes de confirmar. Se não vir essa opção, atualize a app.'
        using errcode = 'P0001', hint = 'ENTREGA_SEMANAL_SEM_ESCOLHA';
    end if;
    v_modo := 'terca';  -- já pago sem marcação: vai para a próxima terça, 1.ª janela, e o Danilo é avisado
  else
    v_modo := p.modo; v_data := p.data_entrega; v_jan := p.janela_id;
  end if;

  if v_modo = 'levantar' then
    -- Adendo 2 (13/12): Levantar na loja do clube. O pedido segue como "ir buscar" (sem estafeta, com
    -- código de levantamento); sem taxa de entrega. Criado pelo servidor depois do cartão (sem a marcação
    -- no preço): tira a taxa de terça que o preço levou, como a rápida soma a diferença dela.
    if not coalesce(c.levantar_ligado, false) and not v_paid then
      raise exception 'LEVANTAR_INDISPONIVEL: Esta loja não tem levantamento. Escolha a entrega.'
        using errcode = 'P0001', hint = 'LEVANTAR_INDISPONIVEL';
    end if;
    if auth.uid() is null and coalesce(NEW.delivery_fee, 0) > 0 then
      v_delta := -round(NEW.delivery_fee, 2);
      NEW.delivery_fee := 0;
      NEW.price := round(coalesce(NEW.price, 0) + v_delta, 2);
      if NEW.final_total is not null then NEW.final_total := round(NEW.final_total + v_delta, 2); end if;
      if NEW.payment_buffer_total is not null then NEW.payment_buffer_total := NEW.payment_buffer_total + v_delta::float8; end if;
      if NEW.customer_total is not null then NEW.customer_total := round(NEW.customer_total + v_delta, 2); end if;
      if NEW.total is not null then NEW.total := round(NEW.total + v_delta, 2); end if;
    end if;
    NEW.service_type := 'takeaway';
    NEW.order_type := 'takeaway';
    NEW.driver_earnings := 0;
    NEW.takeaway_pickup_code := coalesce(NEW.takeaway_pickup_code, upper(substring(md5(NEW.id) from 1 for 6)));
    NEW.scheduled_for := null;
  elsif v_modo = 'rapida' then
    if not c.entrega_rapida_ligada and not v_paid then
      raise exception 'ENTREGA_RAPIDA_INDISPONIVEL: A entrega rápida não está disponível agora nesta loja. Escolha a entrega de terça.'
        using errcode = 'P0001', hint = 'ENTREGA_RAPIDA_INDISPONIVEL';
    end if;
    if auth.uid() is null then
      -- Pedido criado pelo servidor depois do cartão (finalize-order-from-intent): o preço foi calculado sem a
      -- marcação; o cartão cobrou o valor do carrinho (com a rápida). Soma a diferença, como o pedido pequeno.
      v_delta := round((c.taxa_rapida_cents - c.taxa_entrega_cents) / 100.0, 2);
      NEW.delivery_fee := round(coalesce(NEW.delivery_fee, 0) + v_delta, 2);
      NEW.price := round(coalesce(NEW.price, 0) + v_delta, 2);
      if NEW.final_total is not null then NEW.final_total := round(NEW.final_total + v_delta, 2); end if;
      if NEW.payment_buffer_total is not null then NEW.payment_buffer_total := NEW.payment_buffer_total + v_delta::float8; end if;
      if NEW.customer_total is not null then NEW.customer_total := round(NEW.customer_total + v_delta, 2); end if;
      if NEW.total is not null then NEW.total := round(NEW.total + v_delta, 2); end if;
      NEW.driver_earnings := round(c.ganho_rapida_cents / 100.0, 2);
    end if;
    NEW.scheduled_for := null;
  else
    if v_data is null or not exists (select 1 from public._es_datas(NEW.restaurant_id, now(), public._es_n_datas(NEW.restaurant_id)) d
                                      where d.data_entrega = v_data) then
      v_mov := v_data;  -- passou o corte: segue na terça seguinte, mesma janela
      select d.data_entrega into v_data from public._es_datas(NEW.restaurant_id, now(), 1) d;
    end if;
    v_j := public._es_janela(NEW.restaurant_id, v_jan);
    if v_j is null then v_j := c.janelas->0; v_jan := v_j->>'id'; end if;
    v_ini := public._es_ts(v_data, v_j->>'inicio');
    v_fim := public._es_ts(v_data, v_j->>'fim');
    NEW.scheduled_for := v_ini;
  end if;

  -- Opções com texto (nome/número): validar e pôr o nome em maiúsculas.
  if jsonb_typeof(NEW.items) = 'array' then
    for v_it in select e.value from jsonb_array_elements(NEW.items) e loop
      if jsonb_typeof(v_it->'selected_options') = 'array' then
        v_opts := '[]'::jsonb;
        for v_o in select e.value from jsonb_array_elements(v_it->'selected_options') e loop
          select g.* into v_g from public.product_option_groups g
           where g.product_id = v_it->>'productId' and g.name = v_o->>'group' and g.input_tipo is not null
           limit 1;
          if v_g.id is not null and jsonb_array_length(coalesce(v_o->'items', '[]'::jsonb)) > 0 then
            v_txt := btrim(coalesce(v_o->>'texto', ''));
            if v_g.input_tipo = 'texto' then
              v_txt := upper(v_txt);
              if v_txt = '' or char_length(v_txt) > coalesce(v_g.input_max_len, 12)
                 or v_txt !~ '^[A-ZÀ-ÖØ-Þ .''-]+$' then
                if not v_paid then
                  raise exception 'OPCAO_TEXTO_INVALIDA: %: escreva até % letras.', v_g.name, coalesce(v_g.input_max_len, 12)
                    using errcode = 'P0001', hint = 'OPCAO_TEXTO_INVALIDA';
                end if;
              end if;
            else
              if v_txt !~ '^[0-9]{1,3}$' or v_txt::int < coalesce(v_g.input_min, 0)
                 or v_txt::int > coalesce(v_g.input_max, 999) then
                if not v_paid then
                  raise exception 'OPCAO_TEXTO_INVALIDA: %: escolha um número de % a %.', v_g.name,
                    coalesce(v_g.input_min, 0), coalesce(v_g.input_max, 999)
                    using errcode = 'P0001', hint = 'OPCAO_TEXTO_INVALIDA';
                end if;
              end if;
            end if;
            if v_txt is distinct from (v_o->>'texto') then v_o := v_o || jsonb_build_object('texto', v_txt); v_mudou := true; end if;
          end if;
          v_g := null;
          v_opts := v_opts || jsonb_build_array(v_o);
        end loop;
        v_it := v_it || jsonb_build_object('selected_options', v_opts);
      end if;
      v_items := v_items || jsonb_build_array(v_it);
    end loop;
    if v_mudou then NEW.items := v_items; end if;
  end if;

  if p.id is not null then
    update public.pedido_entrega_semanal_pendente set usado_em = now(), order_id = NEW.id where id = p.id;
  end if;
  insert into public.pedido_entrega_semanal
    (order_id, restaurant_id, user_id, modo, data_entrega, janela_id, janela_nome, inicio, fim, teste, movido_do_dia)
  values (NEW.id, NEW.restaurant_id, NEW.user_id, v_modo,
          case when v_modo = 'terca' then v_data end, case when v_modo = 'terca' then v_jan end,
          case when v_modo = 'terca' then v_j->>'nome' end, v_ini, v_fim,
          -- o gatilho que marca o pedido de teste (a_trg_pedido_demo_caixa_fechada) corre depois deste
          coalesce(NEW.is_test_order, false)
            or (coalesce(NEW.payment_method, '') = 'cash' and public._modo_demo_loja(NEW.restaurant_id, NEW.user_id)),
          v_mov)
  on conflict (order_id) do nothing;
  return NEW;
end $$;

-- 7) Painel: os campos novos podem mudar-se no ecrã "Entregas semanais" ---------------------------------------
create or replace function public.admin_entrega_semanal_extra_guardar(p_restaurant_id text, p_cfg jsonb)
returns jsonb language plpgsql volatile security definer set search_path to 'public' as $$
declare a record; v_antes jsonb; v_depois jsonb; k text; v_dias smallint[];
begin
  select * into a from public._es_admin_guard() as (admin_id uuid, admin_email text);
  for k in select jsonb_object_keys(coalesce(p_cfg, '{}'::jsonb)) loop
    if k not in ('dias_semana', 'levantar_ligado', 'levantar_texto') then
      return jsonb_build_object('ok', false, 'error', 'campo_desconhecido', 'campo', k);
    end if;
  end loop;
  if p_cfg ? 'dias_semana' and jsonb_typeof(p_cfg->'dias_semana') = 'array' then
    select array_agg(distinct (e)::smallint order by (e)::smallint) into v_dias
      from jsonb_array_elements_text(p_cfg->'dias_semana') e;
    if exists (select 1 from unnest(v_dias) x where x < 1 or x > 7) then
      return jsonb_build_object('ok', false, 'error', 'dias_invalidos');
    end if;
  end if;
  select to_jsonb(c) into v_antes from public.loja_entrega_semanal c where restaurant_id = p_restaurant_id;
  if v_antes is null then return jsonb_build_object('ok', false, 'error', 'loja_sem_entrega_semanal'); end if;
  update public.loja_entrega_semanal c set
    dias_semana = case when p_cfg ? 'dias_semana' then v_dias else c.dias_semana end,
    levantar_ligado = coalesce((p_cfg->>'levantar_ligado')::boolean, c.levantar_ligado),
    levantar_texto = case when p_cfg ? 'levantar_texto' then nullif(btrim(p_cfg->>'levantar_texto'), '') else c.levantar_texto end,
    atualizado_em = now(), atualizado_por = a.admin_email
  where c.restaurant_id = p_restaurant_id;
  select to_jsonb(c) into v_depois from public.loja_entrega_semanal c where restaurant_id = p_restaurant_id;
  insert into public.admin_audit_log (admin_id, admin_email, action, entity_type, entity_id_text, details)
  values (a.admin_id, a.admin_email, 'entrega_semanal_config', 'restaurant', p_restaurant_id,
          jsonb_build_object('antes', v_antes, 'depois', v_depois));
  return jsonb_build_object('ok', true, 'config', v_depois);
end $$;

-- 8) Camisola: número 0–99 (como no site) e as mesmas opções no guarda-redes (se o produto já existir) ----------
update public.product_option_groups set input_min = 0, description = 'Número nas costas (0 a 99)', updated_at = now()
 where id = 'gfc-camisola-2627-numero';

insert into public.product_option_groups
  (id, product_id, name, description, is_required, min_choices, max_choices, sort_order,
   input_tipo, input_max_len, input_min, input_max)
select g.id, 'gfc-camisola-gr-2026-27', g.name, g.description, g.is_required, g.min_choices, g.max_choices, g.sort_order,
       g.input_tipo, g.input_max_len, g.input_min, g.input_max
  from (values
    ('gfc-camisola-gr-2627-tamanho', 'Tamanho', 'Escolhe o tamanho', true, 1, 1, 1, null::text, null::int, null::int, null::int),
    ('gfc-camisola-gr-2627-nome', 'Nome', 'Nome nas costas (até 12 letras)', false, 0, 1, 2, 'texto', 12, null, null),
    ('gfc-camisola-gr-2627-numero', 'Número', 'Número nas costas (0 a 99)', false, 0, 1, 3, 'numero', null, 0, 99)
  ) as g(id, name, description, is_required, min_choices, max_choices, sort_order, input_tipo, input_max_len, input_min, input_max)
 where exists (select 1 from public.products p where p.id = 'gfc-camisola-gr-2026-27')
on conflict (id) do nothing;

insert into public.product_option_items (id, group_id, name, price_add, is_available, sort_order)
select i.id, i.group_id, i.name, i.price_add, true, i.sort_order
  from (values
    ('gfc-camisola-gr-2627-tamanho-s',   'gfc-camisola-gr-2627-tamanho', 'S',   0.00, 1),
    ('gfc-camisola-gr-2627-tamanho-m',   'gfc-camisola-gr-2627-tamanho', 'M',   0.00, 2),
    ('gfc-camisola-gr-2627-tamanho-l',   'gfc-camisola-gr-2627-tamanho', 'L',   0.00, 3),
    ('gfc-camisola-gr-2627-tamanho-xl',  'gfc-camisola-gr-2627-tamanho', 'XL',  0.00, 4),
    ('gfc-camisola-gr-2627-tamanho-xxl', 'gfc-camisola-gr-2627-tamanho', 'XXL', 0.00, 5),
    ('gfc-camisola-gr-2627-nome-sim',    'gfc-camisola-gr-2627-nome',    'Com nome',   5.00, 1),
    ('gfc-camisola-gr-2627-numero-sim',  'gfc-camisola-gr-2627-numero',  'Com número', 5.00, 1)
  ) as i(id, group_id, name, price_add, sort_order)
 where exists (select 1 from public.product_option_groups g where g.id = i.group_id)
on conflict (id) do nothing;

-- Permissões
revoke all on function public._es_n_datas(text) from public, anon;
revoke all on function public._es_janela_aberta(text, date, jsonb, timestamptz) from public, anon;
revoke all on function public._es_datas(text, timestamptz, integer) from public, anon;
revoke all on function public.client_preparar_entrega_semanal(text, text, date, text) from public, anon;
grant execute on function public.client_preparar_entrega_semanal(text, text, date, text) to authenticated;
revoke all on function public._orders_entrega_semanal_ins() from public, anon, authenticated;
revoke all on function public.admin_entrega_semanal_extra_guardar(text, jsonb) from public, anon;
grant execute on function public.admin_entrega_semanal_extra_guardar(text, jsonb) to authenticated;
