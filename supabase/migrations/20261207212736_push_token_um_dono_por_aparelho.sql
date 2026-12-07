-- Missão fecho-tudo-2026-12-07 · Bloco E2 — "um aparelho, uma conta".
--
-- O CASO (07/12/2026 20:00): o telemóvel do Danilo tocava a chamada de pedido
-- novo da Boom! Burger. Prova (SELECT de 07/12): o token FCM do telemóvel dele
-- tinha 9 linhas em 4 tabelas, de 3 contas diferentes:
--   partner_push_tokens 76e28507 — conta do dono da Boom! (emanuel…), criada a
--     28/10 10:35:48 e nunca mais usada: nesse dia o Danilo entrou no
--     telemóvel dele com a conta do dono para montar a loja;
--   client_push_tokens da mesma conta (28/10 10:35:48);
--   driver_push_tokens + client_push_tokens da conta nilofulfarotuga (01/10);
--   e as da conta boraappbora, a que está no telemóvel (07/12 20:52).
-- Ao sair, a app NÃO desliga o aparelho (decisão "multi-device" de 05/2026) e o
-- registo só acrescenta linhas da conta que entra. Resultado: o aparelho
-- continua inscrito em todas as contas por onde passou — a loja chama o
-- telemóvel errado, e ofertas de estafeta de outra conta tocam num telemóvel
-- que, ao abrir, não tem o pedido. A 07/12 havia 13 tokens assim (4 com
-- parceiro, 8 com estafeta).
--
-- A REGRA: um aparelho (o mesmo token FCM) pertence à ÚLTIMA conta que entrou
-- nele. Os papéis da mesma conta acumulam-se (cliente + estafeta + limpeza…);
-- contas diferentes não.
--
-- O QUE FAZ
--   1. Gatilho `_push_token_um_dono` nas 4 tabelas de aparelhos: quando uma
--      linha fica ativa (registo novo ou o mesmo aparelho a voltar a entrar),
--      desliga (active=false, nunca apaga) as linhas desse token de OUTRAS
--      contas nas 4 tabelas, e limpa o token antigo `restaurants.fcm_token` das
--      lojas que não são da conta que entrou (nem de que ela é equipa ativa).
--   2. RPC `push_token_sair(p_fcm_token)`: a app chama-a ao terminar sessão,
--      ANTES do signOut — desliga este aparelho em todos os papéis da conta
--      que sai (e o token antigo das lojas dela). Só auth.uid(); fechada a anon.
--   3. Limpeza única do que já estava trocado, com cópia antes:
--      bkp_push_tokens_um_dono_20261207 guarda as linhas desligadas.
--
-- NÃO MEXE EM DINHEIRO, pedidos, estafetas (tabela drivers) nem no despacho.
--
-- COMO SE REVERTE
--   drop trigger if exists trg_push_token_um_dono on public.partner_push_tokens;
--   drop trigger if exists trg_push_token_um_dono on public.driver_push_tokens;
--   drop trigger if exists trg_push_token_um_dono on public.client_push_tokens;
--   drop trigger if exists trg_push_token_um_dono on public.provider_push_tokens;
--   drop function if exists public._push_token_um_dono();
--   drop function if exists public.push_token_sair(text);
--   -- e, para reativar o que a limpeza desligou:
--   update public.partner_push_tokens t set active = true from public.bkp_push_tokens_um_dono_20261207 b
--    where b.tabela = 'partner_push_tokens' and b.id = t.id;   (idem para as outras 3)

-- ── 1. Gatilho ───────────────────────────────────────────────────────────────
create or replace function public._push_token_um_dono()
returns trigger
language plpgsql
security definer
set search_path to 'public', 'pg_temp'
as $function$
declare
  v_uid uuid := coalesce((to_jsonb(new) ->> 'partner_id')::uuid,
                         (to_jsonb(new) ->> 'user_id')::uuid);
  v_tok text := new.fcm_token;
begin
  if v_uid is null or v_tok is null or btrim(v_tok) = '' then
    return null;
  end if;
  -- Só quando o aparelho (re)entra: linha nova, reativada, ou registo outra vez
  -- (o register_push_token mexe em last_used_at). Contar falhas ou gravar o
  -- build não desliga ninguém.
  if tg_op = 'UPDATE' and old.active
     and new.last_used_at is not distinct from old.last_used_at then
    return null;
  end if;
  -- Contas partilhadas (anónima, convidado) nunca tiram o aparelho a ninguém.
  if exists (select 1 from auth.users u
              where u.id = v_uid
                and (coalesce(u.is_anonymous, false) or u.email = 'guest@bora.com')) then
    return null;
  end if;

  update public.partner_push_tokens set active = false, updated_at = now()
   where fcm_token = v_tok and active and partner_id <> v_uid;
  update public.driver_push_tokens set active = false, updated_at = now()
   where fcm_token = v_tok and active and user_id <> v_uid;
  update public.client_push_tokens set active = false, updated_at = now()
   where fcm_token = v_tok and active and user_id <> v_uid;
  update public.provider_push_tokens set active = false, updated_at = now()
   where fcm_token = v_tok and active and user_id <> v_uid;

  -- Token antigo de uma só coluna (recurso do notify-partner quando a loja não
  -- tem linhas): sai das lojas que não são desta conta.
  update public.restaurants r set fcm_token = null
   where r.fcm_token = v_tok
     and r.user_ is distinct from v_uid
     and r.user_id is distinct from v_uid
     and not exists (select 1 from public.restaurant_members m
                      where m.restaurant_id = r.id and m.user_id = v_uid
                        and m.estado = 'ativo');
  return null;
end;
$function$;

revoke all on function public._push_token_um_dono() from public, anon, authenticated;

drop trigger if exists trg_push_token_um_dono on public.partner_push_tokens;
create trigger trg_push_token_um_dono
  after insert or update on public.partner_push_tokens
  for each row when (new.active) execute function public._push_token_um_dono();

drop trigger if exists trg_push_token_um_dono on public.driver_push_tokens;
create trigger trg_push_token_um_dono
  after insert or update on public.driver_push_tokens
  for each row when (new.active) execute function public._push_token_um_dono();

drop trigger if exists trg_push_token_um_dono on public.client_push_tokens;
create trigger trg_push_token_um_dono
  after insert or update on public.client_push_tokens
  for each row when (new.active) execute function public._push_token_um_dono();

drop trigger if exists trg_push_token_um_dono on public.provider_push_tokens;
create trigger trg_push_token_um_dono
  after insert or update on public.provider_push_tokens
  for each row when (new.active) execute function public._push_token_um_dono();

-- ── 2. Sair da conta ─────────────────────────────────────────────────────────
create or replace function public.push_token_sair(p_fcm_token text)
returns integer
language plpgsql
security definer
set search_path to 'public', 'pg_temp'
as $function$
declare
  v_uid uuid := auth.uid();
  v_n integer := 0;
  v_k integer;
begin
  if v_uid is null then
    raise exception 'UNAUTHENTICATED';
  end if;
  if p_fcm_token is null or btrim(p_fcm_token) = '' then
    return 0;
  end if;
  update public.partner_push_tokens set active = false, updated_at = now()
   where fcm_token = p_fcm_token and partner_id = v_uid and active;
  get diagnostics v_k = row_count; v_n := v_n + v_k;
  update public.driver_push_tokens set active = false, updated_at = now()
   where fcm_token = p_fcm_token and user_id = v_uid and active;
  get diagnostics v_k = row_count; v_n := v_n + v_k;
  update public.client_push_tokens set active = false, updated_at = now()
   where fcm_token = p_fcm_token and user_id = v_uid and active;
  get diagnostics v_k = row_count; v_n := v_n + v_k;
  update public.provider_push_tokens set active = false, updated_at = now()
   where fcm_token = p_fcm_token and user_id = v_uid and active;
  get diagnostics v_k = row_count; v_n := v_n + v_k;
  update public.restaurants set fcm_token = null
   where fcm_token = p_fcm_token and (user_ = v_uid or user_id = v_uid);
  return v_n;
end;
$function$;

comment on function public.push_token_sair(text) is
  'fecho-tudo 07/12/2026 (E2): ao terminar sessão a app desliga este aparelho (token FCM) em todos os papéis da conta que sai. Só auth.uid().';

revoke all on function public.push_token_sair(text) from public, anon;
grant execute on function public.push_token_sair(text) to authenticated, service_role;

-- ── 3. Limpeza única (cópia antes; desliga, não apaga) ───────────────────────
create table if not exists public.bkp_push_tokens_um_dono_20261207 (
  tabela       text not null,
  id           uuid not null,
  dono         uuid,
  fcm_token    text,
  last_used_at timestamptz,
  copiado_em   timestamptz not null default now()
);
alter table public.bkp_push_tokens_um_dono_20261207 enable row level security;
revoke all on public.bkp_push_tokens_um_dono_20261207 from anon, authenticated;

with t as (
  select 'partner_push_tokens'::text tabela, id, partner_id dono, fcm_token, last_used_at from public.partner_push_tokens where active
  union all select 'driver_push_tokens', id, user_id, fcm_token, last_used_at from public.driver_push_tokens where active
  union all select 'client_push_tokens', id, user_id, fcm_token, last_used_at from public.client_push_tokens where active
  union all select 'provider_push_tokens', id, user_id, fcm_token, last_used_at from public.provider_push_tokens where active
),
dono_atual as (
  select distinct on (fcm_token) fcm_token, dono
    from t order by fcm_token, last_used_at desc nulls last
)
insert into public.bkp_push_tokens_um_dono_20261207 (tabela, id, dono, fcm_token, last_used_at)
select t.tabela, t.id, t.dono, t.fcm_token, t.last_used_at
  from t join dono_atual d using (fcm_token)
 where t.dono <> d.dono
   and not exists (select 1 from public.bkp_push_tokens_um_dono_20261207 b
                    where b.tabela = t.tabela and b.id = t.id);

update public.partner_push_tokens x set active = false, updated_at = now()
  from public.bkp_push_tokens_um_dono_20261207 b
 where b.tabela = 'partner_push_tokens' and b.id = x.id and x.active;
update public.driver_push_tokens x set active = false, updated_at = now()
  from public.bkp_push_tokens_um_dono_20261207 b
 where b.tabela = 'driver_push_tokens' and b.id = x.id and x.active;
update public.client_push_tokens x set active = false, updated_at = now()
  from public.bkp_push_tokens_um_dono_20261207 b
 where b.tabela = 'client_push_tokens' and b.id = x.id and x.active;
update public.provider_push_tokens x set active = false, updated_at = now()
  from public.bkp_push_tokens_um_dono_20261207 b
 where b.tabela = 'provider_push_tokens' and b.id = x.id and x.active;

-- A migração recusa-se a ficar aplicada se a base não ficar como se promete.
do $verifica$
begin
  if has_function_privilege('anon', 'public.push_token_sair(text)', 'EXECUTE') then
    raise exception 'push_token_sair ficou aberta a anon';
  end if;
  if (select count(*) from pg_trigger where tgname = 'trg_push_token_um_dono' and not tgisinternal) <> 4 then
    raise exception 'faltam gatilhos trg_push_token_um_dono';
  end if;
  if exists (
    with a as (
      select partner_id u, fcm_token from public.partner_push_tokens where active
      union all select user_id, fcm_token from public.driver_push_tokens where active
      union all select user_id, fcm_token from public.client_push_tokens where active
      union all select user_id, fcm_token from public.provider_push_tokens where active)
    select 1 from a group by fcm_token having count(distinct u) > 1) then
    raise exception 'ainda há aparelhos ativos em mais de uma conta';
  end if;
end
$verifica$;
