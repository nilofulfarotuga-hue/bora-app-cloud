-- Aplicada em produção a 2026-12-07; ficheiro recuperado de supabase_migrations.schema_migrations pela missão fecho-tudo-2026-12-07
-- Origem: supabase/migrations/PROPOSTA_20261206_nota90_b35_parte1_vizinhos_base.sql (igual ao de produção ignorando comentários e espaços).
-- =============================================================================
-- PROPOSTA nota-90 B35 · Entrega de vizinhos · PARTE 1 (base, contas e painel)
-- 06/12/2026 · ISTO MEXE EM PAGAMENTO/DINHEIRO (devolução à carteira do cliente).
-- Autorizado pelo Danilo a 05/12/2026 10:02 ("Eu autorizo fazer o que mexe com o
-- dinheiro aí") para PREPARAR. Aplica a Claude.ai por MCP; nada foi aplicado em produção.
--
-- Regra (prompt nota-90, B35): se um segundo cliente pedir na MESMA loja nos 10 minutos
-- seguintes para uma morada a menos de 400 m pela estrada, os dois pagam metade da taxa de
-- entrega (o segundo no checkout; o primeiro com a diferença devolvida à carteira quando os
-- pedidos saem juntos) e o mesmo estafeta leva os dois. Nunca se mostra quem é o vizinho.
-- O estafeta continua a receber por cada pedido (driver_earnings não é tocado).
--
-- O que esta parte faz (só coisas NOVAS; sem DROP, sem REVOKE sobre o que já existe,
-- sem mudar assinatura nenhuma, sem tocar em pricing, despacho, ledger ou finalizePurchase):
--   1. platform_settings: feature_entrega_vizinhos = false (nasce DESLIGADO) e
--      entrega_vizinhos_config (janela 10 min, 400 m, fator de estrada 1,3, prontos 5 min).
--   2. Tabela vizinhos_pares (um pedido só entra num par; RLS ligada sem políticas:
--      só as funções abaixo leem e escrevem) e vizinhos_oferta_chamadas (perguntas do checkout,
--      para o limite por cliente; também fechada).
--   TETOS (revisão 07/12/2026; não se LIGA sem eles): entrega_vizinhos_config.teto_dia_cents
--      (10,00 €), teto_mes_cents (150,00 €) e max_pares_cliente_dia (1), dia/mês de Lisboa,
--      conferidos no fecho do par com o par trancado (FOR UPDATE) e um trinco global; o desconto
--      do checkout e a formação de pares também param quando o teto acaba. Editáveis no painel
--      (admin_vizinhos_configurar) com auditoria do antes e do depois.
--   3. Funções: distância pela estrada, procurar par, oferta no checkout (sem dados do
--      vizinho; só para a morada GUARDADA do cliente e com limite de perguntas), TETOS de custo
--      (dia, mês, pares por cliente por dia) conferidos no fecho do par, desconto do checkout, marcar desconto, carteira (função NOVA
--      wallet_credit_vizinhos com chave de idempotência; a wallet_credit_generic de 5
--      parâmetros fica como está), fecho do par, ecrã do cliente e painel admin.
--   4. Dois gatilhos AFTER em orders (criados só se não existirem): ao criar o pedido
--      (forma o par se o interruptor estiver ligado) e ao mudar o estado (fecha o par e
--      devolve à carteira quando os dois saíram juntos com o mesmo estafeta).
--
-- Desligado = nada muda: o gatilho de criação sai logo; sem pares não há devoluções.
-- Reverter (NÃO faz parte desta proposta, só se o Danilo pedir):
--   update platform_settings set value='false'::jsonb where key='feature_entrega_vizinhos';
-- (com o interruptor desligado o comportamento é exatamente o de hoje).
-- =============================================================================

-- 1. Interruptor e configuração ------------------------------------------------
insert into public.platform_settings (key, value, description, category)
values
  ('feature_entrega_vizinhos', 'false'::jsonb,
   'nota-90 B35: entrega de vizinhos (2 pedidos da mesma loja, <400 m pela estrada, 10 min) pagam metade da taxa cada. Nasce DESLIGADO.',
   'features'),
  ('entrega_vizinhos_config',
   '{"janela_min":10,"raio_estrada_m":400,"fator_estrada":1.3,"prontos_diferenca_min":5,"tipos":["restaurant","storeShopping"],"teto_dia_cents":1000,"teto_mes_cents":15000,"max_pares_cliente_dia":1,"oferta_max_hora":10,"oferta_max_moradas_dia":3}'::jsonb,
   'nota-90 B35: janela em minutos, raio pela estrada em metros, fator reta->estrada, diferença máxima entre os dois ficarem prontos (min), tipos de serviço que podem juntar; TETOS do custo para o Bora (devolvido + desconto no checkout) por dia e por mês de Lisboa em cêntimos, máximo de pares por cliente por dia; checkout: máximo de perguntas por hora e de moradas diferentes por dia por cliente.',
   'pricing')
on conflict (key) do nothing;

-- 2. Pares ---------------------------------------------------------------------
create table if not exists public.vizinhos_pares (
  id uuid primary key default gen_random_uuid(),
  restaurant_id text not null,
  pedido_a text not null unique,            -- o primeiro (paga a taxa toda, recebe a diferença)
  pedido_b text not null unique,            -- o segundo (metade no checkout, quando o encaixe existir)
  distancia_estrada_m integer not null,
  criado_em timestamptz not null default now(),
  estado text not null default 'proposto',
  taxa_a_cents integer not null default 0,  -- taxa de entrega que A pagou
  taxa_b_cents integer not null default 0,  -- taxa de entrega que B pagou (já com o desconto, se houve)
  desconto_b_checkout_cents integer not null default 0,
  devolvido_a_cents integer not null default 0,
  devolvido_b_cents integer not null default 0,
  estafeta_user_id text,
  estafeta_sugerido_em timestamptz,
  juntos_em timestamptz,
  fechado_em timestamptz,
  motivo text,
  constraint vizinhos_pares_estado_chk check (estado in ('proposto','juntos','separados','cancelado')),
  constraint vizinhos_pares_dois_pedidos_chk check (pedido_a <> pedido_b),
  constraint vizinhos_pares_valores_chk check (taxa_a_cents >= 0 and taxa_b_cents >= 0
    and desconto_b_checkout_cents >= 0 and devolvido_a_cents >= 0 and devolvido_b_cents >= 0)
);
create index if not exists vizinhos_pares_estado_idx on public.vizinhos_pares (estado, criado_em desc);
alter table public.vizinhos_pares enable row level security;
revoke all on public.vizinhos_pares from anon, authenticated;

-- Perguntas do checkout (limite por cliente: privacidade do vizinho). Só as funções escrevem.
create table if not exists public.vizinhos_oferta_chamadas (
  id bigserial primary key,
  user_id uuid not null,
  address_id uuid not null,
  em timestamptz not null default now()
);
create index if not exists vizinhos_oferta_chamadas_user_idx on public.vizinhos_oferta_chamadas (user_id, em desc);
alter table public.vizinhos_oferta_chamadas enable row level security;
revoke all on public.vizinhos_oferta_chamadas from anon, authenticated;

-- 3. Funções -------------------------------------------------------------------

-- Configuração com valores de recurso (se alguém apagar uma chave, vale o da regra).
create or replace function public._vizinhos_config()
returns jsonb
language sql stable security definer
set search_path to 'public'
as $$
  select '{"janela_min":10,"raio_estrada_m":400,"fator_estrada":1.3,"prontos_diferenca_min":5,"tipos":["restaurant","storeShopping"],"teto_dia_cents":1000,"teto_mes_cents":15000,"max_pares_cliente_dia":1,"oferta_max_hora":10,"oferta_max_moradas_dia":3}'::jsonb
         || coalesce((select value from public.platform_settings where key = 'entrega_vizinhos_config'
                       and jsonb_typeof(value) = 'object'), '{}'::jsonb)
$$;

create or replace function public._vizinhos_ligado()
returns boolean
language sql stable security definer
set search_path to 'public'
as $$
  select coalesce((select (value #>> '{}')::boolean from public.platform_settings
                    where key = 'feature_entrega_vizinhos'), false)
$$;

-- Metros pela estrada entre duas moradas. Sem motor de rotas na base, usa a linha reta
-- (_haversine_km, a mesma do resto da casa) × fator de estrada (1,3: o mesmo fator que o
-- cleaning_road_km usa para o bocadinho final até à porta). Null se faltar coordenada.
create or replace function public._vizinhos_estrada_m(p_lat1 numeric, p_lng1 numeric, p_lat2 numeric, p_lng2 numeric)
returns integer
language sql stable security definer
set search_path to 'public'
as $$
  select case when p_lat1 is null or p_lng1 is null or p_lat2 is null or p_lng2 is null then null
         else round(public._haversine_km(p_lat1, p_lng1, p_lat2, p_lng2)
                    * coalesce((public._vizinhos_config()->>'fator_estrada')::numeric, 1.3) * 1000)::int end
$$;

-- TETOS (custo para o Bora = devolvido à carteira + desconto dado no checkout).
-- Dia e mês contam pela hora de Lisboa e pela data em que o par se formou.
create or replace function public._vizinhos_inicio_dia()
returns timestamptz
language sql stable
set search_path to 'public'
as $$ select date_trunc('day', now() at time zone 'Europe/Lisbon') at time zone 'Europe/Lisbon' $$;

create or replace function public._vizinhos_inicio_mes()
returns timestamptz
language sql stable
set search_path to 'public'
as $$ select date_trunc('month', now() at time zone 'Europe/Lisbon') at time zone 'Europe/Lisbon' $$;

create or replace function public._vizinhos_gasto_cents(p_desde timestamptz)
returns integer
language sql stable security definer
set search_path to 'public'
as $$
  select coalesce(sum(devolvido_a_cents + devolvido_b_cents + desconto_b_checkout_cents), 0)::int
    from public.vizinhos_pares where criado_em >= p_desde
$$;

-- Quanto ainda se pode gastar hoje (o menor entre o que falta do dia e o que falta do mês).
create or replace function public._vizinhos_restante_cents()
returns integer
language sql stable security definer
set search_path to 'public'
as $$
  with c as (select public._vizinhos_config() cfg)
  select greatest(0, least(
           coalesce((cfg->>'teto_dia_cents')::int, 0) - public._vizinhos_gasto_cents(public._vizinhos_inicio_dia()),
           coalesce((cfg->>'teto_mes_cents')::int, 0) - public._vizinhos_gasto_cents(public._vizinhos_inicio_mes())))
    from c
$$;

-- Pares (não cancelados) em que o cliente entrou hoje, como A ou como B.
create or replace function public._vizinhos_pares_cliente_hoje(p_user_id uuid)
returns integer
language sql stable security definer
set search_path to 'public'
as $$
  select count(*)::int
    from public.vizinhos_pares v
   where v.criado_em >= public._vizinhos_inicio_dia()
     and v.estado <> 'cancelado'
     and exists (select 1 from public.orders o
                  where o.id in (v.pedido_a, v.pedido_b) and o.user_id = p_user_id)
$$;

-- Metade da taxa (o que cada um paga), arredondada ao cêntimo de cima (ROUND half-up).
-- 250 -> 125; 295 -> 148: com taxa ímpar O CLIENTE PAGA O MEIO CÊNTIMO A MAIS (paga 148 em vez
-- de 147,5 e recebe 147 de volta). A app faz a mesma conta com (taxa + 1) ~/ 2.
create or replace function public.vizinhos_metade_cents(p_taxa_cents integer)
returns integer
language sql immutable
set search_path to 'public'
as $$ select case when coalesce(p_taxa_cents, 0) <= 0 then 0 else round(p_taxa_cents / 2.0)::int end $$;

-- Procura o pedido A para um pedido (ou morada) novo. Só devolve o id; quem chama decide.
-- Regras: mesma loja; A criado nos janela_min ANTES de agora/B; A ainda não saiu da loja
-- (created/preparing/readyForPickup/callingDriver/driverAccepted); cliente diferente; mesmo tipo de pedido
-- (teste com teste, real com real); tipo de serviço que pode juntar; A ainda não está em par;
-- distância pela estrada <= raio; nenhum dos dois clientes chegou hoje ao máximo de pares
-- (max_pares_cliente_dia: trava duas contas da mesma pessoa a juntar todos os dias). O mais perto ganha.
create or replace function public._vizinhos_procurar_a(
  p_restaurant_id text, p_lat numeric, p_lng numeric, p_user_id uuid,
  p_quando timestamptz, p_service_type text, p_is_test boolean, p_excluir text default null)
returns table (pedido_a text, distancia_m integer)
language sql stable security definer
set search_path to 'public'
as $$
  with cfg as (select public._vizinhos_config() c)
  select o.id, public._vizinhos_estrada_m(o.dropoff_lat, o.dropoff_lng, p_lat, p_lng)
    from public.orders o, cfg
   where p_restaurant_id is not null
     and o.restaurant_id = p_restaurant_id
     and o.id is distinct from p_excluir
     and o.created_at <= p_quando
     and o.created_at >= p_quando - make_interval(mins => coalesce((cfg.c->>'janela_min')::int, 10))
     and o.status in ('created','preparing','readyForPickup','callingDriver','driverAccepted')
     and o.user_id is distinct from p_user_id
     and coalesce(o.is_test_order, false) = coalesce(p_is_test, false)
     and o.service_type = p_service_type
     and coalesce(o.service_type, '') in (select jsonb_array_elements_text(cfg.c->'tipos'))
     and o.scheduled_for is null
     and public._vizinhos_pares_cliente_hoje(p_user_id) < coalesce((cfg.c->>'max_pares_cliente_dia')::int, 1)
     and public._vizinhos_pares_cliente_hoje(o.user_id) < coalesce((cfg.c->>'max_pares_cliente_dia')::int, 1)
     and not exists (select 1 from public.vizinhos_pares v where v.pedido_a = o.id or v.pedido_b = o.id)
     and public._vizinhos_estrada_m(o.dropoff_lat, o.dropoff_lng, p_lat, p_lng)
         <= coalesce((cfg.c->>'raio_estrada_m')::int, 400)
   order by 2, o.created_at
   limit 1
$$;

-- Checkout do cliente (app): "este pedido entra na entrega de vizinhos?".
-- Nunca devolve nada do vizinho (nem id, nem morada, nem nome, nem distância).
-- PRIVACIDADE (revisão 07/12/2026): só responde para uma MORADA GUARDADA do próprio cliente
-- (client_addresses, pelo id; nunca coordenadas soltas) e com limite por cliente:
-- oferta_max_hora perguntas por hora (10) e oferta_max_moradas_dia moradas diferentes por dia (3).
-- Sem isto, varrer coordenadas com dezenas de chamadas dava a borda do círculo de ~308 m em reta
-- e, daí, a morada do vizinho. Com 3 pontos por dia e a janela de 10 min não há como triangular.
-- Também responde "não" se o teto do dia/mês já não tem folga.
create or replace function public.vizinhos_oferta_checkout(
  p_restaurant_id text, p_address_id uuid, p_service_type text default 'restaurant')
returns jsonb
language plpgsql volatile security definer
set search_path to 'public'
as $$
declare
  v_uid uuid := auth.uid();
  v_cfg jsonb;
  v_lat numeric;
  v_lng numeric;
  v_hora int;
  v_moradas int;
  v_a text;
begin
  if v_uid is null then return jsonb_build_object('ok', false, 'error', 'sem_sessao'); end if;
  if not public._vizinhos_ligado() then
    return jsonb_build_object('ok', true, 'ligado', false, 'elegivel', false);
  end if;
  select a.lat, a.lng into v_lat, v_lng
    from public.client_addresses a where a.id = p_address_id and a.user_id = v_uid;
  if not found then return jsonb_build_object('ok', false, 'error', 'morada_nao_e_tua'); end if;
  if v_lat is null or v_lng is null then
    return jsonb_build_object('ok', true, 'ligado', true, 'elegivel', false);
  end if;
  v_cfg := public._vizinhos_config();
  -- Um pedido de cada vez por cliente (duas abas ao mesmo tempo não passam o limite).
  perform pg_advisory_xact_lock(hashtext('vizinhos_oferta:' || v_uid::text));
  select count(*) into v_hora from public.vizinhos_oferta_chamadas
   where user_id = v_uid and em >= now() - interval '1 hour';
  if v_hora >= coalesce((v_cfg->>'oferta_max_hora')::int, 10) then
    return jsonb_build_object('ok', false, 'error', 'limite');
  end if;
  select count(distinct address_id) into v_moradas from public.vizinhos_oferta_chamadas
   where user_id = v_uid and em >= now() - interval '24 hours' and address_id <> p_address_id;
  if v_moradas >= coalesce((v_cfg->>'oferta_max_moradas_dia')::int, 3) then
    return jsonb_build_object('ok', false, 'error', 'limite');
  end if;
  insert into public.vizinhos_oferta_chamadas (user_id, address_id) values (v_uid, p_address_id);
  if public._vizinhos_restante_cents() <= 0 then
    return jsonb_build_object('ok', true, 'ligado', true, 'elegivel', false, 'parte_que_pagas', 0.5);
  end if;
  select f.pedido_a into v_a
    from public._vizinhos_procurar_a(p_restaurant_id, v_lat, v_lng, v_uid, now(), p_service_type, false) f;
  return jsonb_build_object('ok', true, 'ligado', true, 'elegivel', v_a is not null, 'parte_que_pagas', 0.5);
end;
$$;

-- Desconto do checkout em cêntimos para o pedido B (o encaixe no _create_order_core usa
-- isto; ver COMO-APLICAR.md). Desligado, sem vizinho ou teto sem folga = 0.
create or replace function public.vizinhos_desconto_checkout_cents(
  p_restaurant_id text, p_lat numeric, p_lng numeric, p_user_id uuid,
  p_service_type text, p_taxa_cents integer, p_is_test boolean default false)
returns integer
language plpgsql stable security definer
set search_path to 'public'
as $$
declare
  v_a text;
begin
  if not public._vizinhos_ligado() or coalesce(p_taxa_cents, 0) <= 0 then return 0; end if;
  -- Teto: se o desconto já não cabe no que falta do dia/mês, não há desconto.
  if p_taxa_cents - public.vizinhos_metade_cents(p_taxa_cents) > public._vizinhos_restante_cents() then return 0; end if;
  select f.pedido_a into v_a
    from public._vizinhos_procurar_a(p_restaurant_id, p_lat, p_lng, p_user_id, now(), p_service_type, p_is_test) f;
  if v_a is null then return 0; end if;
  return p_taxa_cents - public.vizinhos_metade_cents(p_taxa_cents);
end;
$$;

-- O encaixe do checkout regista aqui o desconto que deu ao pedido B (servidor apenas).
create or replace function public.vizinhos_marcar_desconto_checkout(p_order_id text, p_desconto_cents integer)
returns jsonb
language plpgsql security definer
set search_path to 'public'
as $$
declare n int;
begin
  if coalesce(p_desconto_cents, 0) < 0 then return jsonb_build_object('ok', false, 'error', 'desconto_negativo'); end if;
  update public.vizinhos_pares
     set desconto_b_checkout_cents = p_desconto_cents
   where pedido_b = p_order_id and estado = 'proposto';
  get diagnostics n = row_count;
  return jsonb_build_object('ok', n = 1);
end;
$$;

-- Carteira: função NOVA, só para a entrega de vizinhos (a wallet_credit_generic de 5
-- parâmetros não muda). Escreve UMA linha em wallet_transactions (kind 'adjustment', o
-- mesmo que a wallet_credit_gift_card usa) com chave de idempotência 'vizinhos:<par>:<pedido>'.
-- O saldo de client_wallets acerta-se sozinho pelos gatilhos que já existem
-- (_wallet_tx_before_insert + _wallet_tx_sync_balance -> wallet_recompute_balance).
create or replace function public.wallet_credit_vizinhos(
  p_user_id uuid, p_amount_cents integer, p_order_id text, p_par_id uuid)
returns jsonb
language plpgsql security definer
set search_path to 'public'
as $$
declare
  v_chave text;
begin
  if p_user_id is null then raise exception 'user_required'; end if;
  if p_amount_cents is null or p_amount_cents <= 0 then raise exception 'amount_must_be_positive'; end if;
  if p_order_id is null or p_par_id is null then raise exception 'order_and_pair_required'; end if;
  v_chave := 'vizinhos:' || p_par_id::text || ':' || p_order_id;
  if exists (select 1 from public.wallet_transactions where idempotency_key = v_chave) then
    return jsonb_build_object('success', true, 'already_credited', true, 'credited_cents', 0);
  end if;
  begin
    insert into public.wallet_transactions (user_id, amount_cents, kind, reason, related_order_id, idempotency_key)
    values (p_user_id, p_amount_cents, 'adjustment',
            'Entrega de vizinhos: metade da taxa de entrega devolvida', p_order_id, v_chave);
  exception when unique_violation then
    return jsonb_build_object('success', true, 'already_credited', true, 'credited_cents', 0);
  end;
  return jsonb_build_object('success', true, 'credited_cents', p_amount_cents);
end;
$$;

-- Fecha um par quando os dois pedidos já saíram da loja (ou um foi cancelado).
--   juntos    : os dois recolhidos pelo MESMO estafeta -> cada cliente fica a pagar metade
--               da sua taxa; devolve-se à carteira taxa paga - metade da taxa cheia.
--   separados : estafetas diferentes, ou um já foi entregue antes do outro sair -> não se
--               devolve nada a A; B fica com o desconto que teve no checkout (custo do Bora).
--   cancelado : um dos dois cancelado/rejeitado -> igual a separados.
-- Idempotente: só mexe em pares 'proposto'; a carteira tem chave de idempotência.
create or replace function public.vizinhos_fechar_par(p_par_id uuid)
returns jsonb
language plpgsql security definer
set search_path to 'public'
as $$
declare
  p public.vizinhos_pares%rowtype;
  a public.orders%rowtype;
  b public.orders%rowtype;
  v_saiu text[] := array['pickedUp','onTheWay','delivered'];
  v_fim  text[] := array['cancelled','rejected'];
  v_dev_a int := 0;
  v_dev_b int := 0;
  v_cheia_b int;
  v_restante int;
begin
  select * into p from public.vizinhos_pares where id = p_par_id for update;
  if not found or p.estado <> 'proposto' then
    return jsonb_build_object('ok', true, 'estado', coalesce(p.estado, 'nao_existe'), 'mexeu', false);
  end if;
  select * into a from public.orders where id = p.pedido_a;
  select * into b from public.orders where id = p.pedido_b;

  if a.status = any (v_fim) or b.status = any (v_fim) then
    update public.vizinhos_pares set estado = 'cancelado', fechado_em = now(),
           motivo = 'um dos pedidos foi cancelado ou recusado' where id = p.id;
    return jsonb_build_object('ok', true, 'estado', 'cancelado', 'mexeu', true);
  end if;

  -- Um entregue antes de o outro sair da loja: não saíram juntos.
  if (a.status = 'delivered' and not (b.status = any (v_saiu)))
     or (b.status = 'delivered' and not (a.status = any (v_saiu))) then
    update public.vizinhos_pares set estado = 'separados', fechado_em = now(),
           motivo = 'um foi entregue antes de o outro sair da loja' where id = p.id;
    return jsonb_build_object('ok', true, 'estado', 'separados', 'mexeu', true);
  end if;

  if not (a.status = any (v_saiu) and b.status = any (v_saiu)) then
    return jsonb_build_object('ok', true, 'estado', 'proposto', 'mexeu', false);
  end if;

  if a.assigned_driver_id is null or a.assigned_driver_id is distinct from b.assigned_driver_id then
    update public.vizinhos_pares set estado = 'separados', fechado_em = now(),
           motivo = 'saíram com estafetas diferentes' where id = p.id;
    return jsonb_build_object('ok', true, 'estado', 'separados', 'mexeu', true);
  end if;

  -- Juntos. Taxas lidas do pedido no momento do fecho (o que o cliente pagou de facto).
  p.taxa_a_cents := greatest(0, round(coalesce(a.delivery_fee, 0) * 100)::int);
  p.taxa_b_cents := greatest(0, round(coalesce(b.delivery_fee, 0) * 100)::int);
  v_dev_a := greatest(0, p.taxa_a_cents - public.vizinhos_metade_cents(p.taxa_a_cents));
  v_cheia_b := p.taxa_b_cents + p.desconto_b_checkout_cents;
  v_dev_b := greatest(0, p.taxa_b_cents - public.vizinhos_metade_cents(v_cheia_b));

  -- TETO (dia e mês de Lisboa). Um fecho de cada vez: o par já está trancado (FOR UPDATE) e o
  -- trinco global impede dois fechos ao mesmo tempo de passarem os dois o teto.
  -- O gasto já conta o desconto do checkout deste par (foi dado na hora do pedido).
  -- Tudo ou nada: se as duas devoluções não cabem, não se devolve nada e fica escrito porquê.
  perform pg_advisory_xact_lock(hashtext('vizinhos_teto'));
  v_restante := public._vizinhos_restante_cents();
  if v_dev_a + v_dev_b > v_restante then
    update public.vizinhos_pares
       set estado = 'juntos', juntos_em = now(), fechado_em = now(),
           estafeta_user_id = a.assigned_driver_id,
           taxa_a_cents = p.taxa_a_cents, taxa_b_cents = p.taxa_b_cents,
           devolvido_a_cents = 0, devolvido_b_cents = 0,
           motivo = 'saíram juntos, mas o teto do dia/mês já não chegava: sem devolução'
     where id = p.id;
    return jsonb_build_object('ok', true, 'estado', 'juntos', 'mexeu', true, 'teto', true,
                              'devolvido_a_cents', 0, 'devolvido_b_cents', 0);
  end if;

  if v_dev_a > 0 and a.user_id is not null then
    perform public.wallet_credit_vizinhos(a.user_id, v_dev_a, a.id, p.id);
  end if;
  if v_dev_b > 0 and b.user_id is not null then
    perform public.wallet_credit_vizinhos(b.user_id, v_dev_b, b.id, p.id);
  end if;

  update public.vizinhos_pares
     set estado = 'juntos', juntos_em = now(), fechado_em = now(),
         estafeta_user_id = a.assigned_driver_id,
         taxa_a_cents = p.taxa_a_cents, taxa_b_cents = p.taxa_b_cents,
         devolvido_a_cents = v_dev_a, devolvido_b_cents = v_dev_b,
         motivo = 'saíram juntos com o mesmo estafeta'
   where id = p.id;

  -- Aviso na app (texto sem nada do vizinho). Se o aviso falhar, o dinheiro fica.
  begin
    if v_dev_a > 0 then
      perform public._push_in_app_notification(a.user_id, 'entrega_vizinhos', 'Entrega de vizinhos',
        'O teu pedido seguiu com outro da mesma loja. Devolvemos ' || replace(to_char(v_dev_a / 100.0, 'FM999990.00'), '.', ',')
        || ' € à tua carteira.', a.id);
    end if;
    if v_dev_b > 0 then
      perform public._push_in_app_notification(b.user_id, 'entrega_vizinhos', 'Entrega de vizinhos',
        'O teu pedido seguiu com outro da mesma loja. Devolvemos ' || replace(to_char(v_dev_b / 100.0, 'FM999990.00'), '.', ',')
        || ' € à tua carteira.', b.id);
    end if;
  exception when others then
    raise log '[vizinhos] aviso falhou no par %: %', p.id, sqlerrm;
  end;

  return jsonb_build_object('ok', true, 'estado', 'juntos', 'mexeu', true,
                            'devolvido_a_cents', v_dev_a, 'devolvido_b_cents', v_dev_b);
end;
$$;

-- Gatilho AFTER INSERT em orders: forma o par (só com o interruptor ligado).
create or replace function public._vizinhos_ao_criar()
returns trigger
language plpgsql security definer
set search_path to 'public'
as $$
declare
  v_a text;
  v_m integer;
begin
  if not public._vizinhos_ligado() then return null; end if;
  if new.restaurant_id is null or new.dropoff_lat is null or new.scheduled_for is not null then return null; end if;
  if public._vizinhos_restante_cents() <= 0 then return null; end if;  -- teto do dia/mês gasto
  select f.pedido_a, f.distancia_m into v_a, v_m
    from public._vizinhos_procurar_a(new.restaurant_id, new.dropoff_lat, new.dropoff_lng, new.user_id,
                                     new.created_at, new.service_type, new.is_test_order, new.id) f;
  if v_a is null then return null; end if;
  insert into public.vizinhos_pares (restaurant_id, pedido_a, pedido_b, distancia_estrada_m)
  values (new.restaurant_id, v_a, new.id, v_m)
  on conflict do nothing;
  return null;
exception when others then
  -- Nunca deixa um pedido por criar por causa dos vizinhos.
  raise log '[vizinhos] ao criar % falhou: %', new.id, sqlerrm;
  return null;
end;
$$;

-- Gatilho AFTER UPDATE em orders: tenta fechar o par do pedido (corre mesmo desligado,
-- para cumprir o que já foi prometido a quem entrou num par enquanto estava ligado).
-- Se fechar o par rebentar (carteira, gatilho de saldo, ...), o bloco BEGIN … EXCEPTION
-- desfaz SÓ o que o fecho fez (dinheiro e par ficam como estavam, o par continua 'proposto')
-- e o pedido muda de estado na mesma: o estafeta nunca fica preso por causa dos vizinhos.
create or replace function public._vizinhos_ao_mudar()
returns trigger
language plpgsql security definer
set search_path to 'public'
as $$
declare
  v_par uuid;
begin
  select id into v_par from public.vizinhos_pares
   where (pedido_a = new.id or pedido_b = new.id) and estado = 'proposto';
  if v_par is not null then
    begin
      perform public.vizinhos_fechar_par(v_par);
    exception when others then
      raise log '[vizinhos] fechar o par % (pedido %) falhou: %', v_par, new.id, sqlerrm;
    end;
  end if;
  return null;
end;
$$;

do $$
begin
  if not exists (select 1 from pg_trigger where tgrelid = 'public.orders'::regclass
                  and tgname = 'trg_vizinhos_ao_criar' and not tgisinternal) then
    create trigger trg_vizinhos_ao_criar after insert on public.orders
      for each row execute function public._vizinhos_ao_criar();
  end if;
  if not exists (select 1 from pg_trigger where tgrelid = 'public.orders'::regclass
                  and tgname = 'trg_vizinhos_ao_mudar' and not tgisinternal) then
    create trigger trg_vizinhos_ao_mudar after update of status, assigned_driver_id on public.orders
      for each row when (new.status is distinct from old.status
                         or new.assigned_driver_id is distinct from old.assigned_driver_id)
      execute function public._vizinhos_ao_mudar();
  end if;
end $$;

-- App do cliente: estado do MEU pedido na entrega de vizinhos (nada do vizinho).
create or replace function public.vizinhos_meu_pedido(p_order_id text)
returns jsonb
language plpgsql stable security definer
set search_path to 'public'
as $$
declare
  v_uid uuid := auth.uid();
  p public.vizinhos_pares%rowtype;
  v_sou_a boolean;
begin
  if v_uid is null then return jsonb_build_object('ok', false, 'error', 'sem_sessao'); end if;
  if not exists (select 1 from public.orders where id = p_order_id and user_id = v_uid) then
    return jsonb_build_object('ok', false, 'error', 'pedido_nao_e_teu');
  end if;
  select * into p from public.vizinhos_pares where pedido_a = p_order_id or pedido_b = p_order_id;
  if not found then return jsonb_build_object('ok', true, 'em_par', false); end if;
  v_sou_a := p.pedido_a = p_order_id;
  return jsonb_build_object('ok', true, 'em_par', true, 'estado', p.estado,
    'desconto_checkout_cents', case when v_sou_a then 0 else p.desconto_b_checkout_cents end,
    'devolvido_cents', case when v_sou_a then p.devolvido_a_cents else p.devolvido_b_cents end);
end;
$$;

-- Painel admin (PT-BR): ver os pares, totais e o custo para o Bora.
create or replace function public.admin_vizinhos_painel(p_dias integer default 7)
returns jsonb
language plpgsql stable security definer
set search_path to 'public'
as $$
declare
  v_dias int := least(greatest(coalesce(p_dias, 7), 1), 90);
begin
  if not public.is_admin() then return jsonb_build_object('ok', false, 'error', 'so_admin'); end if;
  return jsonb_build_object(
    'ok', true,
    'ligado', public._vizinhos_ligado(),
    'config', public._vizinhos_config(),
    'dias', v_dias,
    'gasto', jsonb_build_object(
        'dia_cents', public._vizinhos_gasto_cents(public._vizinhos_inicio_dia()),
        'mes_cents', public._vizinhos_gasto_cents(public._vizinhos_inicio_mes()),
        'restante_cents', public._vizinhos_restante_cents()),
    'totais', (select jsonb_build_object(
        'pares', count(*),
        'juntos', count(*) filter (where estado = 'juntos'),
        'separados', count(*) filter (where estado = 'separados'),
        'cancelados', count(*) filter (where estado = 'cancelado'),
        'em_curso', count(*) filter (where estado = 'proposto'),
        'devolvido_cents', coalesce(sum(devolvido_a_cents + devolvido_b_cents), 0),
        'desconto_checkout_cents', coalesce(sum(desconto_b_checkout_cents), 0))
       from public.vizinhos_pares where criado_em >= now() - make_interval(days => v_dias)),
    'pares', coalesce((select jsonb_agg(jsonb_build_object(
        'id', v.id, 'loja', coalesce(r.name, v.restaurant_id), 'pedido_a', v.pedido_a, 'pedido_b', v.pedido_b,
        'distancia_m', v.distancia_estrada_m, 'estado', v.estado, 'motivo', v.motivo,
        'criado_em', to_char(v.criado_em at time zone 'Europe/Lisbon', 'DD/MM HH24:MI'),
        'taxa_a_cents', v.taxa_a_cents, 'taxa_b_cents', v.taxa_b_cents,
        'desconto_b_checkout_cents', v.desconto_b_checkout_cents,
        'devolvido_a_cents', v.devolvido_a_cents, 'devolvido_b_cents', v.devolvido_b_cents,
        'estafeta_user_id', v.estafeta_user_id) order by v.criado_em desc)
       from public.vizinhos_pares v left join public.restaurants r on r.id::text = v.restaurant_id
      where v.criado_em >= now() - make_interval(days => v_dias)), '[]'::jsonb));
end;
$$;

-- Painel admin: ligar/desligar e mudar valores (com auditoria). Valores fora de limites recusados.
create or replace function public.admin_vizinhos_configurar(p_ligado boolean default null, p_config jsonb default null)
returns jsonb
language plpgsql security definer
set search_path to 'public'
as $$
declare
  v_novo jsonb;
  v_antes jsonb := jsonb_build_object('ligado', public._vizinhos_ligado(), 'config', public._vizinhos_config());
begin
  if not public.is_admin() then return jsonb_build_object('ok', false, 'error', 'so_admin'); end if;
  if p_config is not null then
    v_novo := public._vizinhos_config() || jsonb_strip_nulls(jsonb_build_object(
      'janela_min', p_config->'janela_min', 'raio_estrada_m', p_config->'raio_estrada_m',
      'fator_estrada', p_config->'fator_estrada', 'prontos_diferenca_min', p_config->'prontos_diferenca_min',
      'teto_dia_cents', p_config->'teto_dia_cents', 'teto_mes_cents', p_config->'teto_mes_cents',
      'max_pares_cliente_dia', p_config->'max_pares_cliente_dia'));
    if jsonb_typeof(v_novo->'janela_min') <> 'number' or (v_novo->>'janela_min')::numeric not between 1 and 60
       or jsonb_typeof(v_novo->'raio_estrada_m') <> 'number' or (v_novo->>'raio_estrada_m')::numeric not between 50 and 2000
       or jsonb_typeof(v_novo->'fator_estrada') <> 'number' or (v_novo->>'fator_estrada')::numeric not between 1 and 3
       or jsonb_typeof(v_novo->'prontos_diferenca_min') <> 'number' or (v_novo->>'prontos_diferenca_min')::numeric not between 0 and 30
       or jsonb_typeof(v_novo->'teto_dia_cents') <> 'number' or (v_novo->>'teto_dia_cents')::numeric not between 0 and 100000
       or (v_novo->>'teto_dia_cents')::numeric <> trunc((v_novo->>'teto_dia_cents')::numeric)
       or jsonb_typeof(v_novo->'teto_mes_cents') <> 'number' or (v_novo->>'teto_mes_cents')::numeric not between 0 and 1000000
       or (v_novo->>'teto_mes_cents')::numeric <> trunc((v_novo->>'teto_mes_cents')::numeric)
       or (v_novo->>'teto_dia_cents')::numeric > (v_novo->>'teto_mes_cents')::numeric
       or jsonb_typeof(v_novo->'max_pares_cliente_dia') <> 'number' or (v_novo->>'max_pares_cliente_dia')::numeric not between 0 and 10
       or (v_novo->>'max_pares_cliente_dia')::numeric <> trunc((v_novo->>'max_pares_cliente_dia')::numeric) then
      return jsonb_build_object('ok', false, 'error', 'config_invalida');
    end if;
    insert into public.platform_settings (key, value, category, updated_at, updated_by)
    values ('entrega_vizinhos_config', v_novo, 'pricing', now(), auth.uid())
    on conflict (key) do update set value = excluded.value, updated_at = now(), updated_by = auth.uid();
  end if;
  if p_ligado is not null then
    insert into public.platform_settings (key, value, category, updated_at, updated_by)
    values ('feature_entrega_vizinhos', to_jsonb(p_ligado), 'features', now(), auth.uid())
    on conflict (key) do update set value = excluded.value, updated_at = now(), updated_by = auth.uid();
  end if;
  insert into public.admin_audit_log (admin_id, action, entity_type, entity_id_text, details)
  values (auth.uid(), 'entrega_vizinhos_configurar', 'platform_settings', 'feature_entrega_vizinhos',
          jsonb_build_object('ligado', p_ligado, 'config', v_novo, 'antes', v_antes));
  return jsonb_build_object('ok', true, 'ligado', public._vizinhos_ligado(), 'config', public._vizinhos_config());
end;
$$;

-- Permissões: funções NOVAS nascem fechadas; abre-se só o que a app precisa.
revoke all on function public._vizinhos_config() from public, anon, authenticated;
revoke all on function public._vizinhos_ligado() from public, anon, authenticated;
revoke all on function public._vizinhos_estrada_m(numeric, numeric, numeric, numeric) from public, anon, authenticated;
revoke all on function public._vizinhos_procurar_a(text, numeric, numeric, uuid, timestamptz, text, boolean, text) from public, anon, authenticated;
revoke all on function public._vizinhos_inicio_dia() from public, anon, authenticated;
revoke all on function public._vizinhos_inicio_mes() from public, anon, authenticated;
revoke all on function public._vizinhos_gasto_cents(timestamptz) from public, anon, authenticated;
revoke all on function public._vizinhos_restante_cents() from public, anon, authenticated;
revoke all on function public._vizinhos_pares_cliente_hoje(uuid) from public, anon, authenticated;
revoke all on function public.vizinhos_desconto_checkout_cents(text, numeric, numeric, uuid, text, integer, boolean) from public, anon, authenticated;
revoke all on function public.vizinhos_marcar_desconto_checkout(text, integer) from public, anon, authenticated;
revoke all on function public.wallet_credit_vizinhos(uuid, integer, text, uuid) from public, anon, authenticated;
revoke all on function public.vizinhos_fechar_par(uuid) from public, anon, authenticated;
revoke all on function public._vizinhos_ao_criar() from public, anon, authenticated;
revoke all on function public._vizinhos_ao_mudar() from public, anon, authenticated;
revoke all on function public.vizinhos_oferta_checkout(text, uuid, text) from public, anon;
revoke all on function public.vizinhos_meu_pedido(text) from public, anon;
revoke all on function public.admin_vizinhos_painel(integer) from public, anon;
revoke all on function public.admin_vizinhos_configurar(boolean, jsonb) from public, anon;
grant execute on function public.vizinhos_metade_cents(integer) to authenticated;
-- Aberta a authenticated SÓ nesta forma: morada guardada do próprio cliente + limite por hora/dia
-- (a forma antiga com coordenadas soltas não existe: nunca foi aplicada).
grant execute on function public.vizinhos_oferta_checkout(text, uuid, text) to authenticated;
grant execute on function public.vizinhos_meu_pedido(text) to authenticated;
grant execute on function public.admin_vizinhos_painel(integer) to authenticated;
grant execute on function public.admin_vizinhos_configurar(boolean, jsonb) to authenticated;
