-- nota-90-2026-12-05, achados 45 e 46 (revisão da fase 1, Bloco 2). Só o painel das fotos.
-- Não mexe em preços, pedidos nem dinheiro.
--  achado-45: o painel dizia "termina em cerca de N min" a partir do número de PRODUTOS com
--    foto fora do nosso servidor, que inclui o que o robô nunca vai copiar (origens fora da
--    lista, falhas paradas no máximo de tentativas). espelho_fotos_estado passa a devolver
--    também, em FOTOS: por_copiar (as que o robô ainda vai tentar), paradas (falharam o máximo
--    de vezes) e fora_da_lista (origem que o robô não copia). O resto da resposta fica igual.
--  achado-46: "Tentar de novo" só repõe falhas de endereços que algum produto ainda usa.
--
-- COMO VOLTAR ATRÁS A CÓPIA DAS FOTOS (corrige a instrução do cabeçalho da migração
-- 20261205114944, que repunha o endereço antigo mesmo em produtos que já ganharam foto nova):
--   select cron.unschedule('espelho-fotos-lote');
--   update public.products p set photo_url = b.photo_url
--     from public.bkp_products_photo_url_20261205 b
--    where b.id = p.id and p.photo_url like '%/product-images/espelho/%';
-- Reverter esta migração: aplicar de novo as duas funções da migração 20261205114944.

create or replace function public.espelho_fotos_estado()
returns jsonb
language plpgsql stable security definer
set search_path to 'public'
as $fn$
declare
  v_nosso constant text := 'https://ojykpzwqrtusfeakzrna.supabase.co/';
  v_hosts text[] := public._espelho_hosts();
  v_max integer := public._espelho_num('espelho_fotos_max_tentativas', 3);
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
  ), fotos_fora as (
    select d.photo_url,
           (d.photo_url like 'https://%' and d.host = any (v_hosts)) as na_lista,
           exists (select 1 from public.espelho_fotos_falhas f
                    where f.url = d.photo_url and f.resolvida_em is null
                      and f.tentativas >= v_max) as parada
    from disp d where d.photo_url not like v_nosso || '%'
    group by d.photo_url, d.host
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
    'max_tentativas', v_max,
    'disponiveis_com_foto', (select count(*) from disp),
    'no_nosso_servidor', (select count(*) from disp d where d.photo_url like v_nosso || '%'),
    'fora', (select coalesce(sum(produtos), 0) from fora),
    'por_copiar', (select count(*) from fotos_fora x where x.na_lista and not x.parada),
    'paradas', (select count(*) from fotos_fora x where x.na_lista and x.parada),
    'fora_da_lista', (select count(*) from fotos_fora x where not x.na_lista),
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
  update public.espelho_fotos_falhas f
     set tentativas = 0, ultima_em = now() - interval '1 day'
   where f.resolvida_em is null and (p_host is null or f.host = lower(p_host))
     -- achado-46: só as de endereços que algum produto disponível ainda usa.
     and exists (select 1 from public.products p where p.is_available and p.photo_url = f.url);
  get diagnostics v_n = row_count;
  return v_n;
end;
$fn$;

revoke all on function public.espelho_fotos_estado() from public, anon;
revoke all on function public.espelho_fotos_repetir_falhas(text) from public, anon;
