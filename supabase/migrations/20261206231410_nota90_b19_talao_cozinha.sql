-- Aplicada em produção a 2026-12-06; ficheiro recuperado de supabase_migrations.schema_migrations pela missão fecho-tudo-2026-12-07
-- Origem: supabase/migrations/PROPOSTA_20261206_nota90_b19_talao_cozinha.sql (texto igual ao de produção).
-- PROPOSTA (NÃO APLICADA) — nota-90 B19 (06/12/2026): talão de cozinha do parceiro.
--
-- O QUE FAZ
--   1. platform_settings: feature_talao_cozinha = false (interruptor, nasce DESLIGADO)
--      e talao_cozinha_rodape = "Obrigado! Bora" (frase do fundo do talão).
--   2. Tabela talao_cozinha_registo: uma linha por talão impresso (loja, pedido,
--      por onde saiu, se foi sozinho ao aceitar). Só serve para o painel contar.
--      RLS ligada: o dono da loja lê as dele, o admin lê tudo; escrita só pela função.
--   3. talao_registar_impressao(...): o parceiro regista uma impressão da loja dele.
--   4. admin_talao_resumo(p_dias): contagem por loja para o painel (só admin).
--   Funções fechadas a anon (revoke from public, anon; grant to authenticated).
--   Não mexe em dinheiro, pedidos, estafetas nem em RLS de orders/wallets/ledger.
--
-- COMO SE REVERTE
--   drop function if exists public.admin_talao_resumo(integer);
--   drop function if exists public.talao_registar_impressao(text, text, text, boolean);
--   drop table if exists public.talao_cozinha_registo;
--   delete from public.platform_settings where key in ('feature_talao_cozinha', 'talao_cozinha_rodape');
--
-- PROVA LOCAL: docs/propostas/nota-90-2026-12-05/b19/correr_prova.sh (saida_prova.txt).

insert into public.platform_settings (key, value, description, category)
values
  ('feature_talao_cozinha', 'false'::jsonb,
   'nota-90 B19: talão de cozinha na app do parceiro (imprimir, ficheiro ESC/POS, imprimir sozinho ao aceitar). false = nada aparece.',
   'partners'),
  ('talao_cozinha_rodape', '"Obrigado! Bora"'::jsonb,
   'nota-90 B19: frase no fundo do talão de cozinha (texto curto; vazio = sem rodapé).',
   'partners')
on conflict (key) do nothing;

create table if not exists public.talao_cozinha_registo (
  id bigserial primary key,
  restaurant_id text not null,
  order_id text,
  via text not null check (via in ('navegador', 'sistema', 'ficheiro', 'bluetooth', 'teste')),
  automatico boolean not null default false,
  user_id uuid,
  created_at timestamptz not null default now()
);

create index if not exists talao_cozinha_registo_loja_idx
  on public.talao_cozinha_registo (restaurant_id, created_at desc);

alter table public.talao_cozinha_registo enable row level security;

-- Em produção as permissões por defeito do schema public dão TUDO (arwdDxtm)
-- ao authenticated em cada tabela nova (pg_default_acl): tira-se tudo também
-- ao authenticated e devolve-se só a leitura. A escrita é só pela função.
revoke all on public.talao_cozinha_registo from public, anon, authenticated;
grant select on public.talao_cozinha_registo to authenticated;
revoke all on sequence public.talao_cozinha_registo_id_seq from public, anon, authenticated;

do $pol$ begin
  if not exists (select 1 from pg_policies where schemaname = 'public'
                   and tablename = 'talao_cozinha_registo' and policyname = 'talao_registo_ler') then
    create policy talao_registo_ler on public.talao_cozinha_registo
      for select to authenticated
      using (
        public.is_admin()
        or exists (
          select 1 from public.restaurants r
          where r.id = talao_cozinha_registo.restaurant_id
            -- dono por user_id OU user_ (as duas colunas, como _partner_owns_order)
            and (r.user_id::text = auth.uid()::text or r.user_::text = auth.uid()::text)
        )
      );
  end if;
end $pol$;

create or replace function public.talao_registar_impressao(
  p_restaurant_id text,
  p_order_id text default null,
  p_via text default 'navegador',
  p_automatico boolean default false
) returns bigint
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_id bigint;
begin
  if v_uid is null then
    raise exception 'NAO_AUTENTICADO: entre na sua conta.' using errcode = '42501';
  end if;
  if not exists (select 1 from public.restaurants r
                  where r.id = p_restaurant_id
                    and (r.user_id::text = v_uid::text or r.user_::text = v_uid::text))
     and not public.is_admin() then
    raise exception 'SEM_PERMISSAO: esta loja não é sua.' using errcode = '42501';
  end if;
  if p_via is null or p_via not in ('navegador', 'sistema', 'ficheiro', 'bluetooth', 'teste') then
    raise exception 'VIA_INVALIDA: %', coalesce(p_via, '(vazio)') using errcode = '22023';
  end if;
  if p_order_id is not null and not exists (
    select 1 from public.orders o where o.id = p_order_id and o.restaurant_id = p_restaurant_id
  ) then
    raise exception 'PEDIDO_DE_OUTRA_LOJA: o pedido não é desta loja.' using errcode = '42501';
  end if;
  insert into public.talao_cozinha_registo (restaurant_id, order_id, via, automatico, user_id)
  values (p_restaurant_id, p_order_id, p_via, coalesce(p_automatico, false), v_uid)
  returning id into v_id;
  return v_id;
end;
$$;

revoke all on function public.talao_registar_impressao(text, text, text, boolean) from public, anon;
grant execute on function public.talao_registar_impressao(text, text, text, boolean) to authenticated;

create or replace function public.admin_talao_resumo(p_dias integer default 30)
returns table (
  restaurant_id text,
  nome text,
  impressoes bigint,
  automaticas bigint,
  testes bigint,
  ultima timestamptz
)
language plpgsql
stable
security definer
set search_path = public
as $$
begin
  if not public.is_admin() then
    raise exception 'admin_required' using errcode = '42501';
  end if;
  return query
    select t.restaurant_id,
           max(r.name)::text as nome,
           count(*) as impressoes,
           count(*) filter (where t.automatico) as automaticas,
           count(*) filter (where t.via = 'teste') as testes,
           max(t.created_at) as ultima
      from public.talao_cozinha_registo t
      left join public.restaurants r on r.id = t.restaurant_id
     where t.created_at >= now() - make_interval(days => greatest(1, least(coalesce(p_dias, 30), 366)))
     group by t.restaurant_id
     order by count(*) desc, t.restaurant_id;
end;
$$;

revoke all on function public.admin_talao_resumo(integer) from public, anon;
grant execute on function public.admin_talao_resumo(integer) to authenticated;
