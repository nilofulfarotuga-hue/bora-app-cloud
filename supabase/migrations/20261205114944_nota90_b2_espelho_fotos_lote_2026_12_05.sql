-- nota-90-2026-12-05, Bloco 2: fotos dos produtos para o nosso Storage, em lotes que retomam.
-- A Edge `espelho-fotos-lote` descarrega, guarda, lê de volta e só então troca o endereço do
-- produto por estas funções. O endereço antigo fica em bkp_products_photo_url_20261205.
-- Não mexe em preços, pedidos nem dinheiro. Nasce DESLIGADO (interruptor espelho_fotos_ativo).
-- Reverter: select cron.unschedule('espelho-fotos-lote');
--           update products p set photo_url = b.photo_url from bkp_products_photo_url_20261205 b where b.id = p.id;
--           (as funções e as duas tabelas podem ficar: sem o cron e com o interruptor desligado não fazem nada).

create table if not exists public.bkp_products_photo_url_20261205 (
  id text primary key,
  restaurant_id text,
  photo_url text not null,
  copiado_em timestamptz not null default now()
);
alter table public.bkp_products_photo_url_20261205 enable row level security;
revoke all on table public.bkp_products_photo_url_20261205 from public, anon, authenticated;
comment on table public.bkp_products_photo_url_20261205 is
  'Endereço antigo da foto de cada produto antes de passar para o nosso Storage (nota-90 B2). Sem políticas: só o servidor lê.';

create table if not exists public.espelho_fotos_falhas (
  url text primary key,
  host text not null,
  motivo text not null,
  http_status integer,
  tentativas integer not null default 1,
  primeira_em timestamptz not null default now(),
  ultima_em timestamptz not null default now(),
  resolvida_em timestamptz
);
alter table public.espelho_fotos_falhas enable row level security;
revoke all on table public.espelho_fotos_falhas from public, anon, authenticated;
comment on table public.espelho_fotos_falhas is
  'Fotos que não se conseguiram copiar para o nosso Storage, com a razão (nota-90 B2). Sem políticas: o painel lê por espelho_fotos_estado().';

insert into public.platform_settings (key, value, description, category) values
  ('espelho_fotos_ativo', 'false'::jsonb,
   'Liga a cópia das fotos dos produtos para o nosso servidor (um lote por minuto). Desligar para a cópia; o que já foi copiado fica.', 'fotos'),
  ('espelho_fotos_lote', '60'::jsonb,
   'Quantas fotos se copiam em cada lote (um lote por minuto). Padrão 60; máximo 200.', 'fotos'),
  ('espelho_fotos_max_tentativas', '3'::jsonb,
   'Quantas vezes se tenta copiar uma foto antes de a deixar na lista das falhadas. Padrão 3.', 'fotos'),
  ('espelho_fotos_hosts', '["glovo.dhmedia.io","tb-static.uber.com","www.auchan.pt","images.deliveryhero.io","prod-mercadona.imgix.net","www.pingodoce.pt","naturhouse.pt","strangeroasis.com","www.pizzahut.pt","imgproxy-retcat.assets.schwarz"]'::jsonb,
   'Servidores de outros de onde se copiam fotos de produtos (lista de domínios). O Continente fica de fora: recusa servidores e vai pelo PC.', 'fotos')
on conflict (key) do nothing;

create or replace function public._espelho_host(p_url text)
returns text language sql immutable
set search_path to 'public'
as $fn$
  select lower(split_part(split_part(split_part(coalesce(p_url, ''), '://', 2), '/', 1), '?', 1));
$fn$;

create or replace function public._espelho_num(p_chave text, p_padrao integer)
returns integer language plpgsql stable security definer
set search_path to 'public'
as $fn$
declare v integer;
begin
  begin
    select (value #>> '{}')::integer into v from public.platform_settings where key = p_chave;
  exception when invalid_text_representation or numeric_value_out_of_range then
    -- Valor mal escrito no painel: vale o padrão (o painel mostra o valor errado, para se corrigir).
    v := null;
  end;
  return coalesce(v, p_padrao);
end;
$fn$;

create or replace function public._espelho_hosts()
returns text[] language sql stable security definer
set search_path to 'public'
as $fn$
  select coalesce(array_agg(lower(h)), '{}'::text[])
  from public.platform_settings s,
       jsonb_array_elements_text(case when jsonb_typeof(s.value) = 'array' then s.value else '[]'::jsonb end) h
  where s.key = 'espelho_fotos_hosts';
$fn$;

create or replace function public._espelho_ativo()
returns boolean language sql stable security definer
set search_path to 'public'
as $fn$
  select coalesce((select lower(value #>> '{}') = 'true' from public.platform_settings where key = 'espelho_fotos_ativo'), false);
$fn$;

-- As próximas fotos a copiar (endereços distintos). Vazio se o interruptor estiver desligado.
create or replace function public.espelho_fotos_proximas(p_limite integer default null)
returns table(url text)
language plpgsql stable security definer
set search_path to 'public'
as $fn$
declare
  v_lim integer := least(greatest(coalesce(p_limite, public._espelho_num('espelho_fotos_lote', 60)), 1), 200);
  v_max integer := greatest(public._espelho_num('espelho_fotos_max_tentativas', 3), 1);
  v_hosts text[] := public._espelho_hosts();
begin
  if not public._espelho_ativo() then
    return;
  end if;
  return query
  select q.u
  from (
    select p.photo_url as u
    from public.products p
    where p.is_available
      and p.photo_url like 'https://%'
      and public._espelho_host(p.photo_url) = any (v_hosts)
    group by p.photo_url
  ) q
  where not exists (
    select 1 from public.espelho_fotos_falhas f
    where f.url = q.u and f.resolvida_em is null
      and (f.tentativas >= v_max or f.ultima_em > now() - interval '2 hours'))
  order by md5(q.u)
  limit v_lim;
end;
$fn$;

-- Troca o endereço da foto, depois de a Edge a ter lido de volta do nosso Storage.
create or replace function public.espelho_fotos_trocar(p_antiga text, p_nova text)
returns integer
language plpgsql security definer
set search_path to 'public'
as $fn$
declare
  v_nosso constant text := 'https://ojykpzwqrtusfeakzrna.supabase.co/';
  v_n integer;
begin
  if p_nova is null or p_nova not like v_nosso || 'storage/v1/object/public/product-images/espelho/%' then
    raise exception 'destino_invalido' using errcode = '22023';
  end if;
  if p_antiga is null or p_antiga not like 'https://%' or p_antiga like v_nosso || '%'
     or not (public._espelho_host(p_antiga) = any (public._espelho_hosts())) then
    raise exception 'origem_invalida' using errcode = '22023';
  end if;

  insert into public.bkp_products_photo_url_20261205 (id, restaurant_id, photo_url)
  select p.id, p.restaurant_id, p.photo_url from public.products p where p.photo_url = p_antiga
  on conflict (id) do nothing;

  update public.products set photo_url = p_nova where photo_url = p_antiga;
  get diagnostics v_n = row_count;

  update public.espelho_fotos_falhas set resolvida_em = now() where url = p_antiga and resolvida_em is null;
  return v_n;
end;
$fn$;

create or replace function public.espelho_fotos_falhou(p_url text, p_motivo text, p_status integer default null)
returns void
language plpgsql security definer
set search_path to 'public'
as $fn$
begin
  if p_url is null or length(p_url) > 2000 then
    return;
  end if;
  insert into public.espelho_fotos_falhas (url, host, motivo, http_status)
  values (p_url, public._espelho_host(p_url), left(coalesce(p_motivo, 'sem_motivo'), 60), p_status)
  on conflict (url) do update
    set motivo = excluded.motivo,
        http_status = excluded.http_status,
        tentativas = case when public.espelho_fotos_falhas.resolvida_em is null
                          then public.espelho_fotos_falhas.tentativas + 1 else 1 end,
        ultima_em = now(),
        resolvida_em = null;
end;
$fn$;

-- O que o painel mostra: quanto falta, por servidor de origem, e o que falhou e porquê.
create or replace function public.espelho_fotos_estado()
returns jsonb
language plpgsql stable security definer
set search_path to 'public'
as $fn$
declare
  v_nosso constant text := 'https://ojykpzwqrtusfeakzrna.supabase.co/';
  v_hosts text[] := public._espelho_hosts();
  v jsonb;
begin
  if not (coalesce(public.is_admin(), false) or session_user = 'postgres') then
    raise exception 'so_admin' using errcode = '42501';
  end if;
  with disp as (
    select p.photo_url, public._espelho_host(p.photo_url) as host
    from public.products p
    where p.is_available and p.photo_url like 'http%'
  ), fora as (
    select d.host, count(*) as produtos, count(distinct d.photo_url) as fotos
    from disp d where d.photo_url not like v_nosso || '%' group by d.host
  ), falhas as (
    select f.host, f.motivo, count(*) as n
    from public.espelho_fotos_falhas f
    where f.resolvida_em is null
      and exists (select 1 from disp d where d.photo_url = f.url)
    group by f.host, f.motivo
  )
  select jsonb_build_object(
    'ativo', public._espelho_ativo(),
    'lote', public._espelho_num('espelho_fotos_lote', 60),
    'max_tentativas', public._espelho_num('espelho_fotos_max_tentativas', 3),
    'disponiveis_com_foto', (select count(*) from disp),
    'no_nosso_servidor', (select count(*) from disp d where d.photo_url like v_nosso || '%'),
    'fora', (select coalesce(sum(produtos), 0) from fora),
    'trocados', (select count(*) from public.bkp_products_photo_url_20261205),
    'por_origem', coalesce((select jsonb_agg(jsonb_build_object(
        'host', f.host, 'produtos', f.produtos, 'fotos', f.fotos, 'na_lista', f.host = any (v_hosts)) order by f.produtos desc)
      from fora f), '[]'::jsonb),
    'falhas', coalesce((select jsonb_agg(jsonb_build_object('host', x.host, 'motivo', x.motivo, 'fotos', x.n) order by x.n desc)
      from falhas x), '[]'::jsonb)
  ) into v;
  return v;
end;
$fn$;

-- Botão do painel "tentar de novo as que falharam".
create or replace function public.espelho_fotos_repetir_falhas(p_host text default null)
returns integer
language plpgsql security definer
set search_path to 'public'
as $fn$
declare v_n integer;
begin
  if not (coalesce(public.is_admin(), false) or session_user = 'postgres') then
    raise exception 'so_admin' using errcode = '42501';
  end if;
  update public.espelho_fotos_falhas
     set tentativas = 0, ultima_em = now() - interval '1 day'
   where resolvida_em is null and (p_host is null or host = lower(p_host));
  get diagnostics v_n = row_count;
  return v_n;
end;
$fn$;

-- O relógio: de minuto a minuto, só chama a Edge se estiver ligado e houver fotos por copiar.
create or replace function public.espelho_fotos_tick()
returns bigint
language plpgsql security definer
set search_path to 'public'
as $fn$
declare v_id bigint;
begin
  if not public._espelho_ativo() then
    return null;
  end if;
  if not exists (select 1 from public.espelho_fotos_proximas(1)) then
    return null;
  end if;
  select net.http_post(
    url := (select decrypted_secret from vault.decrypted_secrets where name = 'project_url')
           || '/functions/v1/espelho-fotos-lote',
    headers := jsonb_build_object(
      'Authorization', 'Bearer ' || (select decrypted_secret from vault.decrypted_secrets where name = 'service_role_key'),
      'Content-Type', 'application/json'),
    body := '{}'::jsonb,
    timeout_milliseconds := 58000) into v_id;
  return v_id;
end;
$fn$;

revoke all on function public._espelho_host(text) from public, anon, authenticated;
revoke all on function public._espelho_num(text, integer) from public, anon, authenticated;
revoke all on function public._espelho_hosts() from public, anon, authenticated;
revoke all on function public._espelho_ativo() from public, anon, authenticated;
revoke all on function public.espelho_fotos_proximas(integer) from public, anon, authenticated;
revoke all on function public.espelho_fotos_trocar(text, text) from public, anon, authenticated;
revoke all on function public.espelho_fotos_falhou(text, text, integer) from public, anon, authenticated;
revoke all on function public.espelho_fotos_tick() from public, anon, authenticated;
revoke all on function public.espelho_fotos_estado() from public, anon;
revoke all on function public.espelho_fotos_repetir_falhas(text) from public, anon;
grant execute on function public.espelho_fotos_proximas(integer) to service_role;
grant execute on function public.espelho_fotos_trocar(text, text) to service_role;
grant execute on function public.espelho_fotos_falhou(text, text, integer) to service_role;
grant execute on function public.espelho_fotos_estado() to authenticated;
grant execute on function public.espelho_fotos_repetir_falhas(text) to authenticated;

select cron.schedule('espelho-fotos-lote', '* * * * *', $$select public.espelho_fotos_tick()$$);
