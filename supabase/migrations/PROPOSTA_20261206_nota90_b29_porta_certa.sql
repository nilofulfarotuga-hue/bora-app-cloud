-- PROPOSTA — nota-90-2026-12-05 · bloco B29 · Porta certa (06/12/2026)
--
-- NÃO APLICADA. Não mexe em dinheiro (nenhum preço, taxa, ganho, carteira ou token).
--
-- O QUE FAZ
--   Na entrega, o estafeta pode guardar o pino exato da porta (onde está agora, à
--   porta) e uma foto da entrada, com uma nota curta ("portão verde, 2.º toque").
--   Na próxima entrega na MESMA morada, o estafeta que a levar vê o pino e a foto no
--   cartão do pedido. Só estafetas (o atribuído a um pedido ativo nessa morada) e o
--   admin veem; o cliente nunca vê.
--   - tabela nova public.portas_certas (uma porta ativa por morada; a última gravada
--     ganha), RLS ligado, leitura só pelas funções e pelo admin;
--   - estafeta_porta_certa_ler(pedido) e estafeta_porta_certa_guardar(pedido, lat,
--     lng, foto, nota): só o estafeta atribuído ao pedido (assigned_driver_id =
--     auth.uid(), regra identidade-estafeta: user_id manda);
--   - política NOVA no balde order-photos para o estafeta abrir a foto da porta
--     (ficheiros "porta_*"; a foto sobe pela Edge Function upload-order-photo, que já
--     existe e não muda);
--   - painel: admin_porta_certa_listar / _configurar / _editar_nota / _desativar
--     (nada se apaga: desativar guarda quem, quando e porquê).
--
-- SEM APAGAR NADA (ordem da Claude.ai, 06/12/2026 21:15)
--   Nenhum DROP, nenhum ALTER FUNCTION, nenhum REVOKE sobre objeto que já exista em
--   produção (os REVOKE só fecham as funções e a tabela NOVAS deste ficheiro, que
--   nascem abertas no Supabase). A política do balde só se cria se não existir
--   (DO $$ ... if not exists ... $$). Idempotente: pode correr duas vezes.
--   SELECT de 06/12/2026 em produção (só leitura): não existe nenhuma tabela, função
--   ou definição "porta_certa"; existem _haversine_km(float8 x4), is_admin(),
--   log_admin_action(text,text,text,jsonb) e a extensão unaccent no esquema extensions.
--
-- INTERRUPTOR
--   feature_porta_certa nasce DESLIGADO (false). Desligado: ler devolve
--   {ok, ligado:false} e guardar recusa; a app não mostra nada.
--
-- NÃO TOCA
--   orders (só lê), drivers (só lê), ledger_entries, bora_tokens, payouts, carteiras,
--   dispatch_engine e funções de despacho, pricing, finalizePurchase, stripe-webhook,
--   RLS de orders/wallets/ledger, upload-order-photo, as políticas que já existem no
--   balde order-photos.
--
-- COMO SE REVERTE
--   Desligar já, sem migração:
--     select public.admin_porta_certa_configurar(false);
--   Desfazer o esquema: docs/propostas/nota-90-2026-12-05/b29/REVERTER_b29.sql
--   (não se aplica por migração; as fotos no balde ficam).

-- ════════════════════════════════════════════════════════════════════════════
-- 0. Definições (platform_settings). O interruptor nasce DESLIGADO.
-- ════════════════════════════════════════════════════════════════════════════
insert into public.platform_settings (key, value, description, category) values
  ('feature_porta_certa', 'false'::jsonb,
   'Porta certa: na entrega o estafeta guarda o pino exato da porta e uma foto da entrada; na próxima entrega na mesma morada o estafeta vê o pino e a foto (o cliente nunca vê). Nota-90 B29. Não mexe em dinheiro.',
   'drivers'),
  ('porta_certa_raio_metros', '25'::jsonb,
   'Porta certa: duas moradas contam como a mesma se o texto for igual, ou se os pontos de entrega estiverem a menos destes metros e o texto não disser que é outra casa (números diferentes).',
   'drivers'),
  ('porta_certa_distancia_max_metros', '150'::jsonb,
   'Porta certa: o pino só se aceita se o estafeta estiver a menos destes metros do ponto de entrega do pedido (evita pinos gravados longe).',
   'drivers')
on conflict (key) do nothing;

-- ════════════════════════════════════════════════════════════════════════════
-- 1. Tabela
-- ════════════════════════════════════════════════════════════════════════════
create table if not exists public.portas_certas (
  id                 uuid primary key default gen_random_uuid(),
  morada_chave       text not null,
  morada_texto       text,
  destino_lat        double precision,
  destino_lng        double precision,
  pino_lat           double precision not null check (pino_lat between -90 and 90),
  pino_lng           double precision not null check (pino_lng between -180 and 180),
  foto_url           text,
  nota               text check (nota is null or char_length(nota) <= 200),
  estafeta_user_id   uuid not null,
  order_id           text,
  ativo              boolean not null default true,
  desativada_por     uuid,
  desativada_em      timestamptz,
  desativada_motivo  text,
  criado_em          timestamptz not null default now(),
  atualizado_em      timestamptz not null default now()
);
create unique index if not exists portas_certas_chave_ativa_uq
  on public.portas_certas (morada_chave) where ativo;
create index if not exists portas_certas_destino_idx
  on public.portas_certas (destino_lat, destino_lng) where ativo;

alter table public.portas_certas enable row level security;
revoke all on table public.portas_certas from public, anon, authenticated;
grant select on table public.portas_certas to authenticated;
grant all on table public.portas_certas to service_role;

do $$
begin
  if not exists (select 1 from pg_policies where schemaname = 'public'
                    and tablename = 'portas_certas' and policyname = 'portas_certas_admin_le') then
    create policy portas_certas_admin_le on public.portas_certas
      for select to authenticated using (public.is_admin());
  end if;
end $$;

-- ════════════════════════════════════════════════════════════════════════════
-- 2. Ajudantes (fechados a toda a gente menos o dono das funções)
-- ════════════════════════════════════════════════════════════════════════════
create or replace function public._porta_certa_ligada()
returns boolean
language sql
stable
security definer
set search_path to 'public'
as $fn$
  select coalesce((select (value #>> '{}')::boolean from public.platform_settings
                    where key = 'feature_porta_certa'), false);
$fn$;

create or replace function public._porta_certa_inteiro(p_chave text, p_recurso integer)
returns integer
language plpgsql
stable
security definer
set search_path to 'public'
as $fn$
declare v integer;
begin
  select (value #>> '{}')::integer into v from public.platform_settings where key = p_chave;
  return coalesce(v, p_recurso);
exception when invalid_text_representation or numeric_value_out_of_range then
  -- só um valor mal escrito no painel (ex.: "25m"); outro erro sobe e vê-se
  return p_recurso;
end;
$fn$;

-- "Rua do Comércio, 12 - 2.º Esq." e "rua do comercio 12 2 esq" dão a mesma chave.
create or replace function public._porta_certa_chave(p_morada text)
returns text
language sql
stable
set search_path to 'public', 'extensions'
as $fn$
  select nullif(trim(regexp_replace(lower(extensions.unaccent(coalesce(p_morada, ''))),
                                    '[^a-z0-9]+', ' ', 'g')), '');
$fn$;

-- A chave do pedido: o texto da morada; sem texto, o ponto (4 casas ≈ 11 m).
create or replace function public._porta_certa_chave_pedido(p_morada text, p_lat numeric, p_lng numeric)
returns text
language sql
stable
set search_path to 'public', 'extensions'
as $fn$
  select coalesce(public._porta_certa_chave(p_morada),
                  case when p_lat is not null and p_lng is not null
                       then 'geo:' || round(p_lat, 4)::text || ',' || round(p_lng, 4)::text end);
$fn$;

-- Os números da morada ("rua 25 de abril 12 2 esq" -> {25,12,2}).
create or replace function public._porta_certa_numeros(p_chave text)
returns text[]
language sql
immutable
set search_path to 'public'
as $fn$
  select coalesce(array(select m[1] from regexp_matches(coalesce(p_chave, ''), '([0-9]+)', 'g') as m),
                  '{}'::text[]);
$fn$;

-- Duas moradas a menos do raio só contam como a mesma porta quando o texto não as
-- distingue: uma delas não tem texto (chave "geo:"), ou os números de uma estão
-- todos na outra ("R. Comércio 12" e "Rua do Comércio, 12 - 6300-000"). Com números
-- diferentes ("Rua do Comércio 12" e "Rua do Comércio 14") é a casa do vizinho:
-- não conta, mesmo a 15 m.
create or replace function public._porta_certa_mesma_morada_perto(p_chave_a text, p_chave_b text)
returns boolean
language sql
immutable
set search_path to 'public'
as $fn$
  select case
    when p_chave_a is null or p_chave_b is null then false
    when p_chave_a like 'geo:%' or p_chave_b like 'geo:%' then true
    else cardinality(public._porta_certa_numeros(p_chave_a)) > 0
     and cardinality(public._porta_certa_numeros(p_chave_b)) > 0
     and (public._porta_certa_numeros(p_chave_a) <@ public._porta_certa_numeros(p_chave_b)
          or public._porta_certa_numeros(p_chave_b) <@ public._porta_certa_numeros(p_chave_a))
  end;
$fn$;

-- A porta ativa da morada do pedido: primeiro a do mesmo texto, depois a mais perto
-- dentro do raio (só se o texto não disser que é outra casa).
create or replace function public._porta_certa_do_pedido(p_order_id text)
returns uuid
language sql
stable
security definer
set search_path to 'public'
as $fn$
  with o as (
    select public._porta_certa_chave_pedido(dropoff_address, dropoff_lat, dropoff_lng) as chave,
           cast(dropoff_lat as double precision) as lat, cast(dropoff_lng as double precision) as lng
      from public.orders where id = p_order_id
  )
  select p.id
    from public.portas_certas p, o
   where p.ativo
     and (p.morada_chave = o.chave
          or (o.lat is not null and p.destino_lat is not null
              and public._porta_certa_mesma_morada_perto(p.morada_chave, o.chave)
              and public._haversine_km(o.lat, o.lng, p.destino_lat, p.destino_lng) * 1000
                  <= public._porta_certa_inteiro('porta_certa_raio_metros', 25)))
   order by coalesce(p.morada_chave = o.chave, false) desc,
            public._haversine_km(o.lat, o.lng, p.destino_lat, p.destino_lng) asc nulls last,
            p.atualizado_em desc
   limit 1;
$fn$;

-- Política do balde: o ficheiro é a foto de uma porta ativa E quem pede é o estafeta
-- atribuído a um pedido em curso nessa morada.
create or replace function public._porta_certa_estafeta_ve_foto(p_nome text)
returns boolean
language plpgsql
stable
security definer
set search_path to 'public'
as $fn$
declare
  v_uid uuid := auth.uid();
  v_porta uuid;
begin
  if v_uid is null or p_nome is null or not public._porta_certa_ligada() then
    return false;
  end if;
  select p.id into v_porta
    from public.portas_certas p
   where p.ativo
     and p.foto_url = any (array[
           'order-photos/' || p_nome,
           p_nome,
           'https://ojykpzwqrtusfeakzrna.supabase.co/storage/v1/object/public/order-photos/' || p_nome])
   limit 1;
  if v_porta is null then
    return false;
  end if;
  return exists (
    select 1 from public.orders o
     where o.assigned_driver_id = v_uid::text
       and o.status in ('driverAccepted', 'pickedUp', 'onTheWay')
       and public._porta_certa_do_pedido(o.id) = v_porta);
end;
$fn$;

revoke all on function public._porta_certa_ligada() from public, anon, authenticated;
revoke all on function public._porta_certa_inteiro(text, integer) from public, anon, authenticated;
revoke all on function public._porta_certa_chave(text) from public, anon, authenticated;
revoke all on function public._porta_certa_chave_pedido(text, numeric, numeric) from public, anon, authenticated;
revoke all on function public._porta_certa_numeros(text) from public, anon, authenticated;
revoke all on function public._porta_certa_mesma_morada_perto(text, text) from public, anon, authenticated;
revoke all on function public._porta_certa_do_pedido(text) from public, anon, authenticated;
revoke all on function public._porta_certa_estafeta_ve_foto(text) from public, anon;
-- a política do balde corre com o papel de quem pede: o estafeta precisa de EXECUTE.
grant execute on function public._porta_certa_estafeta_ve_foto(text) to authenticated, service_role;

do $$
begin
  if not exists (select 1 from pg_policies where schemaname = 'storage'
                    and tablename = 'objects'
                    and policyname = 'order_photos_select_porta_certa_estafeta') then
    create policy order_photos_select_porta_certa_estafeta on storage.objects
      for select to authenticated
      using (bucket_id = 'order-photos'
             and name like '%porta\_%'
             and public._porta_certa_estafeta_ve_foto(name));
  end if;
end $$;

-- ════════════════════════════════════════════════════════════════════════════
-- 3. Funções do estafeta
-- ════════════════════════════════════════════════════════════════════════════
create or replace function public.estafeta_porta_certa_ler(p_order_id text)
returns jsonb
language plpgsql
stable
security definer
set search_path to 'public'
as $fn$
declare
  v_uid uuid := auth.uid();
  v_o public.orders%rowtype;
  v_p public.portas_certas%rowtype;
  v_id uuid;
begin
  if v_uid is null then
    raise exception 'not_authenticated' using errcode = '42501';
  end if;
  if not public._porta_certa_ligada() then
    return jsonb_build_object('ok', true, 'ligado', false, 'porta', null);
  end if;
  select * into v_o from public.orders where id = p_order_id;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'order_not_found');
  end if;
  if coalesce(v_o.assigned_driver_id, '') <> v_uid::text then
    return jsonb_build_object('ok', false, 'error', 'forbidden');
  end if;
  if v_o.status not in ('driverAccepted', 'pickedUp', 'onTheWay', 'delivered') then
    return jsonb_build_object('ok', true, 'ligado', true, 'porta', null);
  end if;
  v_id := public._porta_certa_do_pedido(p_order_id);
  if v_id is null then
    return jsonb_build_object('ok', true, 'ligado', true, 'porta', null);
  end if;
  select * into v_p from public.portas_certas where id = v_id;
  -- Nunca sai quem gravou nem o pedido de onde veio: só o que ajuda a entregar.
  return jsonb_build_object(
    'ok', true, 'ligado', true,
    'porta', jsonb_build_object(
      'id', v_p.id,
      'pino_lat', v_p.pino_lat,
      'pino_lng', v_p.pino_lng,
      'foto_url', v_p.foto_url,
      'nota', v_p.nota,
      'atualizado_em', v_p.atualizado_em,
      'deste_pedido', v_p.order_id is not distinct from p_order_id));
end;
$fn$;

create or replace function public.estafeta_porta_certa_guardar(
  p_order_id text,
  p_lat double precision,
  p_lng double precision,
  p_foto_url text default null,
  p_nota text default null)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $fn$
declare
  v_uid uuid := auth.uid();
  v_o public.orders%rowtype;
  v_chave text;
  v_dist double precision;
  v_nota text := nullif(trim(coalesce(p_nota, '')), '');
  v_foto text := nullif(trim(coalesce(p_foto_url, '')), '');
  v_id uuid;
begin
  if v_uid is null then
    raise exception 'not_authenticated' using errcode = '42501';
  end if;
  if not public._porta_certa_ligada() then
    return jsonb_build_object('ok', false, 'error', 'desligado');
  end if;
  select * into v_o from public.orders where id = p_order_id;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'order_not_found');
  end if;
  if coalesce(v_o.assigned_driver_id, '') <> v_uid::text then
    return jsonb_build_object('ok', false, 'error', 'forbidden');
  end if;
  if not (v_o.status = 'onTheWay'
          or (v_o.status = 'delivered'
              and coalesce(v_o.delivered_at, now()) > now() - interval '3 hours')) then
    return jsonb_build_object('ok', false, 'error', 'estado_invalido');
  end if;
  if p_lat is null or p_lng is null
     or p_lat not between -90 and 90 or p_lng not between -180 and 180 then
    return jsonb_build_object('ok', false, 'error', 'pino_invalido');
  end if;
  -- Sem ponto de entrega não há como conferir que o pino está à porta: recusa.
  if v_o.dropoff_lat is null or v_o.dropoff_lng is null then
    return jsonb_build_object('ok', false, 'error', 'sem_ponto_entrega');
  end if;
  v_dist := public._haversine_km(v_o.dropoff_lat::double precision, v_o.dropoff_lng::double precision,
                                 p_lat, p_lng) * 1000;
  if v_dist > public._porta_certa_inteiro('porta_certa_distancia_max_metros', 150) then
    return jsonb_build_object('ok', false, 'error', 'longe_da_morada',
                              'metros', round(v_dist::numeric));
  end if;
  -- A foto tem de ser da pasta do próprio estafeta no balde order-photos deste
  -- projeto e chamar-se porta_* (é o que a política do balde deixa abrir). O link
  -- tem de COMEÇAR pelo prefixo exato: não se aceita link de outro servidor.
  if v_foto is not null
     and (v_foto like '%..%'
          or (left(v_foto, char_length('https://ojykpzwqrtusfeakzrna.supabase.co/storage/v1/object/public/order-photos/'
                                       || v_uid::text || '/porta_'))
                <> 'https://ojykpzwqrtusfeakzrna.supabase.co/storage/v1/object/public/order-photos/'
                   || v_uid::text || '/porta_'
              and left(v_foto, char_length('order-photos/' || v_uid::text || '/porta_'))
                <> 'order-photos/' || v_uid::text || '/porta_')) then
    return jsonb_build_object('ok', false, 'error', 'url_invalida');
  end if;
  if v_nota is not null and char_length(v_nota) > 200 then
    return jsonb_build_object('ok', false, 'error', 'nota_longa');
  end if;
  v_chave := public._porta_certa_chave_pedido(v_o.dropoff_address, v_o.dropoff_lat, v_o.dropoff_lng);
  if v_chave is null then
    return jsonb_build_object('ok', false, 'error', 'sem_morada');
  end if;

  insert into public.portas_certas as p
    (morada_chave, morada_texto, destino_lat, destino_lng, pino_lat, pino_lng,
     foto_url, nota, estafeta_user_id, order_id)
  values
    (v_chave, v_o.dropoff_address, v_o.dropoff_lat::double precision,
     v_o.dropoff_lng::double precision, p_lat, p_lng, v_foto, v_nota, v_uid, v_o.id)
  on conflict (morada_chave) where ativo do update
     set pino_lat = excluded.pino_lat,
         pino_lng = excluded.pino_lng,
         -- sem foto nova fica a que já lá estava
         foto_url = coalesce(excluded.foto_url, p.foto_url),
         nota = coalesce(excluded.nota, p.nota),
         morada_texto = excluded.morada_texto,
         destino_lat = coalesce(excluded.destino_lat, p.destino_lat),
         destino_lng = coalesce(excluded.destino_lng, p.destino_lng),
         estafeta_user_id = excluded.estafeta_user_id,
         order_id = excluded.order_id,
         atualizado_em = now()
  returning p.id into v_id;

  return jsonb_build_object('ok', true, 'id', v_id);
end;
$fn$;

revoke all on function public.estafeta_porta_certa_ler(text) from public, anon;
revoke all on function public.estafeta_porta_certa_guardar(text, double precision, double precision, text, text) from public, anon;
grant execute on function public.estafeta_porta_certa_ler(text) to authenticated, service_role;
grant execute on function public.estafeta_porta_certa_guardar(text, double precision, double precision, text, text) to authenticated, service_role;

-- ════════════════════════════════════════════════════════════════════════════
-- 4. Painel admin (PT-BR): ver, editar a nota, desativar, ligar/desligar.
--    Exportar CSV faz-se no app com o que o listar devolve.
-- ════════════════════════════════════════════════════════════════════════════
create or replace function public.admin_porta_certa_listar(
  p_pesquisa text default null,
  p_limite integer default 200)
returns jsonb
language plpgsql
stable
security definer
set search_path to 'public'
as $fn$
declare
  v_q text := public._porta_certa_chave(p_pesquisa);
  v_portas jsonb;
begin
  if not public.is_admin() then
    raise exception 'so_admin' using errcode = '42501';
  end if;
  select coalesce(jsonb_agg(x order by x->>'atualizado_em' desc), '[]'::jsonb) into v_portas
    from (
      select jsonb_build_object(
               'id', p.id,
               'morada', p.morada_texto,
               'pino_lat', p.pino_lat,
               'pino_lng', p.pino_lng,
               'foto_url', p.foto_url,
               'nota', p.nota,
               'estafeta', coalesce(d.name, p.estafeta_user_id::text),
               'pedido_id', p.order_id,
               'ativo', p.ativo,
               'criado_em', p.criado_em,
               'atualizado_em', p.atualizado_em,
               'desativada_em', p.desativada_em,
               'desativada_motivo', p.desativada_motivo) as x
        from public.portas_certas p
        left join lateral (select dd.name from public.drivers dd
                            where dd.user_id = p.estafeta_user_id limit 1) d on true
       where v_q is null or p.morada_chave like '%' || v_q || '%'
       order by p.atualizado_em desc
       limit greatest(1, least(coalesce(p_limite, 200), 1000))
    ) t;
  return jsonb_build_object(
    'ok', true,
    'ligado', public._porta_certa_ligada(),
    'raio_metros', public._porta_certa_inteiro('porta_certa_raio_metros', 25),
    'distancia_max_metros', public._porta_certa_inteiro('porta_certa_distancia_max_metros', 150),
    'total_ativas', (select count(*) from public.portas_certas where ativo),
    'portas', v_portas);
end;
$fn$;

create or replace function public.admin_porta_certa_configurar(p_ligado boolean)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $fn$
begin
  if not public.is_admin() then
    raise exception 'so_admin' using errcode = '42501';
  end if;
  if p_ligado is null then
    raise exception 'valor_em_falta';
  end if;
  update public.platform_settings
     set value = to_jsonb(p_ligado), updated_at = now(), updated_by = auth.uid()
   where key = 'feature_porta_certa';
  perform public.log_admin_action(
    'porta_certa_configurar'::text, 'platform_setting'::text, 'feature_porta_certa'::text,
    jsonb_build_object('ligado', p_ligado));
  return public.admin_porta_certa_listar(null, 200);
end;
$fn$;

create or replace function public.admin_porta_certa_editar_nota(p_id uuid, p_nota text)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $fn$
declare
  v_nota text := nullif(trim(coalesce(p_nota, '')), '');
  v_antes text;
begin
  if not public.is_admin() then
    raise exception 'so_admin' using errcode = '42501';
  end if;
  if v_nota is not null and char_length(v_nota) > 200 then
    raise exception 'nota_longa';
  end if;
  select nota into v_antes from public.portas_certas where id = p_id for update;
  if not found then
    raise exception 'porta_nao_encontrada';
  end if;
  update public.portas_certas set nota = v_nota, atualizado_em = now() where id = p_id;
  perform public.log_admin_action(
    'porta_certa_editar_nota'::text, 'porta_certa'::text, p_id::text,
    jsonb_build_object('antes', v_antes, 'depois', v_nota));
  return public.admin_porta_certa_listar(null, 200);
end;
$fn$;

-- Desativar não apaga: a linha fica, com quem, quando e porquê. A morada fica livre
-- para um estafeta gravar a porta outra vez.
create or replace function public.admin_porta_certa_desativar(p_id uuid, p_motivo text)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $fn$
declare
  v_motivo text := nullif(trim(coalesce(p_motivo, '')), '');
  v_ativo boolean;
begin
  if not public.is_admin() then
    raise exception 'so_admin' using errcode = '42501';
  end if;
  if v_motivo is null then
    raise exception 'motivo_em_falta';
  end if;
  select ativo into v_ativo from public.portas_certas where id = p_id for update;
  if not found then
    raise exception 'porta_nao_encontrada';
  end if;
  if v_ativo then
    update public.portas_certas
       set ativo = false, desativada_por = auth.uid(), desativada_em = now(),
           desativada_motivo = v_motivo, atualizado_em = now()
     where id = p_id;
    perform public.log_admin_action(
      'porta_certa_desativar'::text, 'porta_certa'::text, p_id::text,
      jsonb_build_object('motivo', v_motivo));
  end if;
  return public.admin_porta_certa_listar(null, 200);
end;
$fn$;

revoke all on function public.admin_porta_certa_listar(text, integer) from public, anon;
revoke all on function public.admin_porta_certa_configurar(boolean) from public, anon;
revoke all on function public.admin_porta_certa_editar_nota(uuid, text) from public, anon;
revoke all on function public.admin_porta_certa_desativar(uuid, text) from public, anon;
grant execute on function public.admin_porta_certa_listar(text, integer) to authenticated, service_role;
grant execute on function public.admin_porta_certa_configurar(boolean) to authenticated, service_role;
grant execute on function public.admin_porta_certa_editar_nota(uuid, text) to authenticated, service_role;
grant execute on function public.admin_porta_certa_desativar(uuid, text) to authenticated, service_role;
