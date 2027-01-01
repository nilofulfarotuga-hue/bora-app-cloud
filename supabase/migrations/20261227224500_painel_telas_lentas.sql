-- 27/12/2026: três telas do painel admin demoravam demais (Danilo: "clico e não vai"). Só leitura, sem dinheiro.
set local lock_timeout = '3s';

-- 1) Erros da app: is_admin() corria uma vez por linha (3272); assim corre uma vez por consulta. Mesmo acesso.
alter policy debug_crash_logs_select_admin on public.debug_crash_logs using ((select public.is_admin()));

-- 2) Prédio: as somas por agente e por fluxo liam as tabelas inteiras do disco.
create index if not exists agentes_corridas_quando_resumo_idx on public.agentes_corridas (quando desc) include (agente, ok, custo_eur);
create index if not exists e2e_log_created_resumo_idx on public.e2e_log (created_at desc) include (fluxo, estado);

-- 3) Fotos no nosso servidor: dava 57014 (tempo esgotado). Lê os produtos uma vez e só calcula o host das fotos de
-- fora. Resultado igual ao da versão anterior (comparado em produção): 1756 ms -> 193 ms.
create or replace function public.espelho_fotos_estado()
 returns jsonb
 language plpgsql
 stable security definer
 set search_path to 'public'
as $function$
declare
  v_nosso constant text := 'https://ojykpzwqrtusfeakzrna.supabase.co/';
  v_hosts text[] := public._espelho_hosts();
  v_max integer := public._espelho_num('espelho_fotos_max_tentativas', 3);
  v jsonb;
begin
  if not (coalesce(public.is_admin(), false) or session_user = 'postgres') then
    raise exception 'so_admin' using errcode = '42501';
  end if;
  with disp as materialized (
    select p.photo_url, count(*) as produtos, p.photo_url like v_nosso || '%' as nossa
    from public.products p
    where p.is_available and p.photo_url like 'http%'
    group by p.photo_url
  ), fotos_fora as materialized (
    select x.photo_url, x.produtos, x.host,
           (x.photo_url like 'https://%' and x.host = any (v_hosts)) as na_lista,
           (f.url is not null) as parada
    from (select d.photo_url, d.produtos, public._espelho_host(d.photo_url) as host from disp d where not d.nossa) x
    left join public.espelho_fotos_falhas f
      on f.url = x.photo_url and f.resolvida_em is null and f.tentativas >= v_max
  ), fora as (
    select host, sum(produtos)::bigint as produtos, count(*) as fotos from fotos_fora group by host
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
    'disponiveis_com_foto', (select coalesce(sum(produtos), 0) from disp),
    'no_nosso_servidor', (select coalesce(sum(produtos), 0) from disp where nossa),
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
$function$;
