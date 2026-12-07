-- Aplicada em produção a 2026-12-07; ficheiro recuperado de supabase_migrations.schema_migrations pela missão fecho-tudo-2026-12-07
-- Lojas grandes (Continente 23k produtos) abrem na hora: a resposta de loja_secoes
-- fica guardada por loja e é refeita em segundo plano. Antes cada abertura recalculava
-- as secções sobre a loja inteira; com o servidor ocupado passava do tempo limite e a
-- app caía no plano B (descarregar os 23 mil produtos), o que travava tudo.
create table if not exists public.loja_secoes_cache (
  restaurant_id text primary key,
  resultado jsonb not null,
  calculado_em timestamptz not null default now(),
  pedido_em timestamptz not null default now()
);
alter table public.loja_secoes_cache enable row level security;

-- Cálculo original, sem alterações, com outro nome.
do $$
declare v_def text;
begin
  v_def := pg_get_functiondef('public.loja_secoes(text,integer)'::regprocedure);
  v_def := replace(v_def, 'FUNCTION public.loja_secoes(', 'FUNCTION public.loja_secoes_calcular(');
  execute v_def;
end $$;
revoke all on function public.loja_secoes_calcular(text,integer) from public, anon, authenticated;

create or replace function public.loja_secoes(p_restaurant_id text, p_por_secao integer default 12)
returns jsonb
language plpgsql
volatile
security definer
set search_path to 'public'
as $function$
declare
  v_res jsonb;
begin
  if coalesce(p_por_secao, 12) <> 12 then
    return public.loja_secoes_calcular(p_restaurant_id, p_por_secao);
  end if;
  select resultado into v_res from public.loja_secoes_cache where restaurant_id = p_restaurant_id;
  if v_res is not null then
    update public.loja_secoes_cache set pedido_em = now()
     where restaurant_id = p_restaurant_id and pedido_em < now() - interval '1 minute';
    return v_res;
  end if;
  v_res := public.loja_secoes_calcular(p_restaurant_id, 12);
  if v_res is not null then
    insert into public.loja_secoes_cache (restaurant_id, resultado)
    values (p_restaurant_id, v_res)
    on conflict (restaurant_id) do update set resultado = excluded.resultado, calculado_em = now();
  end if;
  return v_res;
end;
$function$;
grant execute on function public.loja_secoes(text,integer) to anon, authenticated, service_role;

-- Refaz em segundo plano as lojas abertas nos últimos 2 dias cuja cópia tem mais de 10 min.
create or replace function public.loja_secoes_cache_atualizar()
returns integer
language plpgsql
security definer
set search_path to 'public'
as $function$
declare r record; n int := 0;
begin
  for r in select restaurant_id from public.loja_secoes_cache
            where calculado_em < now() - interval '10 minutes'
              and pedido_em > now() - interval '2 days'
            order by pedido_em desc limit 6 loop
    update public.loja_secoes_cache
       set resultado = public.loja_secoes_calcular(r.restaurant_id, 12), calculado_em = now()
     where restaurant_id = r.restaurant_id;
    n := n + 1;
  end loop;
  delete from public.loja_secoes_cache where pedido_em < now() - interval '7 days';
  return n;
end;
$function$;
revoke all on function public.loja_secoes_cache_atualizar() from public, anon, authenticated;

select cron.schedule('loja-secoes-cache', '3-59/5 * * * *', $$select public.loja_secoes_cache_atualizar()$$);

-- Aquecer já as lojas grandes.
select public.loja_secoes(id) from public.restaurants
 where id in ('continente-guarda','auchan-guarda','mercadona-guarda','lidl-guarda','pingodoce-guarda','intermarche-guarda');
