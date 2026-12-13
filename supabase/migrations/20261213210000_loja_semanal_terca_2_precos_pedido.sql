-- Missão loja-semanal-terca-2026-12-13, parte 2: adendo 1 + preços + o pedido nasce com a terça/janela.
-- Autorização de dinheiro: texto da missão + adendo 1 do Danilo (13/12 19:31): entrega de terça 2,50 €,
-- taxa de serviço 0,99 €, entrega rápida 6,00 € (estafeta ganha 4,50 € fixos), sem margem nem comissão
-- (o cliente paga o preço de balcão), sem saco/embalagem; o acerto do Guarda FC é o normal das
-- parceiras (valor de balcão); a loja dos ovos é da Bora (sem acerto: a parte da loja fica com a Bora).
-- Backups: public.bkp_fn_loja_semanal_20261213 (pricing_calculate_loja md5 eb76190a…,
-- partner_store_share(numeric,text) md5 8fc18f31…). Reverter = executar a definicao guardada no backup.

-- 1) Adendo 1: ganho fixo da rápida; sem stock; sem passo de contabilista -----------------------------
alter table public.loja_entrega_semanal add column if not exists ganho_rapida_cents integer not null default 450
  check (ganho_rapida_cents >= 0);
-- Colunas criadas na parte 1 (há 1 hora, sempre vazias/false) que o adendo 1 tornou sem sentido.
alter table public.loja_entrega_semanal drop column if exists acerto_ligado;
alter table public.loja_entrega_semanal drop column if exists acerto_ok_contabilista;
drop function if exists public.entrega_semanal_opcoes(text, text[]);
alter table public.products drop column if exists stock_entrega_rapida;
comment on column public.loja_entrega_semanal.loja_da_bora is
  'true = a loja é da Bora: sem acerto semanal (partner_store_share = 0, tudo fica com a Bora).';

-- Leitura da configuração para quem calcula preços com a conta do cliente (a tabela só é legível ao admin).
create or replace function public._es_cfg(p_rid text)
returns public.loja_entrega_semanal language sql stable security definer set search_path to 'public' as $$
  select c from public.loja_entrega_semanal c where c.restaurant_id = p_rid;
$$;
revoke all on function public._es_cfg(text) from public, anon;
grant execute on function public._es_cfg(text) to authenticated, service_role;

create or replace function public.entrega_semanal_opcoes(p_restaurant_id text)
returns jsonb language plpgsql stable security definer set search_path to 'public' as $$
declare
  c record; v_datas jsonb := '[]'::jsonb; d record; v_jan jsonb; v_rap boolean; v_motivo text;
  v_dias text[] := array['segunda-feira','terça-feira','quarta-feira','quinta-feira','sexta-feira','sábado','domingo'];
begin
  select * into c from public.loja_entrega_semanal where restaurant_id = p_restaurant_id;
  if c.restaurant_id is null or not c.ligado then
    return jsonb_build_object('ligado', false);
  end if;
  for d in select * from public._es_datas(p_restaurant_id, now(), 2) loop
    select coalesce(jsonb_agg(jsonb_build_object(
             'id', j->>'id', 'nome', j->>'nome', 'inicio', j->>'inicio', 'fim', j->>'fim',
             'inicio_ts', public._es_ts(d.data_entrega, j->>'inicio'),
             'fim_ts', public._es_ts(d.data_entrega, j->>'fim')) order by j->>'inicio'), '[]'::jsonb)
      into v_jan from jsonb_array_elements(c.janelas) j;
    v_datas := v_datas || jsonb_build_array(jsonb_build_object(
      'data', d.data_entrega, 'rotulo', public._es_rotulo_data(d.data_entrega),
      'corte', d.corte, 'janelas', v_jan));
  end loop;

  v_rap := c.entrega_rapida_ligada;
  if not v_rap then v_motivo := 'desligada';
  elsif not coalesce((public.is_partner_open(p_restaurant_id, now())->>'is_open')::boolean, false) then
    v_rap := false; v_motivo := 'loja_fechada';
  end if;

  return jsonb_build_object(
    'ligado', true,
    'restaurant_id', p_restaurant_id,
    'taxa_entrega', round(c.taxa_entrega_cents / 100.0, 2),
    'taxa_servico', round(c.taxa_servico_cents / 100.0, 2),
    'corte_texto', 'Encomendas até ' || v_dias[c.corte_dia] || ' às ' || to_char(c.corte_hora, 'HH24:MI')
                   || ' seguem na ' || v_dias[c.dia_semana] || ' seguinte.',
    'datas', v_datas,
    'rapida', jsonb_build_object('ligada', c.entrega_rapida_ligada, 'disponivel', v_rap,
                                 'taxa', round(c.taxa_rapida_cents / 100.0, 2), 'motivo', v_motivo));
end $$;
revoke all on function public.entrega_semanal_opcoes(text) from public, anon;
grant execute on function public.entrega_semanal_opcoes(text) to authenticated, service_role;

-- 2) Preço: igual ao anterior + bloco final das lojas semanais ----------------------------------------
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
    r.delivery_fee := ROUND((CASE WHEN v_modo = 'rapida' THEN v_sem.taxa_rapida_cents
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

-- 3) Parte da loja no acerto: Guarda FC recebe o balcão todo; a loja da Bora (ovos) não recebe nada --
CREATE OR REPLACE FUNCTION public.partner_store_share(p_subtotal numeric, p_restaurant_id text)
 RETURNS numeric
 LANGUAGE sql
 STABLE
 SET search_path TO 'public'
AS $function$
  SELECT CASE
    -- 13/12/2026 loja semanal de terça (missão loja-semanal-terca-2026-12-13 + adendo 1): sem comissão, a loja
    -- recebe o balcão todo; se a loja é da Bora (ovos), não há acerto e tudo fica com a Bora.
    WHEN public._e_loja_semanal(p_restaurant_id)
      THEN CASE WHEN COALESCE((public._es_cfg(p_restaurant_id)).loja_da_bora, false)
                THEN 0 ELSE ROUND(p_subtotal, 2) END
    -- 23/11/2026 farmácia com markup (Rego, AUTORIZO do Danilo 23/11 13:36): a farmácia recebe o balcão = subtotal / (1 + markup).
    WHEN public._e_farmacia_parceira(p_restaurant_id)
         AND COALESCE((SELECT r.app_markup_pct FROM public.restaurants r WHERE r.id = p_restaurant_id), 0) > 0
      THEN ROUND(p_subtotal / (1 + (SELECT r.app_markup_pct FROM public.restaurants r WHERE r.id = p_restaurant_id)), 2)
    -- 14/11/2026 farmácias: preço ao cliente = preço da Glovo e a farmácia recebe tudo (sem markup oculto).
    WHEN public._e_farmacia_parceira(p_restaurant_id)
      THEN ROUND(p_subtotal, 2)
    WHEN COALESCE((SELECT r.app_markup_pct FROM public.restaurants r WHERE r.id = p_restaurant_id), 0) > 0
      THEN ROUND(p_subtotal / (1 + (SELECT r.app_markup_pct FROM public.restaurants r WHERE r.id = p_restaurant_id)), 2)
    ELSE public.partner_store_share(p_subtotal)
  END;
$function$;

-- 4) O pedido nasce com a terça + janela (ou rápida) -----------------------------------------------------
-- Corre antes do a0a_orders_agendado_na_criacao (ordem alfabética: a0_zz < a0a) e depois do
-- a0_orders_preenche_restaurant_id.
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

  if v_modo = 'rapida' then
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
    if v_data is null or not exists (select 1 from public._es_datas(NEW.restaurant_id, now(), 2) d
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

drop trigger if exists a0_zz_entrega_semanal on public.orders;
create trigger a0_zz_entrega_semanal before insert on public.orders
  for each row execute function public._orders_entrega_semanal_ins();

-- 5) Pedidos de terça ficam quietos até a rota sair (só a rota os põe a chamar estafeta) ---------------
create or replace function public._orders_entrega_semanal_retem()
returns trigger language plpgsql security definer set search_path to 'public' as $$
begin
  if NEW.status = 'callingDriver' and OLD.status in ('created', 'preparing')
     and coalesce(current_setting('app.entrega_semanal_rota', true), '') <> 'on'
     and exists (select 1 from public.pedido_entrega_semanal s where s.order_id = NEW.id and s.modo = 'terca') then
    NEW.status := OLD.status;
  end if;
  return NEW;
end $$;

drop trigger if exists a0b0_entrega_semanal_retem on public.orders;
create trigger a0b0_entrega_semanal_retem before update of status on public.orders
  for each row execute function public._orders_entrega_semanal_retem();

revoke all on function public._orders_entrega_semanal_ins() from public, anon, authenticated;
revoke all on function public._orders_entrega_semanal_retem() from public, anon, authenticated;
