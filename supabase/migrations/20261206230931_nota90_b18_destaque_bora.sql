-- Aplicada em produção a 2026-12-06; ficheiro recuperado de supabase_migrations.schema_migrations pela missão fecho-tudo-2026-12-07
-- Origem: supabase/migrations/PROPOSTA_20261206_nota90_b18_destaque_bora.sql (texto igual ao de produção).
-- ============================================================================
-- PROPOSTA (NÃO APLICADA) · nota-90 B18 · DESTAQUE BORA — anúncios dos parceiros
-- 06/12/2026 · ramo ai/2026-12-06-nota-90-b18
--
-- ⚠️ ISTO MEXE EM PAGAMENTO/DINHEIRO (o parceiro passa a dever o destaque).
-- Esta parte NÃO cobra nada: guarda os pedidos de destaque, a aprovação do admin,
-- as tranches "a cobrar" de cada semana e as métricas (vistas, cliques, pedidos).
-- A linha no acerto semanal está À PARTE, em
--   PROPOSTA_20261206_nota90_b18_destaque_acerto.sql
-- e só se aplica com o "autorizo" do Danilo. Sem ela, nenhum euro sai do parceiro.
--
-- O que é: o parceiro compra, na app, destaque no topo de uma categoria
-- (restaurantes, supermercados, farmácia, lojas), na faixa da página inicial ou
-- no topo da pesquisa, por 7, 14 ou 30 dias. Preço por semana (5 € categoria e
-- pesquisa, 7 € página inicial) em platform_settings, mudável no painel. No
-- máximo 3 destaques ao mesmo tempo em cada lugar (cada categoria conta à parte).
-- Sai sempre a etiqueta "Patrocinado" (na app). Foto sempre real da loja (uma das
-- fotos que a loja já tem: photo_url, cover_url, hero_image_url ou gallery_urls).
-- O admin aprova. Preço fica fixo no momento do pedido.
--
-- Nasce DESLIGADO: feature_destaque_bora = false. Desligado, o parceiro não pede,
-- o cliente não vê e nada se regista.
--
-- Não toca em: orders (só LÊ para contar pedidos vindos do destaque), ledger,
-- carteiras, tokens, funções de acerto, pricing, dispatch, Stripe.
-- Funções novas: fechadas a anon (revoke from public, anon; grant to authenticated).
-- Tabelas novas: RLS ligada, sem políticas (só se entra pelas funções).
-- Idempotente: pode correr duas vezes.
-- ============================================================================

-- ── 1. Definições (todas novas; on conflict do nothing = não pisa o que o admin mudou)
insert into public.platform_settings (key, value, description, category) values
  ('feature_destaque_bora', 'false'::jsonb,
   'Destaque Bora (anúncios dos parceiros): parceiro pede destaque, admin aprova, cliente vê com a etiqueta "Patrocinado". Desligado: nada aparece nem se pede.',
   'destaque_bora'),
  ('destaque_preco_semana_categoria', '5'::jsonb,
   'Destaque Bora: preço por semana (euros) no topo de uma categoria. Fica fixo no destaque quando o parceiro pede.',
   'destaque_bora'),
  ('destaque_preco_semana_pesquisa', '5'::jsonb,
   'Destaque Bora: preço por semana (euros) no topo da pesquisa.',
   'destaque_bora'),
  ('destaque_preco_semana_inicio', '7'::jsonb,
   'Destaque Bora: preço por semana (euros) na faixa da página inicial.',
   'destaque_bora'),
  ('destaque_max_por_lugar', '3'::jsonb,
   'Destaque Bora: máximo de destaques ao mesmo tempo em cada lugar (cada categoria conta à parte).',
   'destaque_bora'),
  ('destaque_janela_pedido_horas', '24'::jsonb,
   'Destaque Bora: um pedido conta como "vindo do destaque" se o cliente tocou no destaque até N horas antes.',
   'destaque_bora')
on conflict (key) do nothing;

-- ── 2. Tabelas
create table if not exists public.destaques_bora (
  id             uuid primary key default gen_random_uuid(),
  restaurant_id  text not null references public.restaurants(id) on delete cascade,
  lugar          text not null check (lugar in ('categoria', 'inicio', 'pesquisa')),
  categoria      text check (categoria in ('restaurantes', 'supermercados', 'farmacia', 'lojas')),
  dias           integer not null check (dias in (7, 14, 30)),
  inicio         date not null,
  fim            date not null,
  foto_url       text not null check (length(foto_url) between 8 and 1000),
  titulo         text check (titulo is null or length(titulo) <= 60),
  preco_semana   numeric(10,2) not null check (preco_semana >= 0),
  valor_total    numeric(10,2) not null check (valor_total >= 0),
  estado         text not null default 'pendente'
                 check (estado in ('pendente', 'aprovado', 'recusado', 'cancelado', 'suspenso')),
  motivo         text,
  pedido_por     uuid,
  pedido_em      timestamptz not null default now(),
  decidido_por   uuid,
  decidido_em    timestamptz,
  constraint destaques_bora_categoria_so_no_lugar_categoria
    check ((lugar = 'categoria') = (categoria is not null)),
  constraint destaques_bora_fim_certo check (fim = inicio + dias - 1)
);
create index if not exists destaques_bora_ativos_idx
  on public.destaques_bora (lugar, categoria, inicio, fim) where estado = 'aprovado';
create index if not exists destaques_bora_loja_idx on public.destaques_bora (restaurant_id, pedido_em desc);

-- Tranches a cobrar: uma por cada 7 dias do destaque (30 dias = 4 de 7 + 1 de 2).
-- Criadas na aprovação. A soma das tranches é sempre igual a valor_total.
create table if not exists public.destaque_cobrancas (
  id             uuid primary key default gen_random_uuid(),
  destaque_id    uuid not null references public.destaques_bora(id) on delete cascade,
  restaurant_id  text not null,
  semana_inicio  date not null,
  dias           integer not null check (dias between 1 and 7),
  valor          numeric(10,2) not null check (valor >= 0),
  estado         text not null default 'a_cobrar' check (estado in ('a_cobrar', 'anulada')),
  -- Rasto: o acerto semanal em que a tranche entrou (escrito pela PROPOSTA do acerto).
  -- Cobrada = este acerto está 'paid'/'received'. Vazio = ainda não entrou em nenhum acerto.
  settlement_id  uuid,
  criada_em      timestamptz not null default now(),
  unique (destaque_id, semana_inicio)
);
alter table public.destaque_cobrancas add column if not exists settlement_id uuid;
create index if not exists destaque_cobrancas_loja_idx
  on public.destaque_cobrancas (restaurant_id, semana_inicio) where estado = 'a_cobrar';

-- Métricas: uma vista e um clique por cliente, por destaque, por dia (não se enche com scroll).
create table if not exists public.destaque_eventos (
  id           bigserial primary key,
  destaque_id  uuid not null references public.destaques_bora(id) on delete cascade,
  tipo         text not null check (tipo in ('vista', 'clique')),
  user_id      uuid not null,
  dia          date not null default ((now() at time zone 'Europe/Lisbon')::date),
  quando       timestamptz not null default now(),
  unique (destaque_id, tipo, user_id, dia)
);

alter table public.destaques_bora     enable row level security;
alter table public.destaque_cobrancas enable row level security;
alter table public.destaque_eventos   enable row level security;
revoke all on public.destaques_bora, public.destaque_cobrancas, public.destaque_eventos from public, anon, authenticated;
revoke all on sequence public.destaque_eventos_id_seq from public, anon, authenticated;

-- ── 3. Ajudantes (internos)
create or replace function public._destaque_def(p_key text, p_recurso numeric)
returns numeric language sql stable security definer set search_path = public as $$
  select coalesce((select case when jsonb_typeof(value) = 'number' then (value #>> '{}')::numeric
                               when jsonb_typeof(value) = 'string' and (value #>> '{}') ~ '^[0-9]+(\.[0-9]+)?$'
                                 then (value #>> '{}')::numeric end
                     from public.platform_settings where key = p_key), p_recurso);
$$;

create or replace function public._destaque_ligado()
returns boolean language sql stable security definer set search_path = public as $$
  select coalesce((select value #>> '{}' from public.platform_settings
                    where key = 'feature_destaque_bora') = 'true', false);
$$;

create or replace function public._destaque_hoje()
returns date language sql stable as $$ select (now() at time zone 'Europe/Lisbon')::date $$;

-- Preço por semana do lugar, lido das definições.
create or replace function public._destaque_preco_semana(p_lugar text)
returns numeric language sql stable security definer set search_path = public as $$
  select case p_lugar
    when 'inicio'    then public._destaque_def('destaque_preco_semana_inicio', 7)
    when 'pesquisa'  then public._destaque_def('destaque_preco_semana_pesquisa', 5)
    else                  public._destaque_def('destaque_preco_semana_categoria', 5)
  end;
$$;

-- A foto é uma das fotos reais que a loja já tem?
create or replace function public._destaque_foto_da_loja(p_restaurant_id text, p_foto text)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from public.restaurants r
     where r.id = p_restaurant_id
       and p_foto is not null and length(trim(p_foto)) > 0
       and (p_foto in (coalesce(r.photo_url, ''), coalesce(r.cover_url, ''), coalesce(r.hero_image_url, ''))
            or exists (select 1 from jsonb_array_elements(coalesce(r.gallery_urls, '[]'::jsonb)) g
                        where (case when jsonb_typeof(g) = 'string' then g #>> '{}' else g ->> 'url' end) = p_foto))
  );
$$;

-- Quantos destaques APROVADOS ocupam o lugar no dia mais cheio do intervalo.
create or replace function public._destaque_ocupacao(p_lugar text, p_categoria text, p_inicio date, p_fim date, p_ignorar uuid default null)
returns integer language sql stable security definer set search_path = public as $$
  select coalesce(max(n), 0)::int from (
    select (select count(*) from public.destaques_bora d
             where d.estado = 'aprovado' and d.lugar = p_lugar
               and coalesce(d.categoria, '') = coalesce(p_categoria, '')
               and dia between d.inicio and d.fim
               and (p_ignorar is null or d.id <> p_ignorar)) as n
      from generate_series(p_inicio, p_fim, interval '1 day') g(dia_ts),
           lateral (select g.dia_ts::date as dia) x
  ) t;
$$;

-- Tranche já cobrada = entrou num acerto semanal que está pago/recebido.
create or replace function public._destaque_tranche_cobrada(p_settlement_id uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select p_settlement_id is not null and exists (
    select 1 from public.partner_weekly_settlements s
     where s.id = p_settlement_id and s.status in ('paid', 'received'));
$$;

create or replace function public._destaque_e_da_loja(p_restaurant_id text)
returns boolean language sql stable security definer set search_path = public as $$
  select auth.uid() is not null and exists (
    select 1 from public.restaurants r
     where r.id = p_restaurant_id and (r.user_id = auth.uid() or r.user_ = auth.uid()));
$$;

-- Métricas de um destaque: vistas, cliques, pedidos vindos (cliente tocou e pediu
-- na loja até N horas depois; pedidos cancelados/recusados não contam). Só LÊ orders.
create or replace function public._destaque_metricas(p_id uuid)
returns jsonb language sql stable security definer set search_path = public as $$
  with d as (select * from public.destaques_bora where id = p_id),
  janela as (select make_interval(hours => public._destaque_def('destaque_janela_pedido_horas', 24)::int) as h)
  select jsonb_build_object(
    'vistas',  (select count(*) from public.destaque_eventos e where e.destaque_id = p_id and e.tipo = 'vista'),
    'cliques', (select count(*) from public.destaque_eventos e where e.destaque_id = p_id and e.tipo = 'clique'),
    'pedidos', (select count(distinct o.id)
                  from d, janela, public.destaque_eventos e
                  join public.orders o on o.user_id = e.user_id
                 where e.destaque_id = p_id and e.tipo = 'clique'
                   and o.restaurant_id = d.restaurant_id
                   and o.created_at >= e.quando and o.created_at <= e.quando + janela.h
                   and coalesce(o.status, '') not in ('cancelled', 'rejected'))
  );
$$;

revoke all on function public._destaque_def(text, numeric), public._destaque_ligado(), public._destaque_hoje(),
  public._destaque_preco_semana(text), public._destaque_foto_da_loja(text, text),
  public._destaque_ocupacao(text, text, date, date, uuid), public._destaque_e_da_loja(text),
  public._destaque_metricas(uuid), public._destaque_tranche_cobrada(uuid) from public, anon, authenticated;

-- ── 4. Para o parceiro
-- Preços e regras (o ecrã de compra mostra-os; o valor final é sempre o do servidor).
create or replace function public.destaque_precos()
returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'sem_sessao' using errcode = '42501'; end if;
  return jsonb_build_object(
    'ligado', public._destaque_ligado(),
    'preco_semana_categoria', public._destaque_preco_semana('categoria'),
    'preco_semana_pesquisa',  public._destaque_preco_semana('pesquisa'),
    'preco_semana_inicio',    public._destaque_preco_semana('inicio'),
    'max_por_lugar',          public._destaque_def('destaque_max_por_lugar', 3)::int,
    'dias', jsonb_build_array(7, 14, 30),
    'categorias', jsonb_build_array('restaurantes', 'supermercados', 'farmacia', 'lojas'));
end $$;

-- p_valor_esperado: o total que o ecrã mostrou ao parceiro. Se o preço mudou entretanto,
-- recusa 'preco_mudou' (o parceiro nunca fica preso a um valor que não viu).
create or replace function public.destaque_pedir(
  p_restaurant_id text, p_lugar text, p_categoria text, p_dias integer,
  p_inicio date, p_foto_url text, p_titulo text default null, p_valor_esperado numeric default null)
returns jsonb language plpgsql volatile security definer set search_path = public as $$
declare
  v_preco numeric; v_total numeric; v_fim date; v_id uuid; v_cat text; v_max int; v_ocup int;
begin
  if not public._destaque_ligado() then raise exception 'destaque_desligado' using errcode = 'P0001'; end if;
  if not public._destaque_e_da_loja(p_restaurant_id) and not public._is_admin() then
    raise exception 'forbidden' using errcode = '42501';
  end if;
  if p_lugar not in ('categoria', 'inicio', 'pesquisa') then raise exception 'lugar_invalido'; end if;
  v_cat := case when p_lugar = 'categoria' then p_categoria else null end;
  if p_lugar = 'categoria' and (v_cat is null or v_cat not in ('restaurantes', 'supermercados', 'farmacia', 'lojas')) then
    raise exception 'categoria_invalida';
  end if;
  if p_dias not in (7, 14, 30) then raise exception 'dias_invalidos'; end if;
  if p_inicio is null or p_inicio < public._destaque_hoje() or p_inicio > public._destaque_hoje() + 60 then
    raise exception 'inicio_invalido';
  end if;
  if not public._destaque_foto_da_loja(p_restaurant_id, p_foto_url) then raise exception 'foto_nao_e_da_loja'; end if;
  if p_titulo is not null and length(p_titulo) > 60 then raise exception 'titulo_longo'; end if;
  v_fim := p_inicio + p_dias - 1;
  -- Trinco por loja: dois pedidos ao mesmo tempo (dois aparelhos, ou nova tentativa depois de um
  -- timeout) ficam em fila; o 2.º já vê o 1.º e recusa 'ja_tem_destaque_nestas_datas'.
  perform pg_advisory_xact_lock(hashtext('destaque_loja:' || p_restaurant_id));
  if exists (select 1 from public.destaques_bora d
              where d.restaurant_id = p_restaurant_id and d.lugar = p_lugar
                and coalesce(d.categoria, '') = coalesce(v_cat, '')
                and d.estado in ('pendente', 'aprovado')
                and d.inicio <= v_fim and d.fim >= p_inicio) then
    raise exception 'ja_tem_destaque_nestas_datas';
  end if;
  v_max := public._destaque_def('destaque_max_por_lugar', 3)::int;
  v_ocup := public._destaque_ocupacao(p_lugar, v_cat, p_inicio, v_fim);
  if v_ocup >= v_max then raise exception 'lugar_cheio'; end if;

  v_preco := round(public._destaque_preco_semana(p_lugar), 2);
  v_total := round(v_preco * p_dias / 7.0, 2);
  if p_valor_esperado is not null and round(p_valor_esperado, 2) <> v_total then
    raise exception 'preco_mudou';
  end if;
  insert into public.destaques_bora (restaurant_id, lugar, categoria, dias, inicio, fim, foto_url, titulo,
                                     preco_semana, valor_total, pedido_por)
  values (p_restaurant_id, p_lugar, v_cat, p_dias, p_inicio, v_fim, trim(p_foto_url), nullif(trim(p_titulo), ''),
          v_preco, v_total, auth.uid())
  returning id into v_id;
  return jsonb_build_object('id', v_id, 'estado', 'pendente', 'preco_semana', v_preco,
                            'valor_total', v_total, 'inicio', p_inicio, 'fim', v_fim);
end $$;

create or replace function public.destaque_cancelar(p_id uuid)
returns boolean language plpgsql volatile security definer set search_path = public as $$
declare v_loja text;
begin
  select restaurant_id into v_loja from public.destaques_bora where id = p_id and estado = 'pendente' for update;
  if v_loja is null then raise exception 'so_pendentes'; end if;
  if not public._destaque_e_da_loja(v_loja) and not public._is_admin() then
    raise exception 'forbidden' using errcode = '42501';
  end if;
  update public.destaques_bora set estado = 'cancelado', decidido_por = auth.uid(), decidido_em = now() where id = p_id;
  return true;
end $$;

-- Os destaques da loja, com as métricas e o que fica a dever.
create or replace function public.destaque_meus(p_restaurant_id text)
returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  if not public._destaque_e_da_loja(p_restaurant_id) and not public._is_admin() then
    raise exception 'forbidden' using errcode = '42501';
  end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', d.id, 'lugar', d.lugar, 'categoria', d.categoria, 'dias', d.dias,
      'inicio', d.inicio, 'fim', d.fim, 'foto_url', d.foto_url, 'titulo', d.titulo,
      'preco_semana', d.preco_semana, 'valor_total', d.valor_total, 'estado', d.estado,
      'motivo', d.motivo, 'pedido_em', d.pedido_em,
      'a_correr', d.estado = 'aprovado' and public._destaque_hoje() between d.inicio and d.fim,
      'metricas', public._destaque_metricas(d.id)) order by d.pedido_em desc)
      from public.destaques_bora d where d.restaurant_id = p_restaurant_id), '[]'::jsonb);
end $$;

-- ── 5. Para o cliente
-- Destaques a correr hoje num lugar. Desligado: lista vazia.
create or replace function public.destaques_ativos(p_lugar text, p_categoria text default null)
returns table (id uuid, restaurant_id text, nome text, foto_url text, titulo text)
language sql stable security definer set search_path = public as $$
  select d.id, d.restaurant_id, r.name, d.foto_url, d.titulo
    from public.destaques_bora d
    join public.restaurants r on r.id = d.restaurant_id
   where public._destaque_ligado()
     and d.estado = 'aprovado'
     and public._destaque_hoje() between d.inicio and d.fim
     and d.lugar = p_lugar
     and coalesce(d.categoria, '') = coalesce(case when p_lugar = 'categoria' then p_categoria end, '')
     and coalesce(r.is_active_admin, true)
     and coalesce(r.approval_status, 'approved') = 'approved'
   order by d.inicio, d.pedido_em
   limit greatest(public._destaque_def('destaque_max_por_lugar', 3)::int, 0);
$$;

-- Vista ou clique (um por cliente, por destaque, por dia). Nunca lança para a app.
create or replace function public.destaque_registar(p_id uuid, p_tipo text)
returns boolean language plpgsql volatile security definer set search_path = public as $$
begin
  if auth.uid() is null or p_tipo not in ('vista', 'clique') or not public._destaque_ligado() then return false; end if;
  if not exists (select 1 from public.destaques_bora d where d.id = p_id and d.estado = 'aprovado'
                   and public._destaque_hoje() between d.inicio and d.fim) then return false; end if;
  insert into public.destaque_eventos (destaque_id, tipo, user_id) values (p_id, p_tipo, auth.uid())
  on conflict (destaque_id, tipo, user_id, dia) do nothing;
  return true;
end $$;

-- ── 6. Para o admin
create or replace function public.admin_destaques_lista(p_estado text default null)
returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  if not public._is_admin() then raise exception 'forbidden' using errcode = '42501'; end if;
  return jsonb_build_object(
    'ligado', public._destaque_ligado(),
    'cobrar_no_acerto', coalesce((select value #>> '{}' from public.platform_settings where key = 'destaque_cobrar_no_acerto') = 'true', false),
    'precos', jsonb_build_object(
      'categoria', public._destaque_preco_semana('categoria'),
      'pesquisa',  public._destaque_preco_semana('pesquisa'),
      'inicio',    public._destaque_preco_semana('inicio'),
      'max_por_lugar', public._destaque_def('destaque_max_por_lugar', 3)::int),
    'destaques', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', d.id, 'restaurant_id', d.restaurant_id, 'loja', r.name, 'lugar', d.lugar, 'categoria', d.categoria,
        'dias', d.dias, 'inicio', d.inicio, 'fim', d.fim, 'foto_url', d.foto_url, 'titulo', d.titulo,
        'preco_semana', d.preco_semana, 'valor_total', d.valor_total, 'estado', d.estado, 'motivo', d.motivo,
        'pedido_em', d.pedido_em, 'decidido_em', d.decidido_em,
        'foto_da_loja', public._destaque_foto_da_loja(d.restaurant_id, d.foto_url),
        'a_cobrar', (select coalesce(sum(c.valor), 0) from public.destaque_cobrancas c
                      where c.destaque_id = d.id and c.estado = 'a_cobrar'
                        and not public._destaque_tranche_cobrada(c.settlement_id)),
        'cobrado',  (select coalesce(sum(c.valor), 0) from public.destaque_cobrancas c
                      where c.destaque_id = d.id and c.estado = 'a_cobrar'
                        and public._destaque_tranche_cobrada(c.settlement_id)),
        'metricas', public._destaque_metricas(d.id)) order by d.pedido_em desc)
        from public.destaques_bora d join public.restaurants r on r.id = d.restaurant_id
       where p_estado is null or d.estado = p_estado), '[]'::jsonb));
end $$;

-- aprovar | recusar | suspender. Aprovar cria as tranches a cobrar (uma por 7 dias), a contar da
-- data em que fica no ar: nunca de antes da aprovação (recusa 'pedido_expirado' se já acabou).
-- Suspender tira-o do ar já e anula as tranches das semanas que ainda não começaram.
create or replace function public.admin_destaque_decidir(p_id uuid, p_decisao text, p_motivo text default null)
returns jsonb language plpgsql volatile security definer set search_path = public as $$
declare
  d public.destaques_bora%rowtype; v_max int; v_ocup int; v_k int; v_dias int; v_ini date;
  v_soma numeric := 0; v_valor numeric; v_tranches int;
begin
  if not public._is_admin() then raise exception 'forbidden' using errcode = '42501'; end if;
  select * into d from public.destaques_bora where id = p_id for update;
  if not found then raise exception 'nao_existe'; end if;

  if p_decisao = 'aprovar' then
    if d.estado <> 'pendente' then raise exception 'so_pendentes'; end if;
    if not public._destaque_foto_da_loja(d.restaurant_id, d.foto_url) then raise exception 'foto_nao_e_da_loja'; end if;
    -- Datas: um pedido que já acabou não se aprova (nunca esteve no ar; a semana pode até já estar
    -- fechada no acerto). Um pedido cujo início já passou começa HOJE, com os mesmos dias e o mesmo
    -- valor: a loja paga só o que fica no ar e a 1.ª tranche cai numa semana ainda por fechar.
    if d.fim < public._destaque_hoje() then raise exception 'pedido_expirado'; end if;
    perform pg_advisory_xact_lock(hashtext('destaque_loja:' || d.restaurant_id));
    if d.inicio < public._destaque_hoje() then
      d.inicio := public._destaque_hoje();
      d.fim := d.inicio + d.dias - 1;
      if exists (select 1 from public.destaques_bora o
                  where o.id <> d.id and o.restaurant_id = d.restaurant_id and o.lugar = d.lugar
                    and coalesce(o.categoria, '') = coalesce(d.categoria, '')
                    and o.estado in ('pendente', 'aprovado')
                    and o.inicio <= d.fim and o.fim >= d.inicio) then
        raise exception 'ja_tem_destaque_nestas_datas';
      end if;
    end if;
    -- Nunca dois destaques APROVADOS da mesma loja no mesmo lugar e datas (cobrança em dobro).
    if exists (select 1 from public.destaques_bora o
                where o.id <> d.id and o.restaurant_id = d.restaurant_id and o.lugar = d.lugar
                  and coalesce(o.categoria, '') = coalesce(d.categoria, '')
                  and o.estado = 'aprovado'
                  and o.inicio <= d.fim and o.fim >= d.inicio) then
      raise exception 'ja_tem_destaque_nestas_datas';
    end if;
    perform pg_advisory_xact_lock(hashtext('destaque:' || d.lugar || ':' || coalesce(d.categoria, '')));
    v_max := public._destaque_def('destaque_max_por_lugar', 3)::int;
    v_ocup := public._destaque_ocupacao(d.lugar, d.categoria, d.inicio, d.fim, d.id);
    if v_ocup >= v_max then raise exception 'lugar_cheio'; end if;
    update public.destaques_bora set estado = 'aprovado', motivo = nullif(trim(p_motivo), ''),
           inicio = d.inicio, fim = d.fim,
           decidido_por = auth.uid(), decidido_em = now() where id = p_id;
    v_tranches := ceil(d.dias / 7.0)::int;
    for v_k in 0 .. v_tranches - 1 loop
      v_ini := d.inicio + v_k * 7;
      v_dias := least(7, d.dias - v_k * 7);
      if v_k = v_tranches - 1 then
        v_valor := d.valor_total - v_soma;            -- a última fecha a conta ao cêntimo
      else
        v_valor := round(d.preco_semana * v_dias / 7.0, 2);
      end if;
      v_soma := v_soma + v_valor;
      insert into public.destaque_cobrancas (destaque_id, restaurant_id, semana_inicio, dias, valor)
      values (d.id, d.restaurant_id, v_ini, v_dias, v_valor)
      on conflict (destaque_id, semana_inicio) do nothing;
    end loop;
  elsif p_decisao = 'recusar' then
    if d.estado <> 'pendente' then raise exception 'so_pendentes'; end if;
    if coalesce(trim(p_motivo), '') = '' then raise exception 'motivo_obrigatorio'; end if;
    update public.destaques_bora set estado = 'recusado', motivo = trim(p_motivo),
           decidido_por = auth.uid(), decidido_em = now() where id = p_id;
  elsif p_decisao = 'suspender' then
    if d.estado <> 'aprovado' then raise exception 'so_aprovados'; end if;
    if coalesce(trim(p_motivo), '') = '' then raise exception 'motivo_obrigatorio'; end if;
    update public.destaques_bora set estado = 'suspenso', motivo = trim(p_motivo),
           decidido_por = auth.uid(), decidido_em = now() where id = p_id;
    update public.destaque_cobrancas set estado = 'anulada'
     where destaque_id = p_id and estado = 'a_cobrar' and semana_inicio > public._destaque_hoje();
  else
    raise exception 'decisao_invalida';
  end if;

  insert into public.admin_audit_log (admin_id, action, entity_type, entity_id, entity_id_text, details)
  values (auth.uid(), 'destaque_' || p_decisao, 'destaques_bora', d.id, d.id::text,
          jsonb_build_object('restaurant_id', d.restaurant_id, 'lugar', d.lugar, 'categoria', d.categoria,
                             'dias', d.dias, 'valor_total', d.valor_total, 'inicio', d.inicio, 'fim', d.fim,
                             'motivo', p_motivo));
  return jsonb_build_object('id', d.id, 'estado',
    case p_decisao when 'aprovar' then 'aprovado' when 'recusar' then 'recusado' else 'suspenso' end);
end $$;

-- Preços e máximo pelo painel (com auditoria). Mudar o preço não mexe nos destaques já pedidos.
create or replace function public.admin_destaque_precos_gravar(
  p_categoria numeric, p_pesquisa numeric, p_inicio numeric, p_max integer, p_motivo text)
returns boolean language plpgsql volatile security definer set search_path = public as $$
declare v_antes jsonb;
begin
  if not public._is_admin() then raise exception 'forbidden' using errcode = '42501'; end if;
  if coalesce(trim(p_motivo), '') = '' then raise exception 'motivo_obrigatorio'; end if;
  if p_categoria < 0 or p_pesquisa < 0 or p_inicio < 0 or p_categoria > 500 or p_pesquisa > 500 or p_inicio > 500 then
    raise exception 'preco_invalido';
  end if;
  if p_max < 1 or p_max > 10 then raise exception 'maximo_invalido'; end if;
  select jsonb_object_agg(key, value) into v_antes from public.platform_settings
   where key in ('destaque_preco_semana_categoria', 'destaque_preco_semana_pesquisa',
                 'destaque_preco_semana_inicio', 'destaque_max_por_lugar');
  update public.platform_settings set value = to_jsonb(round(p_categoria, 2)), updated_at = now(), updated_by = auth.uid()
   where key = 'destaque_preco_semana_categoria';
  update public.platform_settings set value = to_jsonb(round(p_pesquisa, 2)), updated_at = now(), updated_by = auth.uid()
   where key = 'destaque_preco_semana_pesquisa';
  update public.platform_settings set value = to_jsonb(round(p_inicio, 2)), updated_at = now(), updated_by = auth.uid()
   where key = 'destaque_preco_semana_inicio';
  update public.platform_settings set value = to_jsonb(p_max), updated_at = now(), updated_by = auth.uid()
   where key = 'destaque_max_por_lugar';
  insert into public.admin_audit_log (admin_id, action, entity_type, entity_id_text, details)
  values (auth.uid(), 'destaque_precos', 'platform_settings', 'destaque_bora',
          jsonb_build_object('antes', v_antes, 'motivo', p_motivo,
                             'depois', jsonb_build_object('categoria', p_categoria, 'pesquisa', p_pesquisa,
                                                          'inicio', p_inicio, 'max', p_max)));
  return true;
end $$;

-- ── 7. Permissões: fechadas a anon, abertas a quem tem sessão (cada uma confere quem é).
revoke all on function public.destaque_precos(), public.destaque_pedir(text, text, text, integer, date, text, text, numeric),
  public.destaque_cancelar(uuid), public.destaque_meus(text), public.destaques_ativos(text, text),
  public.destaque_registar(uuid, text), public.admin_destaques_lista(text),
  public.admin_destaque_decidir(uuid, text, text),
  public.admin_destaque_precos_gravar(numeric, numeric, numeric, integer, text) from public, anon;
grant execute on function public.destaque_precos(), public.destaque_pedir(text, text, text, integer, date, text, text, numeric),
  public.destaque_cancelar(uuid), public.destaque_meus(text), public.destaques_ativos(text, text),
  public.destaque_registar(uuid, text), public.admin_destaques_lista(text),
  public.admin_destaque_decidir(uuid, text, text),
  public.admin_destaque_precos_gravar(numeric, numeric, numeric, integer, text) to authenticated;
