-- Missão loja-semanal-terca-2026-12-13 (pedido do Danilo, 13/12/2026; texto em
-- claude_ai_memoria 'prompt-loja-semanal-terca-2026-12-13', md5 4e05afa8306f43c6d941f2c05524f815).
-- Parte 1: configuração da entrega semanal por loja, stock da entrega rápida, opções com texto,
-- marcação do cliente (terça + janela ou rápida) e o que a app pergunta ao servidor.
-- Valores de dinheiro = os do texto da missão (autorização do Danilo para esta missão):
-- entrega 2,50 €, serviço 0,99 €, rápida 6,00 €, rota 1=3 € 2=4 € 3=6 € 4=8 € +2 € por cada a mais.
-- Aplicada pela Claude.ai por MCP a 13/12 19:42 (versão 20261213194244), sem os "drop policy if exists".
-- O adendo 1 (sem stock na rápida, ganho 4,50 €, acerto normal) entra na parte 2.
-- Backup das funções que as partes 2 e 3 substituem: public.bkp_fn_loja_semanal_20261213.

-- 1) Configuração por loja ----------------------------------------------------------------------
create table if not exists public.loja_entrega_semanal (
  restaurant_id          text primary key references public.restaurants(id),
  ligado                 boolean not null default false,
  dia_semana             smallint not null default 2 check (dia_semana between 1 and 7), -- ISO: 1=seg … 7=dom
  janelas                jsonb not null default '[
     {"id":"manha","nome":"Manhã","inicio":"09:00","fim":"13:00"},
     {"id":"tarde","nome":"Tarde","inicio":"14:00","fim":"18:00"},
     {"id":"noite","nome":"Noite","inicio":"19:00","fim":"22:00"}]'::jsonb,
  corte_dia              smallint not null default 7 check (corte_dia between 1 and 7),
  corte_hora             time not null default '23:59',
  taxa_entrega_cents     integer not null default 250 check (taxa_entrega_cents >= 0),
  taxa_servico_cents     integer not null default 99 check (taxa_servico_cents >= 0),
  entrega_rapida_ligada  boolean not null default false,
  taxa_rapida_cents      integer not null default 600 check (taxa_rapida_cents >= 0),
  rota_tabela            jsonb not null default '{"1":300,"2":400,"3":600,"4":800,"extra":200}'::jsonb,
  rota_minimo_estafeta   integer not null default 3 check (rota_minimo_estafeta >= 1),
  rota_antecedencia_min  integer not null default 60 check (rota_antecedencia_min between 10 and 720),
  danilo_user_id         uuid not null default '4f61dd31-5e9e-4a7c-a557-7d53d2ceded7',
  avisar_parceiro        boolean not null default false,
  loja_da_bora           boolean not null default false,
  acerto_ligado          boolean not null default false,
  acerto_ok_contabilista boolean not null default false,
  atualizado_em          timestamptz not null default now(),
  atualizado_por         text
);
alter table public.loja_entrega_semanal enable row level security;
create policy loja_entrega_semanal_admin_ler on public.loja_entrega_semanal
  for select to authenticated using (public.is_admin());
comment on table public.loja_entrega_semanal is
  'Entrega semanal por loja (missão loja-semanal-terca-2026-12-13). Escrita só pelas RPCs admin_entrega_semanal_*.';

insert into public.loja_entrega_semanal
  (restaurant_id, ligado, entrega_rapida_ligada, avisar_parceiro, loja_da_bora, atualizado_por)
values ('guarda-fc-loja', true, true, true, false, 'missao loja-semanal-terca-2026-12-13'),
       ('ovos-frescos-guarda', true, false, false, true, 'missao loja-semanal-terca-2026-12-13')
on conflict (restaurant_id) do nothing;

-- 2) Stock para entrega rápida (por produto) ------------------------------------------------------
alter table public.products add column if not exists stock_entrega_rapida integer not null default 0;
comment on column public.products.stock_entrega_rapida is
  'Unidades prontas para a entrega rápida (até 1 hora) das lojas semanais. 0 = a opção rápida não aparece.';

-- 3) Opções com texto (nome/número da camisola) ----------------------------------------------------
alter table public.product_option_groups add column if not exists input_tipo text
  check (input_tipo is null or input_tipo in ('texto','numero'));
alter table public.product_option_groups add column if not exists input_max_len integer;
alter table public.product_option_groups add column if not exists input_min integer;
alter table public.product_option_groups add column if not exists input_max integer;
comment on column public.product_option_groups.input_tipo is
  'Quando preenchido, escolher o item do grupo pede um texto ao cliente (texto até input_max_len letras, ou número entre input_min e input_max). Vai em selected_options[].texto.';

-- 4) Marcação do cliente antes de criar o pedido ---------------------------------------------------
create table if not exists public.pedido_entrega_semanal_pendente (
  id             uuid primary key default gen_random_uuid(),
  user_id        uuid not null,
  restaurant_id  text not null,
  modo           text not null check (modo in ('terca','rapida')),
  data_entrega   date,
  janela_id      text,
  inicio         timestamptz,
  fim            timestamptz,
  criado_em      timestamptz not null default now(),
  expira_em      timestamptz not null default now() + interval '45 minutes',
  substituida_em timestamptz,
  usado_em       timestamptz,
  order_id       text
);
create index if not exists pedido_entrega_semanal_pendente_user_idx
  on public.pedido_entrega_semanal_pendente (user_id, restaurant_id, criado_em desc);
alter table public.pedido_entrega_semanal_pendente enable row level security;
create policy pesp_proprio on public.pedido_entrega_semanal_pendente
  for select to authenticated using (user_id = auth.uid() or public.is_admin());

-- 5) Rotas e pedidos semanais -----------------------------------------------------------------------
create table if not exists public.entrega_semanal_rotas (
  id               uuid primary key default gen_random_uuid(),
  restaurant_id    text not null,
  data_entrega     date not null,
  janela_id        text not null,
  teste            boolean not null default false,
  n_pedidos        integer not null default 0,
  ganho_total_cents integer not null default 0,
  responsavel      text check (responsavel in ('danilo','estafeta')),
  estafeta_user_id uuid,
  estado           text not null default 'aberta'
                   check (estado in ('aberta','oferecida','atribuida','entregue','cancelada')),
  oferecida_em     timestamptz,
  oferta_expira_em timestamptz,
  atribuida_em     timestamptz,
  atribuida_por    text,
  entregue_em      timestamptz,
  criado_em        timestamptz not null default now(),
  unique (restaurant_id, data_entrega, janela_id, teste)
);
alter table public.entrega_semanal_rotas enable row level security;
create policy esr_admin_ler on public.entrega_semanal_rotas
  for select to authenticated using (public.is_admin() or estafeta_user_id = auth.uid());

create table if not exists public.pedido_entrega_semanal (
  order_id       text primary key,
  restaurant_id  text not null,
  user_id        uuid,
  modo           text not null check (modo in ('terca','rapida')),
  data_entrega   date,
  janela_id      text,
  janela_nome    text,
  inicio         timestamptz,
  fim            timestamptz,
  rota_id        uuid references public.entrega_semanal_rotas(id),
  teste          boolean not null default false,
  movido_do_dia  date,
  criado_em      timestamptz not null default now()
);
create index if not exists pedido_entrega_semanal_loja_idx
  on public.pedido_entrega_semanal (restaurant_id, data_entrega, janela_id);
alter table public.pedido_entrega_semanal enable row level security;
create policy pes_ler on public.pedido_entrega_semanal
  for select to authenticated using (public.is_admin() or user_id = auth.uid());

create table if not exists public.entrega_semanal_avisos (
  chave      text primary key,
  enviado_em timestamptz not null default now(),
  detalhe    jsonb
);
alter table public.entrega_semanal_avisos enable row level security;
create policy esa_admin on public.entrega_semanal_avisos
  for select to authenticated using (public.is_admin());

-- 6) Funções de apoio ------------------------------------------------------------------------------
create or replace function public._e_loja_semanal(p_rid text)
returns boolean language sql stable security definer set search_path to 'public' as $$
  select exists (select 1 from public.loja_entrega_semanal c where c.restaurant_id = p_rid and c.ligado);
$$;

-- Início/fim de uma janela num dia (hora de Lisboa) como timestamptz.
create or replace function public._es_ts(p_data date, p_hora text)
returns timestamptz language sql immutable set search_path to 'public' as $$
  select ((p_data + p_hora::time)::timestamp at time zone 'Europe/Lisbon');
$$;

-- Corte de uma data de entrega: o último corte_dia (às corte_hora) antes dessa data.
create or replace function public._es_corte(p_rid text, p_data date)
returns timestamptz language sql stable security definer set search_path to 'public' as $$
  select ((p_data - (case when ((extract(isodow from p_data)::int - c.corte_dia + 7) % 7) = 0 then 7
                          else ((extract(isodow from p_data)::int - c.corte_dia + 7) % 7) end))
          + c.corte_hora)::timestamp at time zone 'Europe/Lisbon'
    from public.loja_entrega_semanal c where c.restaurant_id = p_rid;
$$;

-- Próximas datas de entrega ainda abertas (antes do corte), por ordem.
create or replace function public._es_datas(p_rid text, p_agora timestamptz default now(), p_n integer default 2)
returns table(data_entrega date, corte timestamptz)
language plpgsql stable security definer set search_path to 'public' as $$
declare
  c record; d date; v_corte timestamptz; v_n int := 0;
begin
  select * into c from public.loja_entrega_semanal where restaurant_id = p_rid;
  if c.restaurant_id is null then return; end if;
  d := (p_agora at time zone 'Europe/Lisbon')::date;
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

create or replace function public._es_rotulo_data(p_data date)
returns text language sql immutable set search_path to 'public' as $$
  select (array['segunda-feira','terça-feira','quarta-feira','quinta-feira','sexta-feira','sábado','domingo'])
           [extract(isodow from p_data)::int]
         || ', ' || extract(day from p_data)::int || ' de '
         || (array['janeiro','fevereiro','março','abril','maio','junho','julho','agosto','setembro',
                   'outubro','novembro','dezembro'])[extract(month from p_data)::int];
$$;

create or replace function public._es_janela(p_rid text, p_janela text)
returns jsonb language sql stable security definer set search_path to 'public' as $$
  select j from public.loja_entrega_semanal c, jsonb_array_elements(c.janelas) j
   where c.restaurant_id = p_rid and j->>'id' = p_janela limit 1;
$$;

-- Ganho da rota em cêntimos pela tabela da loja (n pedidos).
create or replace function public._es_ganho_rota_cents(p_tabela jsonb, p_n integer)
returns integer language plpgsql immutable set search_path to 'public' as $$
declare v_max int; v_extra int;
begin
  if coalesce(p_n, 0) <= 0 then return 0; end if;
  if p_tabela ? p_n::text then return (p_tabela->>p_n::text)::int; end if;
  select max(k::int) into v_max from jsonb_object_keys(p_tabela) k where k ~ '^[0-9]+$';
  v_extra := coalesce((p_tabela->>'extra')::int, 0);
  if v_max is null then return v_extra * p_n; end if;
  if p_n < v_max then  -- buraco na tabela: usa o escalão de baixo mais próximo
    select (p_tabela->>max(k::int)::text)::int into v_max from jsonb_object_keys(p_tabela) k
     where k ~ '^[0-9]+$' and k::int <= p_n;
    return coalesce(v_max, 0);
  end if;
  return (p_tabela->>v_max::text)::int + (p_n - v_max) * v_extra;
end $$;

-- Modo da entrega usado no preço: 'rapida' ou 'terca' (por defeito).
create or replace function public._es_modo(p_rid text)
returns text language plpgsql stable security definer set search_path to 'public' as $$
declare v text;
begin
  v := nullif(current_setting('app.entrega_semanal_modo', true), '');
  if v is not null then return v; end if;
  if auth.uid() is not null then
    select p.modo into v from public.pedido_entrega_semanal_pendente p
     where p.user_id = auth.uid() and p.restaurant_id = p_rid
       and p.usado_em is null and p.substituida_em is null and p.expira_em > now()
     order by p.criado_em desc limit 1;
  end if;
  return coalesce(v, 'terca');
end $$;

-- 7) O que a app pergunta: datas, janelas, taxas e se a rápida está disponível ---------------------
create or replace function public.entrega_semanal_opcoes(p_restaurant_id text, p_product_ids text[] default null)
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
  elsif p_product_ids is not null and cardinality(p_product_ids) > 0 then
    v_rap := not exists (select 1 from unnest(p_product_ids) x(pid)
                          left join public.products p on p.id = x.pid
                          where coalesce(p.stock_entrega_rapida, 0) <= 0);
    if not v_rap then v_motivo := 'sem_stock'; end if;
  else
    v_rap := exists (select 1 from public.products p
                      where p.restaurant_id = p_restaurant_id and p.stock_entrega_rapida > 0);
    if not v_rap then v_motivo := 'sem_stock'; end if;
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

-- 8) O cliente escolhe a terça + janela (ou a rápida) antes de pagar --------------------------------
create or replace function public.client_preparar_entrega_semanal(
  p_restaurant_id text, p_modo text, p_data date default null, p_janela text default null)
returns jsonb language plpgsql volatile security definer set search_path to 'public' as $$
declare
  v_uid uuid := auth.uid(); c record; v_j jsonb; v_ini timestamptz; v_fim timestamptz; v_id uuid;
begin
  if v_uid is null then return jsonb_build_object('ok', false, 'error', 'sem_sessao'); end if;
  select * into c from public.loja_entrega_semanal where restaurant_id = p_restaurant_id and ligado;
  if c.restaurant_id is null then return jsonb_build_object('ok', false, 'error', 'loja_sem_entrega_semanal'); end if;
  if p_modo not in ('terca', 'rapida') then return jsonb_build_object('ok', false, 'error', 'modo_invalido'); end if;

  if p_modo = 'terca' then
    if p_data is null or not exists (select 1 from public._es_datas(p_restaurant_id, now(), 2) d
                                      where d.data_entrega = p_data) then
      return jsonb_build_object('ok', false, 'error', 'data_fora_do_prazo');
    end if;
    v_j := public._es_janela(p_restaurant_id, p_janela);
    if v_j is null then return jsonb_build_object('ok', false, 'error', 'janela_invalida'); end if;
    v_ini := public._es_ts(p_data, v_j->>'inicio');
    v_fim := public._es_ts(p_data, v_j->>'fim');
  elsif not c.entrega_rapida_ligada then
    return jsonb_build_object('ok', false, 'error', 'rapida_desligada');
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
    'taxa_entrega', round((case when p_modo = 'rapida' then c.taxa_rapida_cents else c.taxa_entrega_cents end) / 100.0, 2),
    'taxa_servico', round(c.taxa_servico_cents / 100.0, 2));
end $$;

revoke all on function public._e_loja_semanal(text) from public, anon;
revoke all on function public._es_ts(date, text) from public, anon;
revoke all on function public._es_corte(text, date) from public, anon;
revoke all on function public._es_datas(text, timestamptz, integer) from public, anon;
revoke all on function public._es_rotulo_data(date) from public, anon;
revoke all on function public._es_janela(text, text) from public, anon;
revoke all on function public._es_ganho_rota_cents(jsonb, integer) from public, anon;
revoke all on function public._es_modo(text) from public, anon;
revoke all on function public.entrega_semanal_opcoes(text, text[]) from public, anon;
revoke all on function public.client_preparar_entrega_semanal(text, text, date, text) from public, anon;
grant execute on function public._e_loja_semanal(text) to authenticated, service_role;
grant execute on function public._es_modo(text) to authenticated, service_role;
grant execute on function public.entrega_semanal_opcoes(text, text[]) to authenticated, service_role;
grant execute on function public.client_preparar_entrega_semanal(text, text, date, text) to authenticated;
