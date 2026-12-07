-- Aplicada em produção a 2026-12-06; ficheiro recuperado de supabase_migrations.schema_migrations pela missão fecho-tudo-2026-12-07
-- Origem: supabase/migrations/PROPOSTA_20261206_nota90_b20_equipa_lojas.sql (texto igual ao de produção).
-- PROPOSTA (06/12/2026) — missão nota-90-2026-12-05, bloco B20 "Equipa e várias lojas".
-- NÃO aplicada por este bloco: o orquestrador revê e aplica tal como está.
-- Pode correr mais de uma vez (idempotente) sem desfazer o que o admin gravar.
--
-- O QUE FAZ
--   1. Interruptor `feature_equipa_lojas` (nasce DESLIGADO aqui e na app) e
--      `equipa_max_membros` (máximo de pessoas na equipa de uma loja; 10).
--   2. Tabela `restaurant_members`: a equipa de cada loja. Uma linha por pessoa
--      convidada (pelo email), com três permissões:
--        pode_pedidos  -> aceitar e preparar pedidos;
--        pode_menu     -> mexer no menu (produtos);
--        pode_dinheiro -> ver vendas, ganhos e faturas.
--      Estado: convidado -> ativo (aceitou) -> retirado (o dono tirou ou saiu).
--      RLS ligada: o dono vê a equipa da loja; cada pessoa vê SÓ a sua linha;
--      o admin vê tudo. Ninguém escreve direto: só pelas funções abaixo.
--   3. Funções (todas fechadas a anon):
--        equipa_e_dono(loja)                    lê as DUAS colunas de dono
--                                               (restaurants.user_ e user_id).
--        equipa_pode(loja, permissao)           dono = tudo; membro ativo = o que tem.
--        equipa_convidar(loja, email, p, m, d)  só o dono (ou admin).
--        equipa_atualizar(membro, p, m, d)      só o dono (ou admin).
--        equipa_retirar(membro)                 o dono, o admin ou a própria pessoa.
--        equipa_aceitar(membro)                 só a pessoa do email convidado.
--        equipa_meus_convites()                 convites pendentes para o meu email.
--        equipa_minhas_lojas()                  lojas de que sou dono (pelas duas
--                                               colunas) + lojas onde sou membro ativo,
--                                               para o "trocar de loja" no topo.
--        equipa_resumo_dinheiro(loja, dias)     vendas entregues da loja; só com
--                                               permissão de dinheiro (o dono tem sempre).
--   4. Política ADICIONAL em products: o membro ativo com `pode_menu` pode
--      inserir e atualizar produtos da loja. As políticas de dono que já
--      existem (products_*_owner, products_*_own_restaurant) ficam iguais.
--
-- NÃO MEXE EM DINHEIRO: nenhum preço, taxa, comissão, token, carteira ou ledger.
-- `equipa_resumo_dinheiro` só LÊ orders (soma de subtotal entregue); não altera.
-- NÃO MEXE na RLS de orders (zona protegida): a permissão "aceitar pedidos" fica
-- gravada mas o funcionário ainda não vê os pedidos da loja pela RLS de orders.
-- Ver docs/propostas/nota-90-2026-12-05/b20/POR-DECIDIR.md.
--
-- SEM ESTA MIGRAÇÃO a app nova funciona na mesma: o interruptor fica no valor
-- de recurso (desligado), a linha "Equipa" e o "trocar de loja" não aparecem.
--
-- COMO SE REVERTE
--   drop policy if exists products_equipa_menu_insert on public.products;
--   drop policy if exists products_equipa_menu_update on public.products;
--   drop function if exists public.equipa_resumo_dinheiro(text, integer);
--   drop function if exists public.equipa_minhas_lojas();
--   drop function if exists public.equipa_meus_convites();
--   drop function if exists public.equipa_aceitar(uuid);
--   drop function if exists public.equipa_retirar(uuid);
--   drop function if exists public.equipa_atualizar(uuid, boolean, boolean, boolean);
--   drop function if exists public.equipa_convidar(text, text, boolean, boolean, boolean);
--   drop function if exists public.equipa_pode(text, text);
--   drop function if exists public.equipa_e_dono(text);
--   drop function if exists public._equipa_ligada();
--   drop table if exists public.restaurant_members;
--   delete from public.platform_settings where key in ('feature_equipa_lojas', 'equipa_max_membros');
--   -- (ou só desligar no painel: Parceiros > Equipa e várias lojas > "Equipa ligada")

-- ── 1. Interruptor e limite ─────────────────────────────────────────────────
insert into public.platform_settings (key, value, description, category) values
  ('feature_equipa_lojas', 'false'::jsonb,
   'Equipa e várias lojas: o dono convida funcionários com permissões (pedidos, menu, dinheiro) e quem tem várias lojas troca de loja no topo da app do parceiro. Desligado: a linha "Equipa" e o "trocar de loja" somem. Não muda nenhum valor cobrado ou pago.',
   'partners'),
  ('equipa_max_membros', '10'::jsonb,
   'Equipa e várias lojas: máximo de pessoas (convidadas ou ativas) na equipa de uma loja.',
   'partners')
on conflict (key) do nothing;

-- ── 2. Tabela ───────────────────────────────────────────────────────────────
create table if not exists public.restaurant_members (
  id             uuid primary key default gen_random_uuid(),
  restaurant_id  text not null references public.restaurants(id) on delete cascade,
  email          text not null check (email = lower(btrim(email)) and email like '%_@_%'),
  user_id        uuid,
  nome           text,
  pode_pedidos   boolean not null default true,
  pode_menu      boolean not null default false,
  pode_dinheiro  boolean not null default false,
  estado         text not null default 'convidado'
                 check (estado in ('convidado', 'ativo', 'retirado')),
  convidado_por  uuid,
  criado_em      timestamptz not null default now(),
  aceite_em      timestamptz,
  retirado_em    timestamptz,
  atualizado_em  timestamptz not null default now()
);
create unique index if not exists restaurant_members_loja_email_uq
  on public.restaurant_members (restaurant_id, email);
create index if not exists restaurant_members_user_idx
  on public.restaurant_members (user_id) where estado = 'ativo';

comment on table public.restaurant_members is
  'B20 (nota-90, 06/12/2026): equipa de cada loja. Escrita só pelas funções equipa_*; RLS: dono vê a loja, cada pessoa a sua linha, admin tudo.';

alter table public.restaurant_members enable row level security;
revoke all on public.restaurant_members from public, anon, authenticated;
grant select on public.restaurant_members to authenticated;
grant all on public.restaurant_members to service_role;

-- ── 3. Funções de apoio ─────────────────────────────────────────────────────
create or replace function public._equipa_ligada()
returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((select value = 'true'::jsonb or value = '"true"'::jsonb
                   from public.platform_settings where key = 'feature_equipa_lojas'), false)
$$;

-- O dono, pelas DUAS colunas (user_ e user_id): as lojas antigas só têm uma delas.
create or replace function public.equipa_e_dono(p_restaurant_id text)
returns boolean
language sql stable security definer set search_path = public as $$
  select auth.uid() is not null and exists (
    select 1 from public.restaurants r
    where r.id = p_restaurant_id
      and (r.user_ = auth.uid() or r.user_id = auth.uid()))
$$;

create or replace function public.equipa_pode(p_restaurant_id text, p_permissao text)
returns boolean
language sql stable security definer set search_path = public as $$
  select public.equipa_e_dono(p_restaurant_id)
      or (public._equipa_ligada() and exists (
            select 1 from public.restaurant_members m
            where m.restaurant_id = p_restaurant_id
              and m.user_id = auth.uid()
              and m.estado = 'ativo'
              and case p_permissao
                    when 'pedidos'  then m.pode_pedidos
                    when 'menu'     then m.pode_menu
                    when 'dinheiro' then m.pode_dinheiro
                    else false
                  end))
$$;

-- RLS da tabela (depois das funções, que a política usa).
do $pol$ begin
  if not exists (select 1 from pg_policies where schemaname = 'public'
                   and tablename = 'restaurant_members' and policyname = 'restaurant_members_ver') then
    create policy restaurant_members_ver on public.restaurant_members
      for select to authenticated
      using (
        user_id = auth.uid()
        or public.equipa_e_dono(restaurant_id)
        or public.is_admin()
      );
  end if;
end $pol$;

-- ── 4. Convidar / atualizar / retirar / aceitar ─────────────────────────────
create or replace function public.equipa_convidar(
  p_restaurant_id text, p_email text,
  p_pode_pedidos boolean default true, p_pode_menu boolean default false,
  p_pode_dinheiro boolean default false)
returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_email text := lower(btrim(coalesce(p_email, '')));
  v_max   integer;
  v_n     integer;
  v_id    uuid;
  v_dono_email text;
begin
  if not public._equipa_ligada() then
    return jsonb_build_object('ok', false, 'motivo', 'desligado');
  end if;
  if not (public.equipa_e_dono(p_restaurant_id) or public.is_admin()) then
    return jsonb_build_object('ok', false, 'motivo', 'sem_permissao');
  end if;
  if v_email !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then
    return jsonb_build_object('ok', false, 'motivo', 'email_invalido');
  end if;
  select lower(email) into v_dono_email from auth.users where id = auth.uid();
  if v_email = v_dono_email then
    return jsonb_build_object('ok', false, 'motivo', 'e_o_dono');
  end if;
  select coalesce((select (value #>> '{}')::integer from public.platform_settings
                   where key = 'equipa_max_membros'), 10) into v_max;
  select count(*) into v_n from public.restaurant_members
   where restaurant_id = p_restaurant_id and estado <> 'retirado' and email <> v_email;
  if v_n >= v_max then
    return jsonb_build_object('ok', false, 'motivo', 'equipa_cheia', 'maximo', v_max);
  end if;

  insert into public.restaurant_members as m
    (restaurant_id, email, pode_pedidos, pode_menu, pode_dinheiro, estado, convidado_por)
  values (p_restaurant_id, v_email, coalesce(p_pode_pedidos, true),
          coalesce(p_pode_menu, false), coalesce(p_pode_dinheiro, false),
          'convidado', auth.uid())
  on conflict (restaurant_id, email) do update
    set pode_pedidos  = excluded.pode_pedidos,
        pode_menu     = excluded.pode_menu,
        pode_dinheiro = excluded.pode_dinheiro,
        -- Quem já estava ativo continua ativo; quem foi retirado volta a convidado.
        estado        = case when m.estado = 'ativo' then 'ativo' else 'convidado' end,
        retirado_em   = null,
        convidado_por = excluded.convidado_por,
        atualizado_em = now()
  returning m.id into v_id;
  return jsonb_build_object('ok', true, 'id', v_id);
end $$;

create or replace function public.equipa_atualizar(
  p_membro_id uuid, p_pode_pedidos boolean, p_pode_menu boolean, p_pode_dinheiro boolean)
returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_loja text;
begin
  select restaurant_id into v_loja from public.restaurant_members where id = p_membro_id;
  if v_loja is null then
    return jsonb_build_object('ok', false, 'motivo', 'nao_existe');
  end if;
  if not (public.equipa_e_dono(v_loja) or public.is_admin()) then
    return jsonb_build_object('ok', false, 'motivo', 'sem_permissao');
  end if;
  update public.restaurant_members
     set pode_pedidos  = coalesce(p_pode_pedidos, pode_pedidos),
         pode_menu     = coalesce(p_pode_menu, pode_menu),
         pode_dinheiro = coalesce(p_pode_dinheiro, pode_dinheiro),
         atualizado_em = now()
   where id = p_membro_id;
  return jsonb_build_object('ok', true);
end $$;

create or replace function public.equipa_retirar(p_membro_id uuid)
returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_m public.restaurant_members%rowtype;
begin
  select * into v_m from public.restaurant_members where id = p_membro_id;
  if not found then
    return jsonb_build_object('ok', false, 'motivo', 'nao_existe');
  end if;
  -- Retirar funciona mesmo com o interruptor desligado (tirar acesso é sempre seguro).
  if not (public.equipa_e_dono(v_m.restaurant_id) or public.is_admin()
          or (v_m.user_id is not null and v_m.user_id = auth.uid())) then
    return jsonb_build_object('ok', false, 'motivo', 'sem_permissao');
  end if;
  update public.restaurant_members
     set estado = 'retirado', retirado_em = now(), atualizado_em = now()
   where id = p_membro_id;
  return jsonb_build_object('ok', true);
end $$;

create or replace function public.equipa_aceitar(p_membro_id uuid)
returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_m     public.restaurant_members%rowtype;
  v_email text;
begin
  if auth.uid() is null then
    return jsonb_build_object('ok', false, 'motivo', 'sem_sessao');
  end if;
  if not public._equipa_ligada() then
    return jsonb_build_object('ok', false, 'motivo', 'desligado');
  end if;
  select lower(email) into v_email from auth.users where id = auth.uid();
  select * into v_m from public.restaurant_members where id = p_membro_id;
  if not found or v_m.email <> coalesce(v_email, '') then
    -- Não diz se o convite existe a quem não é o convidado.
    return jsonb_build_object('ok', false, 'motivo', 'nao_existe');
  end if;
  if v_m.estado = 'retirado' then
    return jsonb_build_object('ok', false, 'motivo', 'retirado');
  end if;
  update public.restaurant_members
     set estado = 'ativo', user_id = auth.uid(),
         aceite_em = coalesce(aceite_em, now()), atualizado_em = now()
   where id = p_membro_id;
  return jsonb_build_object('ok', true, 'restaurant_id', v_m.restaurant_id);
end $$;

create or replace function public.equipa_meus_convites()
returns table (id uuid, restaurant_id text, loja_nome text,
               pode_pedidos boolean, pode_menu boolean, pode_dinheiro boolean,
               criado_em timestamptz)
language sql stable security definer set search_path = public as $$
  select m.id, m.restaurant_id, r.name, m.pode_pedidos, m.pode_menu, m.pode_dinheiro, m.criado_em
    from public.restaurant_members m
    join public.restaurants r on r.id = m.restaurant_id
   where public._equipa_ligada()
     and m.estado = 'convidado'
     and m.email = (select lower(u.email) from auth.users u where u.id = auth.uid())
   order by m.criado_em desc
$$;

-- As lojas que posso abrir: as minhas (pelas DUAS colunas de dono) e, com o
-- interruptor ligado, aquelas onde sou membro ativo.
create or replace function public.equipa_minhas_lojas()
returns table (restaurant_id text, loja_nome text, papel text,
               pode_pedidos boolean, pode_menu boolean, pode_dinheiro boolean)
language sql stable security definer set search_path = public as $$
  select r.id, r.name, 'dono'::text, true, true, true
    from public.restaurants r
   where auth.uid() is not null and (r.user_ = auth.uid() or r.user_id = auth.uid())
  union all
  select r.id, r.name, 'equipa'::text, m.pode_pedidos, m.pode_menu, m.pode_dinheiro
    from public.restaurant_members m
    join public.restaurants r on r.id = m.restaurant_id
   where public._equipa_ligada()
     and m.user_id = auth.uid() and m.estado = 'ativo'
     and not (coalesce(r.user_ = auth.uid(), false) or coalesce(r.user_id = auth.uid(), false))
   order by 3, 2
$$;

-- Só LÊ: vendas entregues da loja nos últimos N dias. Sem permissão de dinheiro
-- não devolve número nenhum.
create or replace function public.equipa_resumo_dinheiro(p_restaurant_id text, p_dias integer default 7)
returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare v_vendas numeric; v_n integer;
begin
  if not (public.equipa_pode(p_restaurant_id, 'dinheiro') or public.is_admin()) then
    return jsonb_build_object('ok', false, 'motivo', 'sem_permissao');
  end if;
  select coalesce(sum(o.subtotal), 0), count(*) into v_vendas, v_n
    from public.orders o
   where o.restaurant_id = p_restaurant_id
     and o.status = 'delivered'
     and o.created_at >= now() - make_interval(days => greatest(1, least(coalesce(p_dias, 7), 366)));
  return jsonb_build_object('ok', true, 'vendas', v_vendas, 'pedidos', v_n);
end $$;

-- ── 5. Política adicional em products (menu) ────────────────────────────────
do $pol$ begin
  if not exists (select 1 from pg_policies where schemaname = 'public'
                   and tablename = 'products' and policyname = 'products_equipa_menu_update') then
    create policy products_equipa_menu_update on public.products
      for update to authenticated
      using (public.equipa_pode(restaurant_id, 'menu'))
      with check (public.equipa_pode(restaurant_id, 'menu'));
  end if;
end $pol$;
do $pol$ begin
  if not exists (select 1 from pg_policies where schemaname = 'public'
                   and tablename = 'products' and policyname = 'products_equipa_menu_insert') then
    create policy products_equipa_menu_insert on public.products
      for insert to authenticated
      with check (public.equipa_pode(restaurant_id, 'menu'));
  end if;
end $pol$;

-- ── 6. Fechar a anon (nascem fechadas; só authenticated) ────────────────────
revoke all on function public._equipa_ligada() from public, anon;
revoke all on function public.equipa_e_dono(text) from public, anon;
revoke all on function public.equipa_pode(text, text) from public, anon;
revoke all on function public.equipa_convidar(text, text, boolean, boolean, boolean) from public, anon;
revoke all on function public.equipa_atualizar(uuid, boolean, boolean, boolean) from public, anon;
revoke all on function public.equipa_retirar(uuid) from public, anon;
revoke all on function public.equipa_aceitar(uuid) from public, anon;
revoke all on function public.equipa_meus_convites() from public, anon;
revoke all on function public.equipa_minhas_lojas() from public, anon;
revoke all on function public.equipa_resumo_dinheiro(text, integer) from public, anon;

grant execute on function public._equipa_ligada() to authenticated, service_role;
grant execute on function public.equipa_e_dono(text) to authenticated, service_role;
grant execute on function public.equipa_pode(text, text) to authenticated, service_role;
grant execute on function public.equipa_convidar(text, text, boolean, boolean, boolean) to authenticated;
grant execute on function public.equipa_atualizar(uuid, boolean, boolean, boolean) to authenticated;
grant execute on function public.equipa_retirar(uuid) to authenticated;
grant execute on function public.equipa_aceitar(uuid) to authenticated;
grant execute on function public.equipa_meus_convites() to authenticated;
grant execute on function public.equipa_minhas_lojas() to authenticated;
grant execute on function public.equipa_resumo_dinheiro(text, integer) to authenticated;
