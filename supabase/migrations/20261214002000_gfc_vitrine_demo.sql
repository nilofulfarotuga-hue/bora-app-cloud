-- Guarda FC (13/12/2026, pedido do Danilo): DEMONSTRAÇÃO de uma loja escondida
-- (so_lista_permissao) por link, para o Jai e o Vansh verem a loja e o carrinho
-- cheio sem conta e sem estarem na lista.
--
-- Como funciona: o link leva `&demo=<chave>`; a app manda a chave no cabeçalho
-- `x-bora-vitrine` de cada pedido ao servidor. `lojas_escondidas_para_mim()`
-- (que as regras RLS de restaurants/products/seccoes/pesquisa já usam) deixa de
-- esconder a loja a quem traz a chave certa, ativa e dentro do prazo.
-- Encomendar continua bloqueado enquanto a loja estiver "Abre em breve"
-- (coming_soon: STORE_COMING_SOON no create_order + trg_payment_draft_coming_soon).
-- Nada mexe em dinheiro, preços ou pedidos.
--
-- Painel: cartão "Link de demonstração" na ficha da loja (gerar / desligar).

create table if not exists public.loja_vitrine_chave (
  restaurant_id text primary key references public.restaurants(id) on delete cascade,
  chave         text not null,
  ativa         boolean not null default true,
  expira_em     timestamptz not null default (now() + interval '30 days'),
  criada_em     timestamptz not null default now(),
  criada_por    uuid
);

alter table public.loja_vitrine_chave enable row level security;

drop policy if exists loja_vitrine_chave_admin on public.loja_vitrine_chave;
create policy loja_vitrine_chave_admin on public.loja_vitrine_chave
  for all to authenticated
  using (public.is_admin())
  with check (public.is_admin());

revoke all on public.loja_vitrine_chave from anon;

-- A mesma função de sempre (20261117000300) + a exceção da chave de demonstração.
create or replace function public.lojas_escondidas_para_mim()
returns text[]
language sql
stable
security definer
set search_path to 'public', 'pg_temp'
as $function$
  select coalesce(array_agg(r.id), '{}'::text[])
    from public.restaurants r
   where r.so_lista_permissao
     and not (
       auth.uid() is not null and (
         coalesce(public.is_admin(), false)
         or coalesce(r.user_id = auth.uid(), false)
         or coalesce(r.user_ = auth.uid(), false)
         or exists (select 1 from public.loja_lista_permissao l
                     where l.restaurant_id = r.id and l.user_id = auth.uid())
       )
     )
     and not exists (
       select 1 from public.loja_vitrine_chave v
        where v.restaurant_id = r.id
          and v.ativa
          and v.expira_em > now()
          and v.chave = nullif(
                coalesce(nullif(current_setting('request.headers', true), ''), '{}')::json
                  ->> 'x-bora-vitrine', '')
     );
$function$;

-- Painel (PT-BR): ver, gerar (nova chave, invalida a anterior) e desligar.
create or replace function public.admin_loja_vitrine_ver(p_restaurant_id text)
returns jsonb
language plpgsql
stable
security definer
set search_path to 'public', 'pg_temp'
as $function$
declare
  v public.loja_vitrine_chave;
begin
  if not coalesce(public.is_admin(), false) then
    return jsonb_build_object('ok', false, 'error', 'not_admin');
  end if;
  select * into v from public.loja_vitrine_chave where restaurant_id = p_restaurant_id;
  if not found then
    return jsonb_build_object('ok', true, 'existe', false);
  end if;
  return jsonb_build_object('ok', true, 'existe', true, 'chave', v.chave,
    'ativa', v.ativa and v.expira_em > now(), 'expira_em', v.expira_em);
end;
$function$;

create or replace function public.admin_loja_vitrine_gerar(p_restaurant_id text, p_dias int default 30)
returns jsonb
language plpgsql
volatile
security definer
set search_path to 'public', 'pg_temp'
as $function$
declare
  v_chave text := substr(replace(gen_random_uuid()::text, '-', ''), 1, 20);
  v_dias int := least(greatest(coalesce(p_dias, 30), 1), 90);
begin
  if not coalesce(public.is_admin(), false) then
    return jsonb_build_object('ok', false, 'error', 'not_admin');
  end if;
  if not exists (select 1 from public.restaurants where id = p_restaurant_id) then
    return jsonb_build_object('ok', false, 'error', 'loja_inexistente');
  end if;
  insert into public.loja_vitrine_chave (restaurant_id, chave, ativa, expira_em, criada_em, criada_por)
  values (p_restaurant_id, v_chave, true, now() + make_interval(days => v_dias), now(), auth.uid())
  on conflict (restaurant_id) do update
    set chave = excluded.chave, ativa = true, expira_em = excluded.expira_em,
        criada_em = excluded.criada_em, criada_por = excluded.criada_por;
  return jsonb_build_object('ok', true, 'chave', v_chave,
    'expira_em', now() + make_interval(days => v_dias));
end;
$function$;

create or replace function public.admin_loja_vitrine_desligar(p_restaurant_id text)
returns jsonb
language plpgsql
volatile
security definer
set search_path to 'public', 'pg_temp'
as $function$
begin
  if not coalesce(public.is_admin(), false) then
    return jsonb_build_object('ok', false, 'error', 'not_admin');
  end if;
  update public.loja_vitrine_chave set ativa = false where restaurant_id = p_restaurant_id;
  return jsonb_build_object('ok', true);
end;
$function$;

revoke all on function public.admin_loja_vitrine_ver(text) from public, anon;
revoke all on function public.admin_loja_vitrine_gerar(text, int) from public, anon;
revoke all on function public.admin_loja_vitrine_desligar(text) from public, anon;
grant execute on function public.admin_loja_vitrine_ver(text) to authenticated;
grant execute on function public.admin_loja_vitrine_gerar(text, int) to authenticated;
grant execute on function public.admin_loja_vitrine_desligar(text) to authenticated;

-- Chave da demonstração do Guarda FC (a Claude.ai lê-a no painel ou com
-- select chave from loja_vitrine_chave where restaurant_id = 'guarda-fc-loja').
insert into public.loja_vitrine_chave (restaurant_id, chave)
select 'guarda-fc-loja', substr(replace(gen_random_uuid()::text, '-', ''), 1, 20)
 where exists (select 1 from public.restaurants where id = 'guarda-fc-loja')
on conflict (restaurant_id) do nothing;
