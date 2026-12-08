-- Aplicada em produção a 2026-12-07; ficheiro recuperado de supabase_migrations.schema_migrations pela missão fecho-tudo-2026-12-07
-- Origem: supabase/migrations/PROPOSTA_20261206_nota90_b38_parte2_funcoes.sql (texto igual ao de produção).
-- PROPOSTA — nota-90-2026-12-05 · bloco B38 · Pede por telefone e paga um familiar
-- PARTE 2 de 3: as funções. NÃO APLICADA.
--
-- ⚠️ ISTO MEXE EM PAGAMENTO/DINHEIRO. Autorização: Danilo, 05/12/2026 10:02 ("Eu autorizo fazer
-- o que mexe com o dinheiro aí"). Interruptor feature_pedido_telefone nasce DESLIGADO (parte 1).
--
-- O CAMINHO DO DINHEIRO (nada aqui inventa um preço):
--   1. A atendente de voz monta o pedido (pedido_telefone_montar): loja de comida aprovada,
--      pratos SEM grupos de opções (a regra do "+": um prato com escolhas nunca entra sem elas;
--      ao telefone, nesta versão, esses pratos ficam de fora), morada com coordenadas.
--   2. pedido_telefone_cotar pergunta o preço à função OFICIAL quote_order_pricing, em nome da
--      conta de quem liga (a cotação é a mesma que a app dele veria), sem carteira, sem tokens e
--      sem dívidas: quem paga pode ser outra pessoa. Grava o total e o valor a cobrar
--      (payment_buffer_total, como a create-payment-intent).
--   3. Quem liga ouve o resumo e diz que sim (pedido_telefone_confirmar): nasce um código de
--      64 letras, o link e a mensagem para quem paga (ele próprio ou um familiar).
--   4. Na página do link, a Edge pedido-telefone volta a cotar (pedido_telefone_reservar_pagamento):
--      se o preço mudou, o link deixa de valer (nunca se cobra um valor que ninguém ouviu).
--      Cria o rascunho payment_drafts e o PaymentIntent (metadata draft_id) — o MESMO caminho
--      das compras na app: o stripe-webhook chama a finalize-order-from-intent, que cria o
--      pedido pela create_order oficial. Esta parte não cria pedidos nem toca na carteira.
--   5. pedido_telefone_sincronizar (cron) vê o pedido nascer, manda o "pago" a quem liga e,
--      na entrega, o aviso ao familiar; apaga os dados do familiar depois do prazo (RGPD).
--
-- SEM APAGAR NADA: nenhum DROP; nenhum REVOKE de coisa que já exista (só se fecham as funções
-- NOVAS deste ficheiro, que no Supabase nascem abertas a toda a gente). Tudo CREATE OR REPLACE.
--
-- NÃO TOCA (só lê): orders, payment_drafts, client_wallets, restaurants, products,
--   product_option_groups. Nunca escreve em orders, payment_drafts, carteiras, ledger, tokens.
--   Nunca usa whatsapp_saida.

-- ════════════════════════════════════════════════════════════════════════════
-- 0. Ajudantes
-- ════════════════════════════════════════════════════════════════════════════
create or replace function public._b38_cfg_num(p_key text, p_recurso numeric)
returns numeric
language plpgsql
stable
security definer
set search_path to 'public'
as $$
declare
  v_txt text;
begin
  select value #>> '{}' into v_txt from public.platform_settings where key = p_key;
  if v_txt is null or btrim(v_txt) !~ '^-?[0-9]+(\.[0-9]+)?$' then
    return p_recurso;
  end if;
  return btrim(v_txt)::numeric;
end;
$$;
revoke all on function public._b38_cfg_num(text, numeric) from public, anon, authenticated;

create or replace function public._b38_cfg_bool(p_key text, p_recurso boolean)
returns boolean
language sql
stable
security definer
set search_path to 'public'
as $$
  select coalesce(
    (select case lower(btrim(value #>> '{}'))
              when 'true' then true
              when 'false' then false
            end
       from public.platform_settings where key = p_key),
    p_recurso)
$$;
revoke all on function public._b38_cfg_bool(text, boolean) from public, anon, authenticated;

create or replace function public._b38_cfg_txt(p_key text, p_recurso text)
returns text
language sql
stable
security definer
set search_path to 'public'
as $$
  select coalesce(nullif(btrim((select value #>> '{}' from public.platform_settings where key = p_key)), ''), p_recurso)
$$;
revoke all on function public._b38_cfg_txt(text, text) from public, anon, authenticated;

-- Telemóvel português → +3519XXXXXXXX (null se não for um móvel português).
create or replace function public._b38_tel(p_tel text)
returns text
language sql
immutable
as $$
  select case
    when n ~ '^9[1236][0-9]{7}$' then '+351' || n
  end
  from (select regexp_replace(regexp_replace(coalesce(p_tel, ''), '[\s().-]', '', 'g'),
                              '^(\+351|00351)', '') as n) s
$$;
revoke all on function public._b38_tel(text) from public, anon, authenticated;

-- Distância em linha reta (km).
create or replace function public._b38_km(p_lat1 double precision, p_lng1 double precision,
                                          p_lat2 double precision, p_lng2 double precision)
returns numeric
language sql
immutable
as $$
  select round((2 * 6371 * asin(sqrt(
           power(sin(radians(p_lat2 - p_lat1) / 2), 2) +
           cos(radians(p_lat1)) * cos(radians(p_lat2)) * power(sin(radians(p_lng2 - p_lng1) / 2), 2))))::numeric, 3)
$$;
revoke all on function public._b38_km(double precision, double precision, double precision, double precision) from public, anon, authenticated;

-- Cêntimos → "12,40 €".
create or replace function public._b38_eur(p_cents integer)
returns text
language sql
immutable
as $$
  select replace(to_char(coalesce(p_cents, 0) / 100.0, 'FM999990.00'), '.', ',') || ' €'
$$;
revoke all on function public._b38_eur(integer) from public, anon, authenticated;

-- ════════════════════════════════════════════════════════════════════════════
-- 1. Procurar pratos de uma loja (ferramenta da atendente).
-- ════════════════════════════════════════════════════════════════════════════
create or replace function public.pedido_telefone_produtos(p_loja text, p_texto text)
returns jsonb
language plpgsql
stable
security definer
set search_path to 'public'
as $$
declare
  v_loja record;
  v_palavras text[];
  v_lista jsonb;
begin
  if not public._b38_cfg_bool('feature_pedido_telefone', false) then
    return jsonb_build_object('ok', false, 'erro', 'desligado');
  end if;
  select id, name, category, approval_status, coming_soon into v_loja
    from public.restaurants where id = p_loja;
  if not found or v_loja.category is distinct from 'restaurant'
     or v_loja.approval_status <> 'approved' or v_loja.coming_soon then
    return jsonb_build_object('ok', false, 'erro', 'loja_nao_disponivel');
  end if;
  v_palavras := array(select w from regexp_split_to_table(lower(coalesce(p_texto, '')), '\s+') w
                       where length(w) >= 3 limit 4);
  select coalesce(jsonb_agg(x order by x->>'nome'), '[]'::jsonb) into v_lista
    from (
      select jsonb_build_object(
               'product_id', p.id, 'nome', p.name, 'categoria', p.category,
               'preco_catalogo_cents', round(p.price * 100)::integer,
               'tem_opcoes', exists (select 1 from public.product_option_groups g where g.product_id = p.id)) x
        from public.products p
       where p.restaurant_id = v_loja.id
         and coalesce(p.is_available, false)
         and p.price > 0
         and (coalesce(array_length(v_palavras, 1), 0) = 0
              or exists (select 1 from unnest(v_palavras) w
                          where lower(p.name) like '%' || w || '%' or lower(coalesce(p.category, '')) like '%' || w || '%'))
       limit 12
    ) s;
  return jsonb_build_object('ok', true, 'loja', v_loja.name, 'pratos', v_lista,
    'nota', 'O preço de catálogo não é o que a pessoa paga: o total certo vem de montar_pedido. Pratos com tem_opcoes=true não se pedem por telefone nesta versão.');
end;
$$;
revoke all on function public.pedido_telefone_produtos(text, text) from public, anon, authenticated;
grant execute on function public.pedido_telefone_produtos(text, text) to service_role;

-- ════════════════════════════════════════════════════════════════════════════
-- 2. Montar (ou refazer) o pedido. Só a Edge pedido-telefone (service_role) chama.
--    p_dados: {id?, chamada_id, telefone, user_id, conta_criada, nome, loja_id,
--              itens:[{product_id, quantidade}], morada, lat, lng, distancia_km?, notas, teste}
-- ════════════════════════════════════════════════════════════════════════════
create or replace function public.pedido_telefone_montar(p_dados jsonb)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $$
declare
  v_id      uuid;
  v_tel     text := public._b38_tel(p_dados->>'telefone');
  v_uid     uuid;
  v_loja    record;
  v_itens   jsonb := '[]'::jsonb;
  v_item    jsonb;
  v_prod    record;
  v_qtd     integer;
  v_lat     double precision;
  v_lng     double precision;
  v_reta    numeric;
  v_dist    numeric;
  v_dist_in numeric;
  v_atual   record;
begin
  if not public._b38_cfg_bool('feature_pedido_telefone', false) then
    return jsonb_build_object('ok', false, 'erro', 'desligado');
  end if;
  if v_tel is null then
    return jsonb_build_object('ok', false, 'erro', 'telefone_invalido');
  end if;
  begin
    v_uid := nullif(p_dados->>'user_id', '')::uuid;
  exception when others then v_uid := null;
  end;
  if v_uid is null or not exists (select 1 from public.users where id = v_uid) then
    return jsonb_build_object('ok', false, 'erro', 'sem_conta');
  end if;

  select id, name, category, approval_status, coming_soon, lat, lng, coalesce(is_partner, false) as parceira
    into v_loja from public.restaurants where id = p_dados->>'loja_id';
  if not found or v_loja.category is distinct from 'restaurant'
     or v_loja.approval_status <> 'approved' or v_loja.coming_soon
     or v_loja.lat is null or v_loja.lng is null then
    return jsonb_build_object('ok', false, 'erro', 'loja_nao_disponivel');
  end if;

  if jsonb_typeof(p_dados->'itens') <> 'array' or jsonb_array_length(p_dados->'itens') = 0
     or jsonb_array_length(p_dados->'itens') > 15 then
    return jsonb_build_object('ok', false, 'erro', 'itens_invalidos');
  end if;
  for v_item in select * from jsonb_array_elements(p_dados->'itens') loop
    begin
      v_qtd := (v_item->>'quantidade')::integer;
    exception when others then v_qtd := null;
    end;
    if v_qtd is null or v_qtd < 1 or v_qtd > 20 then
      return jsonb_build_object('ok', false, 'erro', 'quantidade_invalida', 'product_id', v_item->>'product_id');
    end if;
    select id, name, price, coalesce(is_available, false) as disponivel into v_prod
      from public.products where id = v_item->>'product_id' and restaurant_id = v_loja.id;
    if not found or not v_prod.disponivel or coalesce(v_prod.price, 0) <= 0 then
      return jsonb_build_object('ok', false, 'erro', 'prato_nao_disponivel', 'product_id', v_item->>'product_id');
    end if;
    -- Regra do "+" (Danilo, 04/12/2026): prato com QUALQUER grupo de opções nunca entra sem elas.
    if exists (select 1 from public.product_option_groups g where g.product_id = v_prod.id) then
      return jsonb_build_object('ok', false, 'erro', 'prato_com_opcoes', 'product_id', v_prod.id, 'nome', v_prod.name);
    end if;
    v_itens := v_itens || jsonb_build_array(jsonb_build_object(
      'product_id', v_prod.id, 'nome', v_prod.name, 'quantidade', v_qtd, 'preco_catalogo', v_prod.price));
  end loop;

  begin
    v_lat := (p_dados->>'lat')::double precision;
    v_lng := (p_dados->>'lng')::double precision;
  exception when others then v_lat := null; v_lng := null;
  end;
  if v_lat is null or v_lng is null or v_lat not between 36.5 and 42.5 or v_lng not between -10 and -6 then
    return jsonb_build_object('ok', false, 'erro', 'morada_sem_coordenadas');
  end if;
  v_reta := public._b38_km(v_loja.lat, v_loja.lng, v_lat, v_lng);
  if v_reta > 30 then
    return jsonb_build_object('ok', false, 'erro', 'morada_longe', 'km', v_reta);
  end if;
  -- Distância: a da estrada (Google, pela Edge) se for plausível; senão linha reta × fator.
  -- O create_order recusa distâncias menores que a linha reta, por isso nunca se manda menos.
  begin
    v_dist_in := nullif(p_dados->>'distancia_km', '')::numeric;
  exception when others then v_dist_in := null;
  end;
  if v_dist_in is not null and v_dist_in >= v_reta and v_dist_in <= greatest(v_reta * 3, 1) then
    v_dist := round(v_dist_in, 2);
  else
    v_dist := round(greatest(v_reta * public._b38_cfg_num('pedido_telefone_fator_estrada', 1.3), v_reta), 2);
  end if;
  v_dist := greatest(v_dist, 0.1);

  begin
    v_id := nullif(p_dados->>'id', '')::uuid;
  exception when others then v_id := null;
  end;
  if v_id is not null then
    select * into v_atual from public.pedidos_telefone where id = v_id for update;
    if not found or v_atual.telefone_quem_liga <> v_tel then
      return jsonb_build_object('ok', false, 'erro', 'pedido_nao_encontrado');
    end if;
    if v_atual.estado not in ('rascunho', 'cotado') then
      return jsonb_build_object('ok', false, 'erro', 'ja_confirmado');
    end if;
    update public.pedidos_telefone
       set restaurant_id = v_loja.id, itens = v_itens, morada = left(p_dados->>'morada', 300),
           dropoff_lat = v_lat, dropoff_lng = v_lng, distancia_km = v_dist,
           notas = left(nullif(btrim(p_dados->>'notas'), ''), 300),
           nome_quem_liga = coalesce(left(nullif(btrim(p_dados->>'nome'), ''), 80), nome_quem_liga),
           cotacao = null, total_cents = null, cobrar_cents = null, cotado_em = null,
           estado = 'rascunho', atualizado_em = now()
     where id = v_id;
  else
    insert into public.pedidos_telefone (chamada_id, telefone_quem_liga, user_id, conta_criada, nome_quem_liga,
                                         restaurant_id, itens, morada, dropoff_lat, dropoff_lng, distancia_km,
                                         notas, is_teste)
    values (left(p_dados->>'chamada_id', 60), v_tel, v_uid, coalesce((p_dados->>'conta_criada')::boolean, false),
            left(nullif(btrim(p_dados->>'nome'), ''), 80), v_loja.id, v_itens, left(p_dados->>'morada', 300),
            v_lat, v_lng, v_dist, left(nullif(btrim(p_dados->>'notas'), ''), 300),
            coalesce((p_dados->>'teste')::boolean, false))
    returning id into v_id;
  end if;
  return jsonb_build_object('ok', true, 'id', v_id, 'loja', v_loja.name, 'itens', v_itens, 'distancia_km', v_dist);
end;
$$;
revoke all on function public.pedido_telefone_montar(jsonb) from public, anon, authenticated;
grant execute on function public.pedido_telefone_montar(jsonb) to service_role;

-- ════════════════════════════════════════════════════════════════════════════
-- 3. A entrada do create_order/quote_order_pricing (UMA só, para cotar e para pagar).
--    Igual ao que a app manda (cart_store.entradaDoQuote + order_store), sem carteira,
--    sem tokens, sem dívida, sem vale do check-in. Interna: ninguém de fora a chama.
-- ════════════════════════════════════════════════════════════════════════════
create or replace function public._b38_entrada(p_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path to 'public'
as $$
declare
  v_p    record;
  v_loja record;
  v_sub  numeric;
begin
  select * into v_p from public.pedidos_telefone where id = p_id;
  if not found then return null; end if;
  select id, name, lat, lng, address, coalesce(is_partner, false) as parceira
    into v_loja from public.restaurants where id = v_p.restaurant_id;
  select coalesce(sum((i->>'preco_catalogo')::numeric * (i->>'quantidade')::integer), 0)
    into v_sub from jsonb_array_elements(v_p.itens) i;
  return jsonb_build_object(
    'user_id', v_p.user_id,
    'service_type', 'restaurant',
    'order_type', case when v_loja.parceira then 'partnerRestaurant' else 'nonPartnerPurchase' end,
    'is_partner_store', v_loja.parceira,
    'restaurant_id', v_loja.id,
    'vendor_name', v_loja.name,
    'distance_km', v_p.distancia_km,
    'apartment_delivery', false,
    'payment_method', 'card',
    'subtotal', v_sub,
    'bag_count', 1,
    'requires_car', false,
    'wallet_applied_cents', 0,
    'include_debt', false,
    'pickup_lat', v_loja.lat, 'pickup_lng', v_loja.lng, 'pickup_address', v_loja.address,
    'dropoff_lat', v_p.dropoff_lat, 'dropoff_lng', v_p.dropoff_lng,
    'destination_lat', v_p.dropoff_lat, 'destination_lng', v_p.dropoff_lng,
    'dropoff_address', v_p.morada,
    'customer_name', v_p.nome_quem_liga,
    'client_phone', v_p.telefone_quem_liga,
    'customer_notes', btrim(concat_ws(' · ', 'Pedido por telefone', v_p.notas)),
    'pedido_telefone_id', v_p.id,
    'product_lines', (select coalesce(jsonb_agg(jsonb_build_object(
        'product_id', i->>'product_id', 'quantity', (i->>'quantidade')::integer,
        'unit_price', (i->>'preco_catalogo')::numeric, 'name', i->>'nome')), '[]'::jsonb)
        from jsonb_array_elements(v_p.itens) i),
    'items', (select coalesce(jsonb_agg(jsonb_build_object(
        'productId', i->>'product_id', 'name', i->>'nome', 'price', (i->>'preco_catalogo')::numeric,
        'basePrice', (i->>'preco_catalogo')::numeric, 'quantity', (i->>'quantidade')::integer,
        'purchaseStatus', 'pending', 'deposit_units', 0)), '[]'::jsonb)
        from jsonb_array_elements(v_p.itens) i)
  );
end;
$$;
revoke all on function public._b38_entrada(uuid) from public, anon, authenticated;

-- A cotação OFICIAL em nome da conta de quem liga. A quote_order_pricing lê o utilizador por
-- auth.uid(); aqui o pedido do servidor fala por essa conta só durante esta chamada e devolve
-- o que estava antes (mesmo quando a cotação falha). Interna.
create or replace function public._b38_cotacao_oficial(p_user uuid, p_entrada jsonb)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $$
declare
  v_claims text := current_setting('request.jwt.claims', true);
  v_sub    text := current_setting('request.jwt.claim.sub', true);
  v_q      jsonb;
begin
  perform set_config('request.jwt.claims',
                     jsonb_build_object('sub', p_user, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', p_user::text, true);
  begin
    v_q := public.quote_order_pricing(p_entrada);
  exception when others then
    perform set_config('request.jwt.claims', coalesce(v_claims, ''), true);
    perform set_config('request.jwt.claim.sub', coalesce(v_sub, ''), true);
    return jsonb_build_object('erro_cotacao', left(sqlerrm, 200));
  end;
  perform set_config('request.jwt.claims', coalesce(v_claims, ''), true);
  perform set_config('request.jwt.claim.sub', coalesce(v_sub, ''), true);
  return v_q;
end;
$$;
revoke all on function public._b38_cotacao_oficial(uuid, jsonb) from public, anon, authenticated;

-- Cota e devolve {ok, cobrar_cents, total_cents, ...}. Não muda o estado (quem chama decide).
create or replace function public._b38_cotar(p_id uuid)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $$
declare
  v_p        record;
  v_entrada  jsonb;
  v_q        jsonb;
  v_saldo    integer;
  v_maxneg   integer;
  v_total    integer;
  v_cobrar   integer;
begin
  select * into v_p from public.pedidos_telefone where id = p_id;
  if not found then return jsonb_build_object('ok', false, 'erro', 'pedido_nao_encontrado'); end if;
  -- O create_order recusa contas com a carteira abaixo do limite negativo (WALLET_BLOCKED).
  -- Depois de pago já não se podia recusar: vê-se aqui, antes de haver link.
  if public._b38_cfg_bool('wallet_negative_enabled', true) then
    select free_balance_cents into v_saldo from public.client_wallets where user_id = v_p.user_id;
    v_maxneg := public._b38_cfg_num('wallet_max_negative_balance_cents', -1000)::integer;
    if coalesce(v_saldo, 0) < v_maxneg then
      return jsonb_build_object('ok', false, 'erro', 'conta_bloqueada');
    end if;
  end if;
  v_entrada := public._b38_entrada(p_id);
  v_q := public._b38_cotacao_oficial(v_p.user_id, v_entrada);
  if v_q ? 'erro_cotacao' or v_q is null then
    return jsonb_build_object('ok', false, 'erro', 'cotacao_falhou',
                              'detalhe', coalesce(v_q->>'erro_cotacao', 'sem resposta'));
  end if;
  v_total  := round(coalesce((v_q->>'charge_total')::numeric, 0) * 100)::integer;
  v_cobrar := round(coalesce((v_q->>'payment_buffer_total')::numeric, 0) * 100)::integer;
  if v_total <= 0 or v_cobrar < v_total then
    return jsonb_build_object('ok', false, 'erro', 'cotacao_estranha', 'cotacao', v_q);
  end if;
  -- A atendente lê um só valor como "o total". Se a margem do não-parceiro
  -- (non_partner_payment_buffer_multiplier) subir acima de 1, o familiar pagaria a mais e a
  -- sobra ia para a conta de quem ligou, não de quem pagou: recusa antes de haver link.
  if v_cobrar <> v_total then
    return jsonb_build_object('ok', false, 'erro', 'margem_de_pagamento',
                              'total_cents', v_total, 'cobrar_cents', v_cobrar);
  end if;
  if v_cobrar < 50 then
    return jsonb_build_object('ok', false, 'erro', 'valor_pequeno');
  end if;
  if v_cobrar > public._b38_cfg_num('pedido_telefone_max_cents', 8000)::integer then
    return jsonb_build_object('ok', false, 'erro', 'acima_do_maximo',
                              'max_cents', public._b38_cfg_num('pedido_telefone_max_cents', 8000)::integer,
                              'cobrar_cents', v_cobrar);
  end if;
  return jsonb_build_object('ok', true, 'cotacao', v_q, 'total_cents', v_total, 'cobrar_cents', v_cobrar,
                            'entrada', v_entrada);
end;
$$;
revoke all on function public._b38_cotar(uuid) from public, anon, authenticated;

-- ════════════════════════════════════════════════════════════════════════════
-- 4. Cotar (o que a atendente lê a quem liga).
-- ════════════════════════════════════════════════════════════════════════════
create or replace function public.pedido_telefone_cotar(p_id uuid)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $$
declare
  v_p   record;
  v_c   jsonb;
  v_q   jsonb;
begin
  if not public._b38_cfg_bool('feature_pedido_telefone', false) then
    return jsonb_build_object('ok', false, 'erro', 'desligado');
  end if;
  select * into v_p from public.pedidos_telefone where id = p_id for update;
  if not found then return jsonb_build_object('ok', false, 'erro', 'pedido_nao_encontrado'); end if;
  if v_p.estado not in ('rascunho', 'cotado') then
    return jsonb_build_object('ok', false, 'erro', 'ja_confirmado');
  end if;
  v_c := public._b38_cotar(p_id);
  if not (v_c->>'ok')::boolean then return v_c; end if;
  v_q := v_c->'cotacao';
  update public.pedidos_telefone
     set cotacao = v_q, total_cents = (v_c->>'total_cents')::integer,
         cobrar_cents = (v_c->>'cobrar_cents')::integer, cotado_em = now(),
         estado = 'cotado', atualizado_em = now()
   where id = p_id;
  return jsonb_build_object(
    'ok', true, 'id', p_id,
    'total_cents', (v_c->>'total_cents')::integer,
    'cobrar_cents', (v_c->>'cobrar_cents')::integer,
    'total_texto', public._b38_eur((v_c->>'cobrar_cents')::integer),
    'produtos_cents', round(coalesce((v_q->>'subtotal')::numeric, 0) * 100)::integer,
    'entrega_cents', round(coalesce((v_q->>'delivery_fee')::numeric, 0) * 100)::integer,
    'taxa_servico_cents', round(coalesce((v_q->>'service_fee')::numeric, 0) * 100)::integer,
    'nota', 'Lê à pessoa a loja, cada prato com a quantidade, a morada e o total. Só fechas com um sim claro.');
end;
$$;
revoke all on function public.pedido_telefone_cotar(uuid) from public, anon, authenticated;
grant execute on function public.pedido_telefone_cotar(uuid) to service_role;

-- ════════════════════════════════════════════════════════════════════════════
-- 5. Confirmado em voz → link de pagamento para quem paga.
--    p_pagador: 'quem_liga' | 'familiar'. Familiar: nome e telemóvel português.
-- ════════════════════════════════════════════════════════════════════════════
create or replace function public.pedido_telefone_confirmar(
  p_id uuid, p_confirmado boolean, p_resumo_lido text,
  p_pagador text, p_pagador_nome text default null, p_pagador_telefone text default null,
  p_avisar_entrega boolean default true)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $$
declare
  v_p       record;
  v_tel_pag text;
  v_nome    text;
  v_hoje    integer;
  v_codigo  text;
  v_url     text;
  v_expira  timestamptz;
  v_loja    text;
  v_quem    text;
  v_texto   text;
begin
  if not public._b38_cfg_bool('feature_pedido_telefone', false) then
    return jsonb_build_object('ok', false, 'erro', 'desligado');
  end if;
  if p_confirmado is distinct from true then
    return jsonb_build_object('ok', false, 'erro', 'sem_confirmacao');
  end if;
  select * into v_p from public.pedidos_telefone where id = p_id for update;
  if not found then return jsonb_build_object('ok', false, 'erro', 'pedido_nao_encontrado'); end if;
  if v_p.estado <> 'cotado' then
    return jsonb_build_object('ok', false, 'erro', 'falta_cotar');
  end if;
  -- O total lido tem de ser fresco: preço de há mais de 30 minutos volta a cotar.
  if v_p.cotado_em < now() - interval '30 minutes' then
    return jsonb_build_object('ok', false, 'erro', 'cotacao_velha');
  end if;
  if p_pagador = 'quem_liga' then
    v_tel_pag := v_p.telefone_quem_liga;
    v_nome := v_p.nome_quem_liga;
  elsif p_pagador = 'familiar' then
    v_tel_pag := public._b38_tel(p_pagador_telefone);
    v_nome := left(nullif(btrim(p_pagador_nome), ''), 80);
    if v_tel_pag is null then
      return jsonb_build_object('ok', false, 'erro', 'telefone_familiar_invalido');
    end if;
    if v_nome is null then
      return jsonb_build_object('ok', false, 'erro', 'falta_nome_familiar');
    end if;
  else
    return jsonb_build_object('ok', false, 'erro', 'pagador_invalido');
  end if;

  select count(*) into v_hoje from public.pedidos_telefone
   where telefone_quem_liga = v_p.telefone_quem_liga and codigo is not null and id <> p_id
     and criado_em >= date_trunc('day', now() at time zone 'Europe/Lisbon') at time zone 'Europe/Lisbon';
  if v_hoje >= public._b38_cfg_num('pedido_telefone_max_dia_numero', 3)::integer then
    return jsonb_build_object('ok', false, 'erro', 'limite_diario');
  end if;

  v_codigo := replace(gen_random_uuid()::text, '-', '') || replace(gen_random_uuid()::text, '-', '');
  v_url := public._b38_cfg_txt('pedido_telefone_link_base_url', 'https://app.boraguarda.com/pagar.html?c=') || v_codigo;
  v_expira := now() + make_interval(mins => public._b38_cfg_num('pedido_telefone_link_minutos', 120)::integer);
  select name into v_loja from public.restaurants where id = v_p.restaurant_id;
  v_quem := coalesce(split_part(v_p.nome_quem_liga, ' ', 1), 'Um cliente');

  update public.pedidos_telefone
     set confirmado_em = now(), resumo_confirmado = left(p_resumo_lido, 1000),
         pagador = p_pagador, pagador_nome = v_nome, pagador_telefone = v_tel_pag,
         avisar_telefone = case when p_pagador = 'familiar' and coalesce(p_avisar_entrega, true) then v_tel_pag end,
         codigo = v_codigo, link_expira_em = v_expira, estado = 'por_pagar', atualizado_em = now()
   where id = p_id;

  if p_pagador = 'familiar' then
    v_texto := format('Bora: Olá %s, %s pediu-lhe que pague um pedido por telefone (%s), %s. Pagar até às %s: %s',
                      split_part(v_nome, ' ', 1), v_quem, v_loja, public._b38_eur(v_p.cobrar_cents),
                      to_char(v_expira at time zone 'Europe/Lisbon', 'HH24:MI'), v_url);
  else
    v_texto := format('Bora: o seu pedido por telefone (%s) fica em %s. Pague até às %s: %s',
                      v_loja, public._b38_eur(v_p.cobrar_cents),
                      to_char(v_expira at time zone 'Europe/Lisbon', 'HH24:MI'), v_url);
  end if;
  insert into public.pedido_telefone_mensagens (pedido_id, tipo, telefone, texto, estado)
  values (p_id, 'link', v_tel_pag, v_texto,
          case when public._b38_cfg_bool('pedido_telefone_sms_ativo', false) then 'por_enviar' else 'sem_canal' end)
  on conflict do nothing;

  return jsonb_build_object('ok', true, 'id', p_id, 'url', v_url, 'expira_em', v_expira,
                            'cobrar_cents', v_p.cobrar_cents, 'pagador', p_pagador,
                            'sms', public._b38_cfg_bool('pedido_telefone_sms_ativo', false));
end;
$$;
revoke all on function public.pedido_telefone_confirmar(uuid, boolean, text, text, text, text, boolean) from public, anon, authenticated;
grant execute on function public.pedido_telefone_confirmar(uuid, boolean, text, text, text, text, boolean) to service_role;

-- ════════════════════════════════════════════════════════════════════════════
-- 6. A página do link (sem conta). Mostra só o que quem paga precisa: loja, pratos, total,
--    primeiro nome de quem pediu e o estado. Nunca a morada, o telemóvel nem a conta.
-- ════════════════════════════════════════════════════════════════════════════
create or replace function public.pedido_telefone_ver(p_codigo text)
returns jsonb
language plpgsql
stable
security definer
set search_path to 'public'
as $$
declare
  v_p      record;
  v_loja   text;
  v_estado text;
  v_ord    text;
begin
  if p_codigo is null or p_codigo !~ '^[0-9a-f]{64}$' then
    return jsonb_build_object('ok', false, 'motivo', 'invalido');
  end if;
  select * into v_p from public.pedidos_telefone where codigo = p_codigo;
  if not found or v_p.dados_apagados_em is not null then
    return jsonb_build_object('ok', false, 'motivo', 'invalido');
  end if;
  select name into v_loja from public.restaurants where id = v_p.restaurant_id;
  if v_p.order_id is not null then
    select status into v_ord from public.orders where id = v_p.order_id;
  end if;
  v_estado := case
    when v_p.estado in ('por_pagar', 'a_pagar') and v_p.link_expira_em < now() then 'expirado'
    else v_p.estado end;
  return jsonb_build_object(
    'ok', true,
    'estado', v_estado,
    'estado_texto', case v_estado
        when 'por_pagar' then 'À espera do pagamento.'
        when 'a_pagar'   then 'Pagamento a decorrer.'
        when 'pago'      then case v_ord
                                when 'onTheWay' then 'Pago. O pedido vai a caminho.'
                                when 'pickedUp' then 'Pago. O estafeta já levantou o pedido.'
                                when 'preparing' then 'Pago. A loja está a preparar o pedido.'
                                else 'Pago. O pedido está a ser tratado.' end
        when 'entregue'  then 'Pago e entregue. Obrigado!'
        when 'cancelado' then 'Este pedido foi cancelado.'
        else 'Este link já não está ativo.' end,
    'pode_pagar', v_estado in ('por_pagar', 'a_pagar'),
    'loja', v_loja,
    'para', split_part(coalesce(v_p.nome_quem_liga, ''), ' ', 1),
    'pagador', v_p.pagador,
    'itens', (select coalesce(jsonb_agg(jsonb_build_object('nome', i->>'nome', 'quantidade', (i->>'quantidade')::integer)), '[]'::jsonb)
                from jsonb_array_elements(v_p.itens) i),
    'cobrar_cents', v_p.cobrar_cents,
    'total_texto', public._b38_eur(v_p.cobrar_cents),
    'expira_hora', to_char(v_p.link_expira_em at time zone 'Europe/Lisbon', 'HH24:MI'),
    'terminado', v_estado in ('entregue', 'cancelado', 'expirado'));
end;
$$;
revoke all on function public.pedido_telefone_ver(text) from public, anon, authenticated, service_role;
grant execute on function public.pedido_telefone_ver(text) to anon, authenticated, service_role;

-- ════════════════════════════════════════════════════════════════════════════
-- 7. Pagar: reservar (volta a cotar), ligar o PaymentIntent, largar.
--    Só a Edge pedido-telefone (service_role). Um pedido tem no máximo UM PaymentIntent vivo:
--    a reserva dura 60 s e quem chega durante ela recebe 'a_preparar'; com um PI já ligado
--    devolve 'reusar' (a Edge reaproveita-o em vez de criar outro).
-- ════════════════════════════════════════════════════════════════════════════
create or replace function public.pedido_telefone_reservar_pagamento(p_codigo text)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $$
declare
  v_p record;
  v_c jsonb;
begin
  if not public._b38_cfg_bool('feature_pedido_telefone', false) then
    return jsonb_build_object('ok', false, 'erro', 'desligado');
  end if;
  if p_codigo is null or p_codigo !~ '^[0-9a-f]{64}$' then
    return jsonb_build_object('ok', false, 'erro', 'invalido');
  end if;
  select * into v_p from public.pedidos_telefone where codigo = p_codigo for update;
  if not found or v_p.dados_apagados_em is not null then
    return jsonb_build_object('ok', false, 'erro', 'invalido');
  end if;
  if v_p.estado = 'a_pagar' and v_p.payment_intent_id is not null then
    return jsonb_build_object('ok', true, 'reusar', true, 'id', v_p.id, 'draft_id', v_p.draft_id,
                              'payment_intent_id', v_p.payment_intent_id, 'stripe_account', v_p.stripe_account,
                              'cobrar_cents', v_p.cobrar_cents);
  end if;
  if v_p.estado <> 'por_pagar' then
    return jsonb_build_object('ok', false, 'erro', 'estado_' || v_p.estado);
  end if;
  if v_p.link_expira_em < now() then
    update public.pedidos_telefone set estado = 'expirado', atualizado_em = now() where id = v_p.id;
    return jsonb_build_object('ok', false, 'erro', 'expirado');
  end if;
  if v_p.pagamento_reservado_ate is not null and v_p.pagamento_reservado_ate > now() then
    return jsonb_build_object('ok', false, 'erro', 'a_preparar');
  end if;
  v_c := public._b38_cotar(v_p.id);
  if not (v_c->>'ok')::boolean then
    return v_c;
  end if;
  -- Nunca se cobra um valor que quem liga não ouviu.
  if (v_c->>'cobrar_cents')::integer <> v_p.cobrar_cents then
    update public.pedidos_telefone
       set estado = 'cancelado', cancelado_em = now(), motivo = 'preco_mudou', atualizado_em = now()
     where id = v_p.id;
    return jsonb_build_object('ok', false, 'erro', 'preco_mudou',
                              'antes_cents', v_p.cobrar_cents, 'agora_cents', (v_c->>'cobrar_cents')::integer);
  end if;
  update public.pedidos_telefone
     set pagamento_reservado_ate = now() + interval '60 seconds', atualizado_em = now()
   where id = v_p.id;
  return jsonb_build_object('ok', true, 'reusar', false, 'id', v_p.id, 'user_id', v_p.user_id,
                            'cobrar_cents', v_p.cobrar_cents, 'entrada', v_c->'entrada',
                            'link_expira_em', v_p.link_expira_em,
                            'descricao', 'Pedido por telefone Bora');
end;
$$;
revoke all on function public.pedido_telefone_reservar_pagamento(text) from public, anon, authenticated;
grant execute on function public.pedido_telefone_reservar_pagamento(text) to service_role;

create or replace function public.pedido_telefone_ligar_pagamento(
  p_id uuid, p_draft_id uuid, p_payment_intent_id text, p_stripe_account text, p_cents integer)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $$
declare
  v_p record;
begin
  select * into v_p from public.pedidos_telefone where id = p_id for update;
  if not found then return jsonb_build_object('ok', false, 'erro', 'pedido_nao_encontrado'); end if;
  if v_p.estado <> 'por_pagar' or v_p.payment_intent_id is not null
     or v_p.pagamento_reservado_ate is null or v_p.pagamento_reservado_ate < now() then
    return jsonb_build_object('ok', false, 'erro', 'sem_reserva');
  end if;
  if p_cents is distinct from v_p.cobrar_cents then
    return jsonb_build_object('ok', false, 'erro', 'valor_diferente');
  end if;
  if p_payment_intent_id is null or p_payment_intent_id !~ '^pi_' or p_draft_id is null
     or p_stripe_account not in ('pessoal', 'empresa') then
    return jsonb_build_object('ok', false, 'erro', 'dados_invalidos');
  end if;
  update public.pedidos_telefone
     set estado = 'a_pagar', draft_id = p_draft_id, payment_intent_id = p_payment_intent_id,
         stripe_account = p_stripe_account, pagamento_reservado_ate = null, atualizado_em = now()
   where id = p_id;
  return jsonb_build_object('ok', true);
end;
$$;
revoke all on function public.pedido_telefone_ligar_pagamento(uuid, uuid, text, text, integer) from public, anon, authenticated;
grant execute on function public.pedido_telefone_ligar_pagamento(uuid, uuid, text, text, integer) to service_role;

create or replace function public.pedido_telefone_largar_reserva(p_id uuid)
returns void
language sql
security definer
set search_path to 'public'
as $$
  update public.pedidos_telefone set pagamento_reservado_ate = null, atualizado_em = now()
   where id = p_id and estado = 'por_pagar' and payment_intent_id is null;
$$;
revoke all on function public.pedido_telefone_largar_reserva(uuid) from public, anon, authenticated;
grant execute on function public.pedido_telefone_largar_reserva(uuid) to service_role;

-- O PaymentIntent falhou ou foi cancelado na Stripe (a Edge confirmou-o lá antes de chamar).
-- Volta a 'por_pagar' (o familiar tenta outra vez) ou expira se o link já passou.
create or replace function public.pedido_telefone_pagamento_falhou(p_id uuid, p_payment_intent_id text)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $$
declare
  v_p record;
begin
  select * into v_p from public.pedidos_telefone where id = p_id for update;
  if not found or v_p.estado <> 'a_pagar' or v_p.payment_intent_id is distinct from p_payment_intent_id then
    return jsonb_build_object('ok', false, 'erro', 'nao_aplica');
  end if;
  update public.pedidos_telefone
     set estado = case when link_expira_em < now() then 'expirado' else 'por_pagar' end,
         draft_id = null, payment_intent_id = null, stripe_account = null,
         pagamento_reservado_ate = null, atualizado_em = now()
   where id = p_id;
  return jsonb_build_object('ok', true);
end;
$$;
revoke all on function public.pedido_telefone_pagamento_falhou(uuid, text) from public, anon, authenticated;
grant execute on function public.pedido_telefone_pagamento_falhou(uuid, text) to service_role;

-- ════════════════════════════════════════════════════════════════════════════
-- 8. Sincronizar (cron, pela Edge): pago, entregue, cancelado, expirado, RGPD.
--    Devolve à Edge os pagamentos que ela tem de ir ver à Stripe.
-- ════════════════════════════════════════════════════════════════════════════
create or replace function public.pedido_telefone_sincronizar()
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $$
declare
  v_p        record;
  v_draft    record;
  v_ord      record;
  v_canal    text := case when public._b38_cfg_bool('pedido_telefone_sms_ativo', false) then 'por_enviar' else 'sem_canal' end;
  v_loja     text;
  v_pagos    integer := 0;
  v_entregues integer := 0;
  v_cancel   integer := 0;
  v_expir    integer := 0;
  v_apag     integer := 0;
  v_ver      jsonb := '[]'::jsonb;
begin
  -- a) À espera da Stripe.
  for v_p in select * from public.pedidos_telefone where estado = 'a_pagar' for update skip locked loop
    select id, order_id, used_at into v_draft from public.payment_drafts where id = v_p.draft_id;
    if found and v_draft.order_id is not null then
      update public.pedidos_telefone
         set estado = 'pago', order_id = v_draft.order_id, pago_em = coalesce(v_draft.used_at, now()),
             atualizado_em = now()
       where id = v_p.id;
      v_pagos := v_pagos + 1;
      select name into v_loja from public.restaurants where id = v_p.restaurant_id;
      insert into public.pedido_telefone_mensagens (pedido_id, tipo, telefone, texto, estado)
      values (v_p.id, 'pago', v_p.telefone_quem_liga,
              format('Bora: o seu pedido de %s está pago%s. Avisamos quando chegar.', v_loja,
                     case when v_p.pagador = 'familiar' then ' por ' || split_part(coalesce(v_p.pagador_nome, ''), ' ', 1) else '' end),
              v_canal)
      on conflict do nothing;
      if v_p.pagador = 'familiar' then
        insert into public.pedido_telefone_mensagens (pedido_id, tipo, telefone, texto, estado)
        values (v_p.id, 'pago_familiar', v_p.pagador_telefone,
                format('Bora: pagamento de %s recebido. Obrigado! O pedido de %s já está a ser tratado.',
                       public._b38_eur(v_p.cobrar_cents), split_part(coalesce(v_p.nome_quem_liga, 'quem ligou'), ' ', 1)),
                v_canal)
        on conflict do nothing;
      end if;
    elsif not found then
      -- O rascunho desapareceu (o webhook apaga-o quando o pagamento falha ou é cancelado).
      v_ver := v_ver || jsonb_build_array(jsonb_build_object('id', v_p.id, 'payment_intent_id', v_p.payment_intent_id,
                                                            'stripe_account', v_p.stripe_account, 'motivo', 'sem_rascunho'));
    elsif v_p.atualizado_em < now() - interval '5 minutes' then
      -- Rascunho vivo mas sem pedido há mais de 5 min: a Edge vai ver o estado na Stripe.
      v_ver := v_ver || jsonb_build_array(jsonb_build_object('id', v_p.id, 'payment_intent_id', v_p.payment_intent_id,
                                                            'stripe_account', v_p.stripe_account,
                                                            'motivo', case when v_p.link_expira_em < now() then 'link_expirado' else 'a_demorar' end));
    end if;
  end loop;

  -- b) Pagos: entregue ou cancelado?
  for v_p in select * from public.pedidos_telefone where estado = 'pago' and order_id is not null for update skip locked loop
    select status, delivered_at, cancelled_at into v_ord from public.orders where id = v_p.order_id;
    if not found then continue; end if;
    if v_ord.status = 'delivered' then
      update public.pedidos_telefone set estado = 'entregue', entregue_em = coalesce(v_ord.delivered_at, now()),
             atualizado_em = now() where id = v_p.id;
      v_entregues := v_entregues + 1;
      if v_p.avisar_telefone is not null then
        insert into public.pedido_telefone_mensagens (pedido_id, tipo, telefone, texto, estado)
        values (v_p.id, 'entregue', v_p.avisar_telefone,
                format('Bora: o pedido de %s foi entregue às %s.',
                       split_part(coalesce(v_p.nome_quem_liga, 'quem ligou'), ' ', 1),
                       to_char(coalesce(v_ord.delivered_at, now()) at time zone 'Europe/Lisbon', 'HH24:MI')),
                v_canal)
        on conflict do nothing;
      end if;
    elsif v_ord.status in ('cancelled', 'canceled') then
      update public.pedidos_telefone set estado = 'cancelado', cancelado_em = coalesce(v_ord.cancelled_at, now()),
             motivo = coalesce(motivo, 'pedido_cancelado'), atualizado_em = now() where id = v_p.id;
      v_cancel := v_cancel + 1;
      insert into public.pedido_telefone_mensagens (pedido_id, tipo, telefone, texto, estado)
      values (v_p.id, 'cancelado', v_p.pagador_telefone,
              'Bora: o pedido por telefone foi cancelado. A devolução do pagamento segue o caminho normal dos cancelamentos.',
              v_canal)
      on conflict do nothing;
    end if;
  end loop;

  -- c) Links que passaram do prazo sem pagamento a decorrer; rascunhos esquecidos.
  update public.pedidos_telefone set estado = 'expirado', atualizado_em = now()
   where (estado = 'por_pagar' and link_expira_em < now()
          and (pagamento_reservado_ate is null or pagamento_reservado_ate < now()))
      or (estado in ('rascunho', 'cotado') and atualizado_em < now() - interval '1 day');
  get diagnostics v_expir = row_count;

  -- d) RGPD: o familiar, a morada e as notas só servem para esta entrega.
  update public.pedidos_telefone
     set pagador_nome = null, pagador_telefone = null, avisar_telefone = null, morada = null, notas = null,
         resumo_confirmado = null, dados_apagados_em = now()
   where dados_apagados_em is null and estado in ('entregue', 'cancelado', 'expirado')
     and atualizado_em < now() - make_interval(days => public._b38_cfg_num('pedido_telefone_apagar_dias', 30)::integer);
  get diagnostics v_apag = row_count;
  update public.pedido_telefone_mensagens m set telefone = null, texto = null, estado = 'apagada'
    from public.pedidos_telefone p
   where m.pedido_id = p.id and p.dados_apagados_em is not null and m.estado <> 'apagada';

  return jsonb_build_object('pagos', v_pagos, 'entregues', v_entregues, 'cancelados', v_cancel,
                            'expirados', v_expir, 'apagados', v_apag, 'ver_na_stripe', v_ver);
end;
$$;
revoke all on function public.pedido_telefone_sincronizar() from public, anon, authenticated;
grant execute on function public.pedido_telefone_sincronizar() to service_role;

-- Mensagens por enviar (a Edge manda-as por SMS da Bora) e o resultado de cada uma.
create or replace function public.pedido_telefone_mensagens_por_enviar(p_limite integer default 20)
returns setof public.pedido_telefone_mensagens
language sql
security definer
set search_path to 'public'
as $$
  update public.pedido_telefone_mensagens m
     set tentativas = tentativas + 1
   where m.id in (select id from public.pedido_telefone_mensagens
                   where estado = 'por_enviar' and tentativas < 3 and telefone is not null
                   order by criado_em limit greatest(1, least(coalesce(p_limite, 20), 100))
                   for update skip locked)
  returning m.*;
$$;
revoke all on function public.pedido_telefone_mensagens_por_enviar(integer) from public, anon, authenticated;
grant execute on function public.pedido_telefone_mensagens_por_enviar(integer) to service_role;

create or replace function public.pedido_telefone_mensagem_resultado(p_id bigint, p_ok boolean, p_erro text default null)
returns void
language sql
security definer
set search_path to 'public'
as $$
  update public.pedido_telefone_mensagens
     set estado = case when p_ok then 'enviada' when tentativas >= 3 then 'falhou' else 'por_enviar' end,
         enviada_em = case when p_ok then now() end, erro = left(p_erro, 300)
   where id = p_id and estado = 'por_enviar';
$$;
revoke all on function public.pedido_telefone_mensagem_resultado(bigint, boolean, text) from public, anon, authenticated;
grant execute on function public.pedido_telefone_mensagem_resultado(bigint, boolean, text) to service_role;

-- ════════════════════════════════════════════════════════════════════════════
-- 9. Painel admin (PT-BR): ver, resumo do mês, cancelar antes do pagamento, marcar mensagem
--    enviada à mão (quando não há SMS).
-- ════════════════════════════════════════════════════════════════════════════
create or replace function public.admin_pedidos_telefone_listar(p_dias integer default 30)
returns jsonb
language plpgsql
stable
security definer
set search_path to 'public'
as $$
begin
  if not public.is_admin() then
    raise exception 'admin_required' using errcode = '42501';
  end if;
  return coalesce((
    select jsonb_agg(x order by (x->>'criado_em') desc) from (
      select jsonb_build_object(
        'id', p.id, 'criado_em', p.criado_em, 'estado', p.estado, 'is_teste', p.is_teste,
        'loja', r.name, 'telefone_quem_liga', p.telefone_quem_liga, 'nome_quem_liga', p.nome_quem_liga,
        'conta_criada', p.conta_criada, 'itens', p.itens, 'morada', p.morada,
        'total_cents', p.total_cents, 'cobrar_cents', p.cobrar_cents,
        'pagador', p.pagador, 'pagador_nome', p.pagador_nome, 'pagador_telefone', p.pagador_telefone,
        'link', case when p.estado in ('por_pagar', 'a_pagar') and p.codigo is not null
                     then public._b38_cfg_txt('pedido_telefone_link_base_url', 'https://app.boraguarda.com/pagar.html?c=') || p.codigo end,
        'link_expira_em', p.link_expira_em, 'order_id', p.order_id, 'pago_em', p.pago_em,
        'entregue_em', p.entregue_em, 'motivo', p.motivo, 'chamada_id', p.chamada_id,
        'mensagens', (select coalesce(jsonb_agg(jsonb_build_object('id', m.id, 'tipo', m.tipo, 'telefone', m.telefone,
                                                                   'texto', m.texto, 'estado', m.estado, 'erro', m.erro)
                                                order by m.id), '[]'::jsonb)
                        from public.pedido_telefone_mensagens m where m.pedido_id = p.id)) x
        from public.pedidos_telefone p
        left join public.restaurants r on r.id = p.restaurant_id
       where p.criado_em > now() - make_interval(days => greatest(1, least(coalesce(p_dias, 30), 365)))
       limit 500) s), '[]'::jsonb);
end;
$$;
revoke all on function public.admin_pedidos_telefone_listar(integer) from public, anon;
grant execute on function public.admin_pedidos_telefone_listar(integer) to authenticated;

create or replace function public.admin_pedidos_telefone_resumo()
returns jsonb
language plpgsql
stable
security definer
set search_path to 'public'
as $$
declare
  v_ini timestamptz := date_trunc('month', now() at time zone 'Europe/Lisbon') at time zone 'Europe/Lisbon';
begin
  if not public.is_admin() then
    raise exception 'admin_required' using errcode = '42501';
  end if;
  return jsonb_build_object(
    'ligado', public._b38_cfg_bool('feature_pedido_telefone', false),
    'sms_ativo', public._b38_cfg_bool('pedido_telefone_sms_ativo', false),
    'criar_conta', public._b38_cfg_bool('pedido_telefone_criar_conta', false),
    'mes_montados', (select count(*) from public.pedidos_telefone where criado_em >= v_ini and not is_teste),
    'mes_links', (select count(*) from public.pedidos_telefone where criado_em >= v_ini and codigo is not null and not is_teste),
    'mes_pagos', (select count(*) from public.pedidos_telefone where pago_em >= v_ini and not is_teste),
    'mes_pagos_cents', (select coalesce(sum(cobrar_cents), 0) from public.pedidos_telefone where pago_em >= v_ini and not is_teste),
    'mes_pagos_familiar', (select count(*) from public.pedidos_telefone where pago_em >= v_ini and pagador = 'familiar' and not is_teste),
    'a_pagar_agora', (select count(*) from public.pedidos_telefone where estado = 'a_pagar'),
    'mensagens_sem_canal', (select count(*) from public.pedido_telefone_mensagens where estado = 'sem_canal'));
end;
$$;
revoke all on function public.admin_pedidos_telefone_resumo() from public, anon;
grant execute on function public.admin_pedidos_telefone_resumo() to authenticated;

create or replace function public.admin_pedido_telefone_cancelar(p_id uuid, p_motivo text)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $$
declare
  v_p record;
begin
  if not public.is_admin() then
    raise exception 'admin_required' using errcode = '42501';
  end if;
  if coalesce(length(btrim(p_motivo)), 0) < 3 then
    return jsonb_build_object('ok', false, 'erro', 'motivo_obrigatorio');
  end if;
  select * into v_p from public.pedidos_telefone where id = p_id for update;
  if not found then return jsonb_build_object('ok', false, 'erro', 'pedido_nao_encontrado'); end if;
  -- Com pagamento a decorrer ou pago não se cancela aqui: o pedido cancela-se pelo caminho
  -- normal dos pedidos (que trata da devolução).
  if v_p.estado not in ('rascunho', 'cotado', 'por_pagar') or v_p.payment_intent_id is not null
     or (v_p.pagamento_reservado_ate is not null and v_p.pagamento_reservado_ate > now()) then
    return jsonb_build_object('ok', false, 'erro', 'nao_da_para_cancelar', 'estado', v_p.estado);
  end if;
  update public.pedidos_telefone
     set estado = 'cancelado', cancelado_em = now(), motivo = left('admin: ' || btrim(p_motivo), 300),
         atualizado_em = now()
   where id = p_id;
  perform public.log_admin_action('pedido_telefone_cancelar'::text, 'pedidos_telefone'::text, p_id::text,
                                  jsonb_build_object('motivo', p_motivo, 'estado_antes', v_p.estado));
  return jsonb_build_object('ok', true);
end;
$$;
revoke all on function public.admin_pedido_telefone_cancelar(uuid, text) from public, anon;
grant execute on function public.admin_pedido_telefone_cancelar(uuid, text) to authenticated;

create or replace function public.admin_pedido_telefone_mensagem_enviada(p_mensagem_id bigint)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $$
declare
  v_n integer;
begin
  if not public.is_admin() then
    raise exception 'admin_required' using errcode = '42501';
  end if;
  update public.pedido_telefone_mensagens set estado = 'enviada', enviada_em = now(), erro = 'enviada à mão no painel'
   where id = p_mensagem_id and estado in ('sem_canal', 'falhou');
  get diagnostics v_n = row_count;
  if v_n = 1 then
    perform public.log_admin_action('pedido_telefone_mensagem_mao'::text, 'pedido_telefone_mensagens'::text,
                                    p_mensagem_id::text, '{}'::jsonb);
  end if;
  return jsonb_build_object('ok', v_n = 1);
end;
$$;
revoke all on function public.admin_pedido_telefone_mensagem_enviada(bigint) from public, anon;
grant execute on function public.admin_pedido_telefone_mensagem_enviada(bigint) to authenticated;

-- ════════════════════════════════════════════════════════════════════════════
-- 10. O cron chama a Edge (só quando há trabalho).
-- ════════════════════════════════════════════════════════════════════════════
create or replace function public.pedido_telefone_cron()
returns bigint
language plpgsql
security definer
set search_path to 'public'
as $$
declare
  v_url text;
  v_key text;
  v_req bigint;
begin
  if not (session_user in ('postgres', 'supabase_admin') or public.is_admin()) then
    raise exception 'admin_required' using errcode = '42501';
  end if;
  if not exists (select 1 from public.pedidos_telefone
                  where estado in ('rascunho', 'cotado', 'por_pagar', 'a_pagar', 'pago')
                     -- RGPD: só acorda a Edge quando o prazo de apagar já passou (não 30 dias seguidos).
                     or (dados_apagados_em is null and estado in ('entregue', 'cancelado', 'expirado')
                         and atualizado_em < now() - make_interval(days => public._b38_cfg_num('pedido_telefone_apagar_dias', 30)::integer)))
     and not exists (select 1 from public.pedido_telefone_mensagens where estado = 'por_enviar') then
    return null;
  end if;
  select decrypted_secret into v_url from vault.decrypted_secrets where name = 'project_url' limit 1;
  select decrypted_secret into v_key from vault.decrypted_secrets where name = 'service_role_key' limit 1;
  if v_url is null or v_key is null then
    raise warning '[pedido_telefone_cron] segredos do vault em falta';
    return null;
  end if;
  select net.http_post(
    url := v_url || '/functions/v1/pedido-telefone',
    headers := jsonb_build_object('Content-Type', 'application/json', 'Authorization', 'Bearer ' || v_key),
    body := '{"acao":"sincronizar"}'::jsonb,
    timeout_milliseconds := 55000
  ) into v_req;
  return v_req;
end;
$$;
revoke all on function public.pedido_telefone_cron() from public, anon, authenticated;
