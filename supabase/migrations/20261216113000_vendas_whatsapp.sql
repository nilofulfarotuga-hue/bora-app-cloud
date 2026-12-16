-- 2026-12-16 — missão vendas-whatsapp (ordem do Danilo 16/12 09:41/09:43, adendo 10:15).
-- Comprar no Bora pela conversa do WhatsApp da loja (937 501 673).
--
-- O QUE FAZ (nada de preços, taxas ou comissões novas: tudo usa o que já existe):
--   0. Definições: vendas_whatsapp_ligado (interruptor, nasce DESLIGADO) e
--      vendas_whatsapp_numeros_teste (números que podem comprar com o interruptor desligado).
--   1. users.origem: de onde veio a conta ('whatsapp' para as contas criadas na conversa).
--   2. vendas_whatsapp_conversas: o passo do guião de cada número (carrinho, cadastro, etc.).
--   3. vendas_whatsapp_pedidos: cada compra feita pela conversa (dinheiro ou link de pagamento).
--   4. Pedido por telefone (B38) passa a servir também o WhatsApp:
--        - pedidos_telefone.canal ('telefone' | 'whatsapp');
--        - pedido_telefone_montar aceita também as lojas PARCEIRAS de outras categorias
--          (ovos, farmácias, festas — preço fixo, igual à app); supermercados não-parceiros
--          continuam fora do link (o valor final só se sabe com o talão: vão a dinheiro ou pela app);
--        - mensagens SMS de pedidos do canal whatsapp nascem 'apagada' (o aviso vai pelo WhatsApp).
--   5. orders.platform = 'whatsapp' para os pedidos nascidos na conversa (o gatilho que já existe
--      passa a respeitar a marca da transação 'bora.canal' e os links pagos do canal whatsapp).
--   6. vendas_wa_criar_pedido: pedido a DINHEIRO pelo MESMO create_order da app, em nome da conta
--      (como a cotação oficial do B38 faz), com agendamento pelo mesmo app.agendar_para.
--   7. vendas_wa_lojas: as lojas que a app mostra a todos (aprovadas, ativas, sem "em breve",
--      não escondidas, não demo), com aberta/abre_as, as mais pedidas primeiro.
--   8. vendas_whatsapp_ronda (cron de minuto a minuto): avisos de estado do pedido, "pagamento
--      recebido", link expirado, lembrete único do carrinho parado 15 min, pedido de estrelas e a
--      dica da app UMA vez depois da 1.ª entrega. Tudo pela fila whatsapp_saida (porta do PC).
--   9. Painel: leitura das duas tabelas só para admin (RLS) + admin_vendas_whatsapp_resumo.
--
-- Rollback: ver o fim do ficheiro.

-- ════════════════════════════════════════════════════════════════════════════
-- 0. Definições
-- ════════════════════════════════════════════════════════════════════════════
insert into public.platform_settings (key, value, description, category) values
  ('vendas_whatsapp_ligado', 'false'::jsonb,
   'Vendas pelo WhatsApp: o robô da loja mostra lojas e produtos, monta o carrinho, cria a conta (nome, morada) e faz o pedido (dinheiro até ao limite, ou link de cartão/MB Way). Desligado: só os números de teste compram pela conversa.',
   'cliente'),
  ('vendas_whatsapp_numeros_teste', '["351931992662"]'::jsonb,
   'Vendas pelo WhatsApp: números (só dígitos, com 351) que compram pela conversa mesmo com o interruptor desligado. Os pedidos destes números são de teste (conta @boraapp.test).',
   'cliente')
on conflict (key) do nothing;

-- ════════════════════════════════════════════════════════════════════════════
-- 1. Origem da conta
-- ════════════════════════════════════════════════════════════════════════════
alter table public.users add column if not exists origem text;
comment on column public.users.origem is
  'De onde veio a conta quando não foi a app: whatsapp (venda pela conversa), pedido_telefone. Nulo = app.';
create index if not exists users_origem_idx on public.users (origem) where origem is not null;

-- ════════════════════════════════════════════════════════════════════════════
-- 2. Conversas de venda (uma linha por número)
-- ════════════════════════════════════════════════════════════════════════════
create table if not exists public.vendas_whatsapp_conversas (
  numero          text primary key,
  user_id         uuid,
  passo           text not null default 'inicio',
  categoria       text,
  loja_id         text,
  carrinho        jsonb not null default '[]'::jsonb,
  opcoes          jsonb,
  cadastro        jsonb not null default '{}'::jsonb,
  morada          jsonb,
  quando          text,
  agendar_para    timestamptz,
  pagamento       text,
  cotacao         jsonb,
  sugestao_feita  boolean not null default false,
  pedido_id       bigint,
  teste           boolean not null default false,
  lembrete_em     timestamptz,
  ultima_msg_em   timestamptz not null default now(),
  criado_em       timestamptz not null default now(),
  atualizado_em   timestamptz not null default now()
);
create index if not exists vendas_wa_conversas_passo_idx on public.vendas_whatsapp_conversas (passo, ultima_msg_em);
alter table public.vendas_whatsapp_conversas enable row level security;

-- ════════════════════════════════════════════════════════════════════════════
-- 3. Compras feitas pela conversa
-- ════════════════════════════════════════════════════════════════════════════
create table if not exists public.vendas_whatsapp_pedidos (
  id                    bigserial primary key,
  numero                text not null,
  user_id               uuid,
  restaurant_id         text,
  loja                  text,
  metodo                text not null,
  total_cents           integer,
  order_id              text,
  pedido_telefone_id    uuid,
  link                  text,
  estado                text not null default 'criado',
  ultimo_aviso          text,
  avaliacao             smallint,
  avaliado_em           timestamptz,
  pedir_estrelas_em     timestamptz,
  dica_app_em           timestamptz,
  conta_criada          boolean not null default false,
  teste                 boolean not null default false,
  criado_em             timestamptz not null default now(),
  atualizado_em         timestamptz not null default now(),
  constraint vendas_wa_pedidos_metodo_check check (metodo in ('dinheiro', 'cartao', 'mbway')),
  constraint vendas_wa_pedidos_avaliacao_check check (avaliacao is null or avaliacao between 1 and 5)
);
create index if not exists vendas_wa_pedidos_numero_idx on public.vendas_whatsapp_pedidos (numero, criado_em desc);
create index if not exists vendas_wa_pedidos_order_idx on public.vendas_whatsapp_pedidos (order_id) where order_id is not null;
create index if not exists vendas_wa_pedidos_estado_idx on public.vendas_whatsapp_pedidos (estado, atualizado_em);
alter table public.vendas_whatsapp_pedidos enable row level security;

do $$
begin
  if not exists (select 1 from pg_policies where schemaname = 'public'
                   and tablename = 'vendas_whatsapp_conversas' and policyname = 'vendas_wa_conversas_le_admin') then
    create policy vendas_wa_conversas_le_admin on public.vendas_whatsapp_conversas
      for select to authenticated using ((select public.is_admin()));
  end if;
  if not exists (select 1 from pg_policies where schemaname = 'public'
                   and tablename = 'vendas_whatsapp_pedidos' and policyname = 'vendas_wa_pedidos_le_admin') then
    create policy vendas_wa_pedidos_le_admin on public.vendas_whatsapp_pedidos
      for select to authenticated using ((select public.is_admin()));
  end if;
end $$;
revoke all on public.vendas_whatsapp_conversas from anon;
revoke all on public.vendas_whatsapp_pedidos from anon;
revoke insert, update, delete on public.vendas_whatsapp_conversas from authenticated;
revoke insert, update, delete on public.vendas_whatsapp_pedidos from authenticated;

-- ════════════════════════════════════════════════════════════════════════════
-- 4. Pedido por telefone (B38) também para o WhatsApp
-- ════════════════════════════════════════════════════════════════════════════
alter table public.pedidos_telefone add column if not exists canal text not null default 'telefone';
do $$
begin
  if not exists (select 1 from pg_constraint where conname = 'pedidos_telefone_canal_check') then
    alter table public.pedidos_telefone add constraint pedidos_telefone_canal_check
      check (canal in ('telefone', 'whatsapp'));
  end if;
end $$;

-- Igual à de 07/12 (20261207144225, secção 2) com DUAS mudanças, marcadas "16/12":
--   a) a loja pode ser parceira de outra categoria (store, pharmacy, festas) — preço fixo;
--   b) guarda o canal (p_dados.canal = 'whatsapp').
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
  v_canal   text := case when p_dados->>'canal' = 'whatsapp' then 'whatsapp' else 'telefone' end;  -- 16/12 b)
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
  -- 16/12 a): restaurantes (como antes) OU lojas parceiras de preço fixo (ovos, farmácias, festas).
  if not found
     or not (v_loja.category = 'restaurant'
             or (v_loja.parceira and v_loja.category in ('store', 'pharmacy', 'festas')))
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
                                         notas, is_teste, canal)
    values (left(p_dados->>'chamada_id', 60), v_tel, v_uid, coalesce((p_dados->>'conta_criada')::boolean, false),
            left(nullif(btrim(p_dados->>'nome'), ''), 80), v_loja.id, v_itens, left(p_dados->>'morada', 300),
            v_lat, v_lng, v_dist, left(nullif(btrim(p_dados->>'notas'), ''), 300),
            coalesce((p_dados->>'teste')::boolean, false), v_canal)
    returning id into v_id;
  end if;
  return jsonb_build_object('ok', true, 'id', v_id, 'loja', v_loja.name, 'itens', v_itens, 'distancia_km', v_dist);
end;
$$;
revoke all on function public.pedido_telefone_montar(jsonb) from public, anon, authenticated;
grant execute on function public.pedido_telefone_montar(jsonb) to service_role;

-- As mensagens SMS de um pedido do canal whatsapp não saem por SMS: o aviso vai pela conversa.
create or replace function public._pedido_telefone_msg_canal()
returns trigger
language plpgsql
security definer
set search_path to 'public'
as $$
begin
  if exists (select 1 from public.pedidos_telefone p where p.id = new.pedido_id and p.canal = 'whatsapp') then
    new.estado := 'apagada';
  end if;
  return new;
end;
$$;
revoke all on function public._pedido_telefone_msg_canal() from public, anon, authenticated;
drop trigger if exists trg_pedido_telefone_msg_canal on public.pedido_telefone_mensagens;
create trigger trg_pedido_telefone_msg_canal
  before insert on public.pedido_telefone_mensagens
  for each row execute function public._pedido_telefone_msg_canal();

-- ════════════════════════════════════════════════════════════════════════════
-- 5. orders.platform = 'whatsapp' para os pedidos da conversa
-- ════════════════════════════════════════════════════════════════════════════
create or replace function public._orders_marca_plataforma()
returns trigger
language plpgsql
security definer
set search_path to 'public'
as $$
begin
  -- 16/12 (vendas-whatsapp): pedido feito na conversa do WhatsApp.
  if coalesce(current_setting('bora.canal', true), '') = 'whatsapp' then
    new.platform := 'whatsapp';
    return new;
  end if;
  if new.platform is null and new.payment_intent_id is not null
     and exists (select 1 from public.pedidos_telefone p
                  where p.payment_intent_id = new.payment_intent_id and p.canal = 'whatsapp') then
    new.platform := 'whatsapp';
    return new;
  end if;
  if new.platform is null and new.user_id is not null then
    select u.platform into new.platform from public.users u where u.id = new.user_id;
  end if;
  return new;
end;
$$;

-- ════════════════════════════════════════════════════════════════════════════
-- 6. Pedido a DINHEIRO pela conversa: o mesmo create_order da app, em nome da conta.
--    Só a Edge vendas-whatsapp (service_role) chama. p_entrada = o que a app manda.
-- ════════════════════════════════════════════════════════════════════════════
create or replace function public.vendas_wa_criar_pedido(p_user uuid, p_entrada jsonb,
                                                          p_agendar_para timestamptz default null)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $$
declare
  v_claims text := current_setting('request.jwt.claims', true);
  v_sub    text := current_setting('request.jwt.claim.sub', true);
  v_res    jsonb;
begin
  if p_user is null or not exists (select 1 from public.users where id = p_user) then
    return jsonb_build_object('ok', false, 'erro', 'sem_conta');
  end if;
  if coalesce(p_entrada->>'payment_method', '') <> 'cash' then
    return jsonb_build_object('ok', false, 'erro', 'so_dinheiro');
  end if;
  if p_agendar_para is not null then
    if not coalesce((public._sched_cfg()->>'enabled')::boolean, false) then
      return jsonb_build_object('ok', false, 'erro', 'agendar_desligado');
    end if;
    perform set_config('app.agendar_para', p_agendar_para::text, true);
  end if;
  perform set_config('bora.canal', 'whatsapp', true);
  -- Fala pela conta do cliente só durante esta chamada (igual à _b38_cotacao_oficial).
  perform set_config('request.jwt.claims', jsonb_build_object('sub', p_user, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', p_user::text, true);
  v_res := public.create_order(p_entrada - 'user_id');
  perform set_config('request.jwt.claims', coalesce(v_claims, ''), true);
  perform set_config('request.jwt.claim.sub', coalesce(v_sub, ''), true);
  perform set_config('bora.canal', '', true);
  perform set_config('app.agendar_para', '', true);
  return coalesce(v_res, '{}'::jsonb) || jsonb_build_object('ok', coalesce(v_res->>'order_id', '') <> '');
end;
$$;
revoke all on function public.vendas_wa_criar_pedido(uuid, jsonb, timestamptz) from public, anon, authenticated;
grant execute on function public.vendas_wa_criar_pedido(uuid, jsonb, timestamptz) to service_role;

-- ════════════════════════════════════════════════════════════════════════════
-- 7. Lojas que a app mostra a todos, por categoria, as mais pedidas primeiro.
--    p_categoria: supermarket | restaurant | pharmacy | store | festas | ovos | null (todas)
-- ════════════════════════════════════════════════════════════════════════════
create or replace function public.vendas_wa_lojas(p_categoria text default null)
returns jsonb
language sql
stable
security definer
set search_path to 'public'
as $$
  select coalesce(jsonb_agg(jsonb_build_object(
           'loja_id', r.id, 'nome', r.name, 'categoria', r.category,
           'parceira', coalesce(r.is_partner, false),
           'aberta', coalesce((o.e->>'is_open')::boolean, true) and not coalesce(r.pausa_ate > now(), false),
           'abre_as', o.e->>'opens_at', 'abre_dia', o.e->>'opens_dia',
           'pedidos_60d', coalesce(c.n, 0))
         order by coalesce(c.n, 0) desc, r.name), '[]'::jsonb)
    from public.restaurants r
    cross join lateral (select public.is_partner_open(r.id, now()) as e) o
    left join lateral (select count(*) as n from public.orders x
                        where x.restaurant_id = r.id and x.created_at > now() - interval '60 days'
                          and not coalesce(x.is_test_order, false)) c on true
   where r.approval_status = 'approved' and coalesce(r.is_active_admin, true)
     and not coalesce(r.coming_soon, false) and not coalesce(r.so_lista_permissao, false)
     and not public.is_demo_restaurant(r.id)
     and (p_categoria is null
          or r.category = p_categoria
          or (p_categoria = 'ovos' and r.id = 'ovos-frescos-guarda'))
$$;
revoke all on function public.vendas_wa_lojas(text) from public, anon, authenticated;
grant execute on function public.vendas_wa_lojas(text) to service_role;

-- ════════════════════════════════════════════════════════════════════════════
-- 8. A ronda (cron de minuto a minuto): avisos pela fila whatsapp_saida.
-- ════════════════════════════════════════════════════════════════════════════
create or replace function public._vendas_wa_avisar(p_numero text, p_texto text, p_motivo text, p_teste boolean)
returns void
language sql
security definer
set search_path to 'public'
as $$
  insert into public.whatsapp_saida (numero, texto, porta_destino, motivo, origem, estado)
  values (p_numero, case when p_teste then '[TESTE] ' else '' end || p_texto, 'pc-extensao',
          'vendas-whatsapp:' || p_motivo, 'vendas-whatsapp', 'pendente');
$$;
revoke all on function public._vendas_wa_avisar(text, text, text, boolean) from public, anon, authenticated;

create or replace function public._vendas_wa_etapa(p_status text, p_service_type text, p_parceira boolean)
returns text
language sql
immutable
as $$
  select case
    when p_status in ('cancelled', 'canceled', 'rejected') then 'cancelado'
    when p_status = 'delivered' then 'entregue'
    when p_status = 'onTheWay' then 'a_caminho'
    when p_status = 'pickedUp' then 'a_caminho'
    when p_status = 'driverAccepted' and p_service_type = 'storeShopping' then 'a_comprar'
    when p_parceira and p_status in ('preparing', 'callingDriver', 'driverAccepted') then 'aceite'
    else null end
$$;

create or replace function public._vendas_wa_ordem(p_etapa text)
returns integer
language sql
immutable
as $$
  select case p_etapa when 'criado' then 0 when 'aceite' then 1 when 'a_comprar' then 2
                      when 'a_caminho' then 3 when 'entregue' then 4 when 'cancelado' then 5 else -1 end
$$;

create or replace function public.vendas_whatsapp_ronda()
returns integer
language plpgsql
security definer
set search_path to 'public'
as $$
declare
  v_n     integer := 0;
  r       record;
  v_etapa text;
  v_txt   text;
  v_bem   boolean;
begin
  if not (session_user in ('postgres', 'supabase_admin') or public.is_admin()) then
    raise exception 'admin_required' using errcode = '42501';
  end if;

  -- a) Link de cartão/MB Way: pago → pedido criado; expirado/cancelado → avisa uma vez.
  for r in select v.id, v.numero, v.teste, pt.order_id, pt.estado as pt_estado
             from public.vendas_whatsapp_pedidos v
             join public.pedidos_telefone pt on pt.id = v.pedido_telefone_id
            where v.order_id is null and v.estado = 'a_pagar' loop
    if r.order_id is not null then
      update public.vendas_whatsapp_pedidos
         set order_id = r.order_id, estado = 'pago', ultimo_aviso = 'criado', atualizado_em = now()
       where id = r.id;
      perform public._vendas_wa_avisar(r.numero, 'Pagamento recebido ✅ O teu pedido já está feito. Vou avisando por aqui.', 'pago', r.teste);
      v_n := v_n + 1;
    elsif r.pt_estado in ('expirado', 'cancelado') then
      update public.vendas_whatsapp_pedidos set estado = r.pt_estado, atualizado_em = now() where id = r.id;
      perform public._vendas_wa_avisar(r.numero, 'O link de pagamento expirou e o pedido não seguiu. Se ainda quiseres, é só dizer "quero" 🙂', 'link-expirou', r.teste);
      v_n := v_n + 1;
    end if;
  end loop;

  -- b) Estado do pedido: aceite, a comprar, a caminho, entregue (com estrelas), cancelado.
  for r in select v.id, v.numero, v.teste, v.ultimo_aviso, o.status, o.service_type,
                  coalesce(o.is_partner_store, false) as parceira
             from public.vendas_whatsapp_pedidos v
             join public.orders o on o.id = v.order_id
            where v.estado not in ('entregue', 'cancelado', 'expirado')
              and v.criado_em > now() - interval '2 days' loop
    v_etapa := public._vendas_wa_etapa(r.status, r.service_type, r.parceira);
    if v_etapa is null or public._vendas_wa_ordem(v_etapa) <= public._vendas_wa_ordem(coalesce(r.ultimo_aviso, 'criado')) then
      continue;
    end if;
    v_txt := case v_etapa
      when 'aceite'    then 'A loja aceitou o teu pedido ✅ Já está a ser preparado.'
      when 'a_comprar' then 'O estafeta já está a fazer as tuas compras 🛒'
      when 'a_caminho' then 'O teu pedido está a caminho 🛵'
      when 'entregue'  then 'Entregue! Correu bem? Responde de 1 a 5 ⭐'
      when 'cancelado' then 'O teu pedido foi cancelado. Se precisares de ajuda, é só escrever.'
    end;
    update public.vendas_whatsapp_pedidos
       set ultimo_aviso = v_etapa,
           estado = case when v_etapa in ('entregue', 'cancelado') then v_etapa else estado end,
           pedir_estrelas_em = case when v_etapa = 'entregue' then now() else pedir_estrelas_em end,
           atualizado_em = now()
     where id = r.id;
    perform public._vendas_wa_avisar(r.numero, v_txt, 'estado-' || v_etapa, r.teste);
    v_n := v_n + 1;
  end loop;

  -- c) A dica da app: UMA vez por número, 20 min depois da 1.ª entrega.
  for r in select v.id, v.numero, v.teste, v.user_id
             from public.vendas_whatsapp_pedidos v
            where v.estado = 'entregue' and v.dica_app_em is null
              and v.pedir_estrelas_em < now() - interval '20 minutes'
              and not exists (select 1 from public.vendas_whatsapp_pedidos w
                               where w.numero = v.numero and w.dica_app_em is not null) loop
    -- O BEMVINDO só se diz se valer para esta conta (ativo, com usos livres, nunca usado por ela).
    select exists (select 1 from public.promo_codes p
                    where upper(p.code) = 'BEMVINDO' and p.is_active
                      and (p.max_uses is null or p.uses_count < p.max_uses)
                      and (p.valid_until is null or p.valid_until > now()))
           and not exists (select 1 from public.promo_code_uses u
                            where upper(u.code) = 'BEMVINDO' and u.user_id = r.user_id)
      into v_bem;
    v_txt := case when v_bem
      then 'Dica: na app Bora pedes ainda mais rápido e ganhas 5 € com o código BEMVINDO 👉 boraguarda.com/baixar (entras com este número)'
      else 'Dica: na app Bora pedes ainda mais rápido 👉 boraguarda.com/baixar (entras com este número)' end;
    update public.vendas_whatsapp_pedidos set dica_app_em = now(), atualizado_em = now() where id = r.id;
    perform public._vendas_wa_avisar(r.numero, v_txt, 'dica-app', r.teste);
    v_n := v_n + 1;
  end loop;

  -- d) Carrinho parado 15 min a meio do guião: UMA mensagem, depois silêncio.
  for r in select c.numero, c.teste from public.vendas_whatsapp_conversas c
            where c.lembrete_em is null
              and c.passo not in ('inicio', 'fim', 'a_pagar', 'lembrete', 'avaliar')
              and c.ultima_msg_em < now() - interval '15 minutes'
              and c.ultima_msg_em > now() - interval '3 hours'
              and (jsonb_array_length(c.carrinho) > 0 or c.loja_id is not null) loop
    update public.vendas_whatsapp_conversas
       set lembrete_em = now(), atualizado_em = now()
     where numero = r.numero;
    perform public._vendas_wa_avisar(r.numero, 'Guardei o teu carrinho, queres continuar?' || E'\n' || '1 Sim  2 Não', 'lembrete', r.teste);
    v_n := v_n + 1;
  end loop;

  return v_n;
end;
$$;
revoke all on function public.vendas_whatsapp_ronda() from public, anon, authenticated;

do $$
begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    if exists (select 1 from cron.job where jobname = 'vendas-whatsapp-ronda') then
      perform cron.unschedule('vendas-whatsapp-ronda');
    end if;
    perform cron.schedule('vendas-whatsapp-ronda', '* * * * *', 'select public.vendas_whatsapp_ronda()');
  end if;
end $$;

-- ════════════════════════════════════════════════════════════════════════════
-- 9. Painel (PT-BR): resumo para o ecrã "Vendas pelo WhatsApp".
-- ════════════════════════════════════════════════════════════════════════════
create or replace function public.admin_vendas_whatsapp_resumo(p_dias integer default 30)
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
  return jsonb_build_object(
    'ligado', coalesce((select value = 'true'::jsonb from public.platform_settings where key = 'vendas_whatsapp_ligado'), false),
    'conversas_ativas', (select count(*) from public.vendas_whatsapp_conversas
                          where ultima_msg_em > now() - interval '24 hours' and passo not in ('inicio', 'fim')),
    'pedidos', (select count(*) from public.vendas_whatsapp_pedidos
                 where criado_em > now() - make_interval(days => p_dias) and not teste),
    'pedidos_entregues', (select count(*) from public.vendas_whatsapp_pedidos
                           where criado_em > now() - make_interval(days => p_dias) and not teste and estado = 'entregue'),
    'contas_criadas', (select count(*) from public.users
                        where origem = 'whatsapp' and created_at > now() - make_interval(days => p_dias)),
    'media_estrelas', (select round(avg(avaliacao)::numeric, 1) from public.vendas_whatsapp_pedidos
                        where avaliacao is not null and criado_em > now() - make_interval(days => p_dias))
  );
end;
$$;
revoke all on function public.admin_vendas_whatsapp_resumo(integer) from public, anon;
grant execute on function public.admin_vendas_whatsapp_resumo(integer) to authenticated;

-- ════════════════════════════════════════════════════════════════════════════
-- ROLLBACK (à mão, se for preciso):
--   select cron.unschedule('vendas-whatsapp-ronda');
--   update platform_settings set value = 'false' where key = 'vendas_whatsapp_ligado';
--   pedido_telefone_montar: voltar a criar a de 20261207144225 (secção 2);
--   _orders_marca_plataforma: voltar ao corpo de 3 linhas (só users.platform);
--   drop trigger trg_pedido_telefone_msg_canal on pedido_telefone_mensagens;
--   As tabelas vendas_whatsapp_* e as colunas novas podem ficar (não mudam nada sozinhas).
-- ════════════════════════════════════════════════════════════════════════════
