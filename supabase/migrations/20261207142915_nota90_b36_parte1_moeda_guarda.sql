-- Aplicada em produção a 2026-12-07; ficheiro recuperado de supabase_migrations.schema_migrations pela missão fecho-tudo-2026-12-07
-- Origem: supabase/migrations/PROPOSTA_20261206_nota90_b36_parte1_moeda_guarda.sql (igual ao de produção ignorando comentários e espaços).
-- PROPOSTA · nota-90 B36 · MOEDA DA GUARDA · parte 1 de 2 (tabelas, regras e funções)
-- 06/12/2026 · Claude Code · missão nota-90-2026-12-05
--
-- ISTO MEXE EM PAGAMENTO/DINHEIRO (tokens dos clientes ao balcão das lojas parceiras).
-- Autorização do Danilo: 05/12/2026 10:02 ("Eu autorizo fazer o que mexe com o dinheiro aí").
-- NÃO APLICADA. Aplica a Claude.ai (ordem de 06/12 21:15: sem confirmação a pedir ao Danilo).
--
-- O que faz (tudo NOVO; nada existente muda):
--   * 8 definições em platform_settings (insert ... on conflict do nothing). O interruptor
--     feature_moeda_guarda nasce FALSE: com ele desligado nenhuma função do balcão escreve.
--   * 4 tabelas novas: moeda_lojas (adesão de cada loja), moeda_codigos (o código que muda,
--     mostrado em QR na app do cliente), moeda_movimentos (cada compra ao balcão) e
--     moeda_eventos (auditoria: cada registo, recusa, adesão e anulação). RLS ligada em todas.
--   * Funções novas: moeda_meu_codigo / moeda_codigo_estado (cliente), moeda_parceiro_estado /
--     moeda_parceiro_aderir / moeda_parceiro_registar (parceiro), admin_moeda_painel /
--     admin_moeda_loja / admin_moeda_anular (painel), ajudantes _moeda_*.
--
-- Dinheiro (contas no DINHEIRO.md do bloco):
--   * Ganhar: tokens = ROUND(valor pago em dinheiro × client_token_award_pct) (3 por euro, o mesmo
--     da app), mínimo 1 quando se paga alguma coisa. Pagos pela LOJA no acerto semanal ao valor do
--     token (token_value_cents_x100 = 50 → 0,005 €).
--   * Usar: o cliente autoriza no QR quanto quer descontar; o servidor corta ao máximo de METADE
--     do valor dos tokens que tem (token_balance_max_use_pct = 50), ao valor da compra e aos
--     limites do dia. O Bora devolve à LOJA o desconto no acerto semanal.
--   * Tokens só pelas funções oficiais: add_tokens (dar), consume_tokens (gastar, com o mesmo
--     interruptor interno 'bora.internal_token_consume' que o servidor já usa nos pedidos) e
--     admin_revoke_token_grant (anular). Nenhum UPDATE/INSERT direto em bora_tokens.
--
-- Nada se apaga. Sem REVOKE em coisa que já exista: os únicos "revoke" são em tabelas e funções
-- NOVAS, criadas aqui (no Supabase nascem abertas a anon/authenticated). Idempotente: pode
-- correr duas vezes (create ... if not exists / create or replace / políticas só se não
-- existirem).
--
-- Desfazer: desligar feature_moeda_guarda (para tudo de imediato). Esquema:
-- docs/propostas/nota-90-2026-12-05/b36/REVERTER_b36.sql (não se aplica com as partes).

-- ── 1. Definições (nascem desligadas / com os limites do ESPEC) ────────────────────────
insert into public.platform_settings (key, value, description, category) values
  ('feature_moeda_guarda', 'false'::jsonb,
   'Moeda da Guarda (nota-90 B36, DINHEIRO): o cliente ganha e usa tokens ao balcão das lojas parceiras que aderirem. Desligado: ninguém regista compras ao balcão.', 'moeda_guarda'),
  ('moeda_codigo_validade_seg', '90'::jsonb,
   'Moeda da Guarda: segundos que vale cada código/QR do cliente (depois muda).', 'moeda_guarda'),
  ('moeda_max_compra_cents', '20000'::jsonb,
   'Moeda da Guarda: valor máximo de uma compra ao balcão, em cêntimos (20000 = 200 €).', 'moeda_guarda'),
  ('moeda_max_compras_cliente_loja_dia', '2'::jsonb,
   'Moeda da Guarda: compras ao balcão por cliente, por loja e por dia.', 'moeda_guarda'),
  ('moeda_max_tokens_ganhos_cliente_dia', '600'::jsonb,
   'Moeda da Guarda: tokens que um cliente pode ganhar ao balcão por dia (600 = 3 €).', 'moeda_guarda'),
  ('moeda_max_desconto_cliente_dia_cents', '1000'::jsonb,
   'Moeda da Guarda: desconto máximo com tokens por cliente e por dia, em cêntimos (1000 = 10 €).', 'moeda_guarda'),
  ('moeda_max_desconto_loja_dia_cents', '5000'::jsonb,
   'Moeda da Guarda: desconto máximo com tokens por loja e por dia, em cêntimos (5000 = 50 €).', 'moeda_guarda'),
  ('moeda_max_codigos_errados_hora', '10'::jsonb,
   'Moeda da Guarda: códigos errados por pessoa da loja e por hora antes de bloquear (contra adivinhar códigos).', 'moeda_guarda')
on conflict (key) do nothing;

-- ── 2. Tabelas novas ──────────────────────────────────────────────────────────────────
create table if not exists public.moeda_lojas (
  restaurant_id   text primary key references public.restaurants(id),
  ativo           boolean not null default false,
  bloqueada_admin boolean not null default false,
  max_compra_cents         integer check (max_compra_cents is null or max_compra_cents between 100 and 100000),
  max_desconto_dia_cents   integer check (max_desconto_dia_cents is null or max_desconto_dia_cents between 0 and 100000),
  aderiu_em       timestamptz,
  aderiu_por      uuid,
  saiu_em         timestamptz,
  termos_versao   text,
  atualizado_em   timestamptz not null default now()
);

create table if not exists public.moeda_codigos (
  id                     uuid primary key default gen_random_uuid(),
  user_id                uuid not null,
  codigo                 text not null unique check (codigo ~ '^[A-Z2-9]{8}$'),
  desconto_pedido_cents  integer not null default 0 check (desconto_pedido_cents between 0 and 100000),
  criado_em              timestamptz not null default now(),
  expira_em              timestamptz not null,
  usado_em               timestamptz,
  movimento_id           uuid
);
create index if not exists moeda_codigos_user_idx on public.moeda_codigos (user_id, criado_em desc);

create table if not exists public.moeda_movimentos (
  id                      uuid primary key default gen_random_uuid(),
  restaurant_id           text not null references public.restaurants(id),
  user_id                 uuid not null,          -- o cliente
  registado_por           uuid not null,          -- quem estava ao balcão (dono ou equipa)
  codigo_id               uuid not null unique references public.moeda_codigos(id),
  valor_compra_cents      integer not null check (valor_compra_cents > 0),
  desconto_cents          integer not null default 0 check (desconto_cents >= 0),
  tokens_usados           integer not null default 0 check (tokens_usados >= 0),
  valor_pago_cents        integer not null check (valor_pago_cents >= 0),
  tokens_ganhos           integer not null default 0 check (tokens_ganhos >= 0),
  token_valor_x100        integer not null,       -- valor do token na hora (50 = 0,005 €)
  custo_tokens_ganhos_eur numeric(12,3) not null default 0,  -- a loja paga isto no acerto
  token_ganho_id          uuid,                   -- linha criada por add_tokens
  dia_lisboa              date not null,
  estado                  text not null default 'registado' check (estado in ('registado','anulado')),
  criado_em               timestamptz not null default now(),
  anulado_em              timestamptz,
  anulado_por             uuid,
  motivo_anulacao         text,
  settlement_id           uuid,
  check (desconto_cents <= valor_compra_cents),
  check (valor_pago_cents = valor_compra_cents - desconto_cents)
);
create index if not exists moeda_mov_loja_idx on public.moeda_movimentos (restaurant_id, criado_em);
create index if not exists moeda_mov_cliente_idx on public.moeda_movimentos (user_id, dia_lisboa);

create table if not exists public.moeda_eventos (
  id             bigint generated by default as identity primary key,
  criado_em      timestamptz not null default now(),
  restaurant_id  text,
  ator           uuid,
  tipo           text not null,
  movimento_id   uuid,
  detalhe        jsonb not null default '{}'::jsonb
);
create index if not exists moeda_eventos_ator_idx on public.moeda_eventos (ator, tipo, criado_em);
create index if not exists moeda_eventos_loja_idx on public.moeda_eventos (restaurant_id, criado_em);

alter table public.moeda_lojas      enable row level security;
alter table public.moeda_codigos    enable row level security;
alter table public.moeda_movimentos enable row level security;
alter table public.moeda_eventos    enable row level security;

-- Tabelas NOVAS: fecham-se a anon/authenticated (no Supabase nascem abertas). Leitura só pelas
-- funções; o cliente lê os próprios movimentos e códigos pela política abaixo.
revoke all on table public.moeda_lojas, public.moeda_codigos, public.moeda_movimentos, public.moeda_eventos
  from public, anon, authenticated;
grant select on table public.moeda_codigos to authenticated;
-- O cliente lê as suas compras SEM ver quem da loja as registou ou anulou (registado_por e
-- anulado_por ficam de fora: são pessoas da loja/admin, não do cliente).
grant select (id, restaurant_id, user_id, codigo_id, valor_compra_cents, desconto_cents, tokens_usados,
              valor_pago_cents, tokens_ganhos, token_valor_x100, custo_tokens_ganhos_eur, token_ganho_id,
              dia_lisboa, estado, criado_em, anulado_em, motivo_anulacao, settlement_id)
  on public.moeda_movimentos to authenticated;
grant all on table public.moeda_lojas, public.moeda_codigos, public.moeda_movimentos, public.moeda_eventos to service_role;

do $$ begin
  if not exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'moeda_movimentos'
                  and policyname = 'moeda_movimentos_cliente_ve_os_seus') then
    create policy moeda_movimentos_cliente_ve_os_seus on public.moeda_movimentos
      for select to authenticated using (user_id = auth.uid());
  end if;
  if not exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'moeda_codigos'
                  and policyname = 'moeda_codigos_cliente_ve_os_seus') then
    create policy moeda_codigos_cliente_ve_os_seus on public.moeda_codigos
      for select to authenticated using (user_id = auth.uid());
  end if;
end $$;

-- ── 3. Ajudantes ──────────────────────────────────────────────────────────────────────
create or replace function public._moeda_int(p_key text, p_recurso integer, p_min integer, p_max integer)
returns integer language plpgsql stable security definer set search_path to 'public' as $$
declare v integer;
begin
  begin
    select (value #>> '{}')::integer into v from public.platform_settings where key = p_key;
  exception when others then v := null;
  end;
  if v is null or v < p_min or v > p_max then return p_recurso; end if;
  return v;
end $$;

create or replace function public._moeda_ligada()
returns boolean language sql stable security definer set search_path to 'public' as $$
  select coalesce((select value = 'true'::jsonb or value = '"true"'::jsonb
                     from public.platform_settings where key = 'feature_moeda_guarda'), false)
$$;

-- Valor do token x100 (50 = 0,5 cêntimo). Fora de 1..1000 vale 50 (o de produção a 06/12).
create or replace function public._moeda_token_x100()
returns integer language sql stable security definer set search_path to 'public' as $$
  select public._moeda_int('token_value_cents_x100', 50, 1, 1000)
$$;

-- A pessoa é dona ou está na equipa (qualquer estado menos retirado) desta loja?
-- Serve para a regra "o parceiro não regista compras na própria conta".
create or replace function public._moeda_e_da_loja(p_restaurant_id text, p_user uuid)
returns boolean language sql stable security definer set search_path to 'public' as $$
  select exists (select 1 from public.restaurants r
                  where r.id = p_restaurant_id and (r.user_ = p_user or r.user_id = p_user))
      or exists (select 1 from public.restaurant_members m
                  where m.restaurant_id = p_restaurant_id and m.user_id = p_user
                    and m.estado <> 'retirado')
$$;

-- Máximo de desconto (cêntimos) que METADE do valor dos tokens dá. floor: nunca passa a metade.
create or replace function public._moeda_metade_cents(p_saldo_tokens integer)
returns integer language sql stable security definer set search_path to 'public' as $$
  select floor(greatest(coalesce(p_saldo_tokens, 0), 0)::numeric * public._moeda_token_x100() / 100.0
               * public._moeda_int('token_balance_max_use_pct', 50, 0, 100) / 100.0)::integer
$$;

-- Tokens precisos para um desconto em cêntimos (ceil: o cliente nunca paga menos do que gastou).
create or replace function public._moeda_tokens_do_desconto(p_desconto_cents integer)
returns integer language sql stable security definer set search_path to 'public' as $$
  select ceil(greatest(coalesce(p_desconto_cents, 0), 0)::numeric * 100.0 / public._moeda_token_x100())::integer
$$;

-- Tokens ganhos sobre o valor pago em dinheiro: ROUND(euros × 3), mínimo 1 quando há pagamento.
create or replace function public._moeda_tokens_ganhos(p_valor_pago_cents integer)
returns integer language sql stable security definer set search_path to 'public' as $$
  select case when coalesce(p_valor_pago_cents, 0) <= 0 then 0
              else greatest(1, round(p_valor_pago_cents / 100.0
                                     * public._moeda_int('client_token_award_pct', 3, 0, 100))::integer) end
$$;

create or replace function public._moeda_evento(p_loja text, p_tipo text, p_mov uuid, p_detalhe jsonb)
returns void language sql security definer set search_path to 'public' as $$
  insert into public.moeda_eventos (restaurant_id, ator, tipo, movimento_id, detalhe)
  values (p_loja, auth.uid(), p_tipo, p_mov, coalesce(p_detalhe, '{}'::jsonb));
$$;

-- ── 4. Cliente: o código que muda (vai no QR) ─────────────────────────────────────────
-- p_desconto_cents = quanto o cliente QUER descontar nesta compra (0 = só ganhar). O servidor
-- guarda o que o cliente autorizou; o corte final (metade do saldo, valor da compra, limites)
-- faz-se no registo. Pedir um código novo anula os códigos anteriores ainda por usar.
create or replace function public.moeda_meu_codigo(p_desconto_cents integer default 0)
returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare
  v_uid      uuid := auth.uid();
  v_saldo    integer;
  v_metade   integer;
  v_dia      date := (now() at time zone 'Europe/Lisbon')::date;
  v_usado_dia integer;
  v_max_dia  integer := public._moeda_int('moeda_max_desconto_cliente_dia_cents', 1000, 0, 100000);
  v_valid    integer := public._moeda_int('moeda_codigo_validade_seg', 90, 30, 600);
  v_pedido   integer;
  v_codigo   text;
  v_id       uuid;
  v_alf      constant text := 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  v_b        bytea;
  v_tent     integer := 0;
begin
  if v_uid is null then return jsonb_build_object('ok', false, 'motivo', 'sem_sessao'); end if;
  if not public._moeda_ligada() then return jsonb_build_object('ok', false, 'motivo', 'desligado'); end if;

  v_saldo  := public.get_user_tokens(v_uid);     -- o próprio: passa no porteiro da função
  v_metade := public._moeda_metade_cents(v_saldo);
  select coalesce(sum(desconto_cents), 0) into v_usado_dia
    from public.moeda_movimentos where user_id = v_uid and dia_lisboa = v_dia and estado = 'registado';
  v_pedido := least(greatest(coalesce(p_desconto_cents, 0), 0), v_metade, greatest(v_max_dia - v_usado_dia, 0));

  -- Os códigos anteriores por usar deixam de valer.
  update public.moeda_codigos set expira_em = least(expira_em, now())
   where user_id = v_uid and usado_em is null and expira_em > now();

  loop
    v_tent := v_tent + 1;
    v_b := decode(replace(gen_random_uuid()::text, '-', ''), 'hex');
    -- bytes 0-5 e 10-11 do uuid v4 são aleatórios (o 6 e o 8 levam a versão/variante).
    v_codigo := '';
    for i in 0..7 loop
      v_codigo := v_codigo || substr(v_alf, (get_byte(v_b, (array[0,1,2,3,4,5,10,11])[i + 1]) % 32) + 1, 1);
    end loop;
    begin
      insert into public.moeda_codigos (user_id, codigo, desconto_pedido_cents, expira_em)
      values (v_uid, v_codigo, v_pedido, now() + make_interval(secs => v_valid))
      returning id into v_id;
      exit;
    exception when unique_violation then
      if v_tent >= 5 then raise; end if;
    end;
  end loop;

  return jsonb_build_object(
    'ok', true, 'codigo_id', v_id, 'codigo', v_codigo,
    'expira_em', now() + make_interval(secs => v_valid), 'validade_seg', v_valid,
    'saldo_tokens', v_saldo, 'desconto_max_cents', v_metade,
    'desconto_autorizado_cents', v_pedido,
    'desconto_restante_hoje_cents', greatest(v_max_dia - v_usado_dia, 0));
end $$;

-- O cliente vê se a loja já leu o código (a app pergunta enquanto o QR está aberto).
create or replace function public.moeda_codigo_estado(p_codigo_id uuid)
returns jsonb language sql stable security definer set search_path to 'public' as $$
  select coalesce((
    select jsonb_build_object(
      'ok', true, 'usado', c.usado_em is not null, 'expirado', c.usado_em is null and c.expira_em <= now(),
      'loja', r.name, 'valor_compra_cents', m.valor_compra_cents, 'desconto_cents', m.desconto_cents,
      'valor_pago_cents', m.valor_pago_cents, 'tokens_usados', m.tokens_usados, 'tokens_ganhos', m.tokens_ganhos)
      from public.moeda_codigos c
      left join public.moeda_movimentos m on m.id = c.movimento_id
      left join public.restaurants r on r.id = m.restaurant_id
     where c.id = p_codigo_id and c.user_id = auth.uid()),
    jsonb_build_object('ok', false, 'motivo', 'nao_existe'))
$$;

-- ── 5. Parceiro ───────────────────────────────────────────────────────────────────────
-- Aderir / sair. Só quem pode ver o dinheiro da loja (dono ou equipa com pode_dinheiro) e só
-- lojas parceiras. Bloqueada pelo admin: não volta a aderir sozinha.
create or replace function public.moeda_parceiro_aderir(p_restaurant_id text, p_aderir boolean)
returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare v_loja public.moeda_lojas%rowtype;
begin
  if auth.uid() is null then return jsonb_build_object('ok', false, 'motivo', 'sem_sessao'); end if;
  if not public._moeda_ligada() then return jsonb_build_object('ok', false, 'motivo', 'desligado'); end if;
  if not public.equipa_pode(p_restaurant_id, 'dinheiro') then
    return jsonb_build_object('ok', false, 'motivo', 'sem_permissao');
  end if;
  if not exists (select 1 from public.restaurants where id = p_restaurant_id and coalesce(is_partner, false)) then
    return jsonb_build_object('ok', false, 'motivo', 'so_lojas_parceiras');
  end if;
  select * into v_loja from public.moeda_lojas where restaurant_id = p_restaurant_id;
  if found and v_loja.bloqueada_admin and coalesce(p_aderir, false) then
    return jsonb_build_object('ok', false, 'motivo', 'bloqueada_admin');
  end if;
  insert into public.moeda_lojas as l (restaurant_id, ativo, aderiu_em, aderiu_por, termos_versao, atualizado_em)
  values (p_restaurant_id, coalesce(p_aderir, false),
          case when p_aderir then now() end, case when p_aderir then auth.uid() end,
          case when p_aderir then 'b36-2026-12-06' end, now())
  on conflict (restaurant_id) do update
    set ativo = excluded.ativo,
        aderiu_em = case when excluded.ativo then now() else l.aderiu_em end,
        aderiu_por = case when excluded.ativo then auth.uid() else l.aderiu_por end,
        termos_versao = case when excluded.ativo then excluded.termos_versao else l.termos_versao end,
        saiu_em = case when excluded.ativo then null else now() end,
        atualizado_em = now();
  perform public._moeda_evento(p_restaurant_id, case when p_aderir then 'aderiu' else 'saiu' end, null, '{}'::jsonb);
  return jsonb_build_object('ok', true, 'ativo', coalesce(p_aderir, false));
end $$;

-- Registar uma compra ao balcão. Quem regista: dono ou equipa com pode_pedidos. Nunca lança
-- erro de negócio: devolve {ok:false, motivo} e deixa a recusa na auditoria.
create or replace function public.moeda_parceiro_registar(
  p_restaurant_id text, p_codigo text, p_valor_compra_cents integer, p_usar_desconto boolean default true)
returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare
  v_uid       uuid := auth.uid();
  v_codigo    text := upper(regexp_replace(coalesce(p_codigo, ''), '[^A-Za-z0-9]', '', 'g'));
  v_c         public.moeda_codigos%rowtype;
  v_loja      public.moeda_lojas%rowtype;
  v_dia       date := (now() at time zone 'Europe/Lisbon')::date;
  v_x100      integer := public._moeda_token_x100();
  v_max_compra integer;
  v_max_cli_loja integer := public._moeda_int('moeda_max_compras_cliente_loja_dia', 2, 1, 50);
  v_max_ganhos integer := public._moeda_int('moeda_max_tokens_ganhos_cliente_dia', 600, 0, 100000);
  v_max_desc_cli integer := public._moeda_int('moeda_max_desconto_cliente_dia_cents', 1000, 0, 100000);
  v_max_desc_loja integer;
  v_max_erros integer := public._moeda_int('moeda_max_codigos_errados_hora', 10, 1, 1000);
  v_erros     integer;
  v_n_hoje    integer;
  v_ganhos_hoje integer;
  v_desc_cli_hoje integer;
  v_desc_loja_hoje integer;
  v_saldo     integer;
  v_desconto  integer := 0;
  v_tok_usados integer := 0;
  v_pago      integer;
  v_ganhos    integer;
  v_ok        boolean;
  v_mov       uuid := gen_random_uuid();
  v_tok_id    uuid;
  v_recusa    text;
begin
  if v_uid is null then return jsonb_build_object('ok', false, 'motivo', 'sem_sessao'); end if;
  if not public._moeda_ligada() then return jsonb_build_object('ok', false, 'motivo', 'desligado'); end if;
  if not public.equipa_pode(p_restaurant_id, 'pedidos') then
    return jsonb_build_object('ok', false, 'motivo', 'sem_permissao');
  end if;

  select * into v_loja from public.moeda_lojas where restaurant_id = p_restaurant_id;
  if not found or not v_loja.ativo or v_loja.bloqueada_admin then
    perform public._moeda_evento(p_restaurant_id, 'recusa', null, jsonb_build_object('motivo', 'loja_nao_aderiu'));
    return jsonb_build_object('ok', false, 'motivo', 'loja_nao_aderiu');
  end if;

  -- Contra adivinhar códigos: N códigos errados por hora e por pessoa da loja.
  select count(*) into v_erros from public.moeda_eventos
   where ator = v_uid and tipo = 'codigo_errado' and criado_em > now() - interval '1 hour';
  if v_erros >= v_max_erros then
    perform public._moeda_evento(p_restaurant_id, 'recusa', null, jsonb_build_object('motivo', 'demasiados_codigos_errados'));
    return jsonb_build_object('ok', false, 'motivo', 'demasiados_codigos_errados');
  end if;

  select * into v_c from public.moeda_codigos where codigo = v_codigo for update;
  -- (o "found" guarda-se já: o perform seguinte muda-o)
  v_recusa := case when not found then 'codigo_invalido'
                   when v_c.usado_em is not null then 'codigo_ja_usado'
                   when v_c.expira_em <= now() then 'codigo_expirado' end;
  if v_recusa is not null then
    perform public._moeda_evento(p_restaurant_id, 'codigo_errado', null,
      jsonb_build_object('motivo', case v_recusa when 'codigo_invalido' then 'nao_existe'
                                                 when 'codigo_ja_usado' then 'ja_usado' else 'expirado' end));
    return jsonb_build_object('ok', false, 'motivo', v_recusa);
  end if;

  -- O parceiro não regista compras na própria conta (nem a do dono nem a da equipa).
  if v_c.user_id = v_uid or public._moeda_e_da_loja(p_restaurant_id, v_c.user_id) then
    perform public._moeda_evento(p_restaurant_id, 'recusa', null, jsonb_build_object('motivo', 'conta_da_propria_loja'));
    return jsonb_build_object('ok', false, 'motivo', 'conta_da_propria_loja');
  end if;

  v_max_compra := coalesce(v_loja.max_compra_cents, public._moeda_int('moeda_max_compra_cents', 20000, 100, 100000));
  if coalesce(p_valor_compra_cents, 0) <= 0 or p_valor_compra_cents > v_max_compra then
    perform public._moeda_evento(p_restaurant_id, 'recusa', null,
      jsonb_build_object('motivo', 'valor_invalido', 'valor_cents', p_valor_compra_cents, 'max_cents', v_max_compra));
    return jsonb_build_object('ok', false, 'motivo', 'valor_invalido', 'max_compra_cents', v_max_compra);
  end if;

  -- Uma de cada vez por cliente e por loja (os limites do dia contam certo com dois balcões).
  perform pg_advisory_xact_lock(hashtext('moeda-cliente:' || v_c.user_id::text));
  perform pg_advisory_xact_lock(hashtext('moeda-loja:' || p_restaurant_id));

  select count(*) filter (where restaurant_id = p_restaurant_id),
         coalesce(sum(tokens_ganhos), 0), coalesce(sum(desconto_cents), 0)
    into v_n_hoje, v_ganhos_hoje, v_desc_cli_hoje
    from public.moeda_movimentos
   where user_id = v_c.user_id and dia_lisboa = v_dia and estado = 'registado';
  if v_n_hoje >= v_max_cli_loja then
    perform public._moeda_evento(p_restaurant_id, 'recusa', null, jsonb_build_object('motivo', 'limite_compras_dia'));
    return jsonb_build_object('ok', false, 'motivo', 'limite_compras_dia');
  end if;

  v_max_desc_loja := coalesce(v_loja.max_desconto_dia_cents,
                              public._moeda_int('moeda_max_desconto_loja_dia_cents', 5000, 0, 100000));
  select coalesce(sum(desconto_cents), 0) into v_desc_loja_hoje
    from public.moeda_movimentos
   where restaurant_id = p_restaurant_id and dia_lisboa = v_dia and estado = 'registado';

  -- Saldo do CLIENTE: o porteiro de get_user_tokens/consume_tokens deixa passar com o
  -- interruptor interno do servidor (o mesmo que consumir_tokens_do_pedido usa). Desliga-se logo.
  perform set_config('bora.internal_token_consume', 'on', true);
  v_saldo := public.get_user_tokens(v_c.user_id);

  if coalesce(p_usar_desconto, true) and v_c.desconto_pedido_cents > 0 then
    v_desconto := least(v_c.desconto_pedido_cents,
                        public._moeda_metade_cents(v_saldo),
                        p_valor_compra_cents,
                        greatest(v_max_desc_cli - v_desc_cli_hoje, 0),
                        greatest(v_max_desc_loja - v_desc_loja_hoje, 0));
    v_tok_usados := public._moeda_tokens_do_desconto(v_desconto);
    -- ceil pode passar a metade num valor de token que não divide: corta um cêntimo de cada vez.
    while v_desconto > 0 and v_tok_usados * v_x100 > floor(v_saldo * public._moeda_int('token_balance_max_use_pct', 50, 0, 100) / 100.0) * v_x100 loop
      v_desconto := v_desconto - 1;
      v_tok_usados := public._moeda_tokens_do_desconto(v_desconto);
    end loop;
  end if;

  if v_tok_usados > 0 then
    v_ok := public.consume_tokens(v_c.user_id, v_tok_usados);
    if not coalesce(v_ok, false) then
      perform set_config('bora.internal_token_consume', '', true);
      perform public._moeda_evento(p_restaurant_id, 'recusa', null, jsonb_build_object('motivo', 'saldo_mudou'));
      return jsonb_build_object('ok', false, 'motivo', 'saldo_mudou');
    end if;
  end if;
  perform set_config('bora.internal_token_consume', '', true);

  v_pago   := p_valor_compra_cents - v_desconto;
  v_ganhos := least(public._moeda_tokens_ganhos(v_pago), greatest(v_max_ganhos - v_ganhos_hoje, 0));

  insert into public.moeda_movimentos (
    id, restaurant_id, user_id, registado_por, codigo_id, valor_compra_cents, desconto_cents,
    tokens_usados, valor_pago_cents, tokens_ganhos, token_valor_x100, custo_tokens_ganhos_eur, dia_lisboa)
  values (
    v_mov, p_restaurant_id, v_c.user_id, v_uid, v_c.id, p_valor_compra_cents, v_desconto,
    v_tok_usados, v_pago, v_ganhos, v_x100, round(v_ganhos * v_x100 / 10000.0, 3), v_dia);

  if v_ganhos > 0 then
    -- Função oficial dos tokens (60 dias). Chave única 'moeda-guarda-<movimento>': nunca dá duas vezes.
    v_tok_id := public.add_tokens(v_c.user_id, 'client', v_ganhos, 'moeda-guarda-' || v_mov::text);
    update public.moeda_movimentos set token_ganho_id = v_tok_id where id = v_mov;
  end if;

  update public.moeda_codigos set usado_em = now(), movimento_id = v_mov where id = v_c.id;

  perform public._moeda_evento(p_restaurant_id, 'registo', v_mov, jsonb_build_object(
    'valor_compra_cents', p_valor_compra_cents, 'desconto_cents', v_desconto, 'tokens_usados', v_tok_usados,
    'tokens_ganhos', v_ganhos, 'desconto_pedido_cents', v_c.desconto_pedido_cents));

  return jsonb_build_object(
    'ok', true, 'movimento_id', v_mov,
    'valor_compra_cents', p_valor_compra_cents, 'desconto_cents', v_desconto,
    'a_pagar_cents', v_pago, 'tokens_usados', v_tok_usados, 'tokens_ganhos', v_ganhos,
    'desconto_pedido_cents', v_c.desconto_pedido_cents);
end $$;

-- Anular uma compra mal registada: SÓ o admin (retirar os tokens ganhos é pela função oficial
-- admin_revoke_token_grant, que só o admin pode chamar). A loja pede ao suporte. Recusa se o
-- acerto dessa semana já foi pago ou se o cliente já gastou os tokens ganhos. Se o acerto da
-- semana já estava guardado (pendente), volta a fazer a conta dele na hora, para não se pagar
-- à loja o desconto de uma compra anulada.
create or replace function public._moeda_anular(p_mov uuid, p_motivo text)
returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare
  v_m public.moeda_movimentos%rowtype;
  v_usado boolean;
  v_pago boolean;
begin
  if p_motivo is null or length(btrim(p_motivo)) < 3 then
    return jsonb_build_object('ok', false, 'motivo', 'motivo_obrigatorio');
  end if;
  select * into v_m from public.moeda_movimentos where id = p_mov for update;
  if not found then return jsonb_build_object('ok', false, 'motivo', 'nao_existe'); end if;
  if v_m.estado <> 'registado' then return jsonb_build_object('ok', false, 'motivo', 'ja_anulado'); end if;
  select exists (select 1 from public.partner_weekly_settlements s
                  where s.id = v_m.settlement_id and s.status in ('paid','received')) into v_pago;
  if v_pago then return jsonb_build_object('ok', false, 'motivo', 'acerto_ja_pago'); end if;

  if v_m.token_ganho_id is not null then
    select is_used into v_usado from public.bora_tokens where id = v_m.token_ganho_id;
    if coalesce(v_usado, true) then
      return jsonb_build_object('ok', false, 'motivo', 'tokens_ganhos_ja_gastos');
    end if;
    perform public.admin_revoke_token_grant(v_m.token_ganho_id, 'Moeda da Guarda: anulada - ' || btrim(p_motivo));
  end if;

  if v_m.tokens_usados > 0 then
    perform public.add_tokens(v_m.user_id, 'client', v_m.tokens_usados, 'moeda-guarda-devolve-' || v_m.id::text);
  end if;

  update public.moeda_movimentos
     set estado = 'anulado', anulado_em = now(), anulado_por = auth.uid(), motivo_anulacao = btrim(p_motivo)
   where id = p_mov;
  if v_m.settlement_id is not null then
    perform public.compute_partner_weekly_settlement(
      v_m.restaurant_id,
      (select s.week_start_at from public.partner_weekly_settlements s where s.id = v_m.settlement_id),
      true);
  end if;
  perform public._moeda_evento(v_m.restaurant_id, 'anulado', p_mov,
    jsonb_build_object('motivo', btrim(p_motivo), 'tokens_devolvidos', v_m.tokens_usados,
                       'tokens_retirados', v_m.tokens_ganhos));
  return jsonb_build_object('ok', true, 'tokens_devolvidos', v_m.tokens_usados, 'tokens_retirados', v_m.tokens_ganhos);
end $$;

-- O que a loja vê: adesão, limites, hoje e (com pode_dinheiro) a semana e as últimas compras.
-- Nunca mostra quem é o cliente nem o saldo dele.
create or replace function public.moeda_parceiro_estado(p_restaurant_id text)
returns jsonb language plpgsql stable security definer set search_path to 'public' as $$
declare
  v_loja public.moeda_lojas%rowtype;
  v_dinheiro boolean;
  v_dia date := (now() at time zone 'Europe/Lisbon')::date;
  v_b record;
  v_hoje jsonb;
  v_semana jsonb;
  v_ult jsonb;
begin
  if auth.uid() is null then return jsonb_build_object('ok', false, 'motivo', 'sem_sessao'); end if;
  if not public.equipa_pode(p_restaurant_id, 'pedidos') and not public.equipa_pode(p_restaurant_id, 'dinheiro') then
    return jsonb_build_object('ok', false, 'motivo', 'sem_permissao');
  end if;
  v_dinheiro := public.equipa_pode(p_restaurant_id, 'dinheiro');
  select * into v_loja from public.moeda_lojas where restaurant_id = p_restaurant_id;
  select * into v_b from public.driver_settlement_week_bounds(now());

  select jsonb_build_object('compras', count(*), 'vendas_cents', coalesce(sum(valor_compra_cents), 0),
                            'desconto_cents', coalesce(sum(desconto_cents), 0),
                            'tokens_ganhos', coalesce(sum(tokens_ganhos), 0))
    into v_hoje from public.moeda_movimentos
   where restaurant_id = p_restaurant_id and dia_lisboa = v_dia and estado = 'registado';

  if v_dinheiro then
    select jsonb_build_object(
             'compras', count(*),
             'custo_tokens_ganhos_eur', round(coalesce(sum(custo_tokens_ganhos_eur), 0), 2),
             'desconto_a_receber_eur', round(coalesce(sum(desconto_cents), 0) / 100.0, 2),
             'saldo_eur', round(coalesce(sum(desconto_cents), 0) / 100.0, 2) - round(coalesce(sum(custo_tokens_ganhos_eur), 0), 2))
      into v_semana from public.moeda_movimentos
     where restaurant_id = p_restaurant_id and estado = 'registado'
       and criado_em >= v_b.week_start and criado_em <= v_b.week_end;
    select coalesce(jsonb_agg(x order by x->>'criado_em' desc), '[]'::jsonb) into v_ult from (
      select jsonb_build_object('id', id, 'criado_em', criado_em, 'valor_compra_cents', valor_compra_cents,
                                'desconto_cents', desconto_cents, 'tokens_ganhos', tokens_ganhos, 'estado', estado) x
        from public.moeda_movimentos where restaurant_id = p_restaurant_id
       order by criado_em desc limit 20) t;
  end if;

  return jsonb_build_object(
    'ok', true, 'ligado', public._moeda_ligada(),
    'aderiu', coalesce(v_loja.ativo, false), 'bloqueada_admin', coalesce(v_loja.bloqueada_admin, false),
    'pode_dinheiro', v_dinheiro,
    'max_compra_cents', coalesce(v_loja.max_compra_cents, public._moeda_int('moeda_max_compra_cents', 20000, 100, 100000)),
    'max_desconto_dia_cents', coalesce(v_loja.max_desconto_dia_cents, public._moeda_int('moeda_max_desconto_loja_dia_cents', 5000, 0, 100000)),
    'tokens_por_euro', public._moeda_int('client_token_award_pct', 3, 0, 100),
    'token_valor_x100', public._moeda_token_x100(),
    'hoje', v_hoje, 'semana', v_semana, 'ultimas', coalesce(v_ult, '[]'::jsonb));
end $$;

-- ── 6. Painel admin (PT-BR na app; aqui só dados) ─────────────────────────────────────
create or replace function public.admin_moeda_painel(p_desde date default null, p_ate date default null)
returns jsonb language plpgsql stable security definer set search_path to 'public' as $$
declare
  v_desde date := coalesce(p_desde, (now() at time zone 'Europe/Lisbon')::date - 6);
  v_ate   date := coalesce(p_ate, (now() at time zone 'Europe/Lisbon')::date);
  v_res jsonb;
begin
  if not public.is_admin() then raise exception 'admin_required' using errcode = '42501'; end if;
  select jsonb_build_object(
    'ok', true, 'ligado', public._moeda_ligada(), 'desde', v_desde, 'ate', v_ate,
    'token_valor_x100', public._moeda_token_x100(),
    'definicoes', (select coalesce(jsonb_object_agg(key, value), '{}'::jsonb)
                     from public.platform_settings where category = 'moeda_guarda'),
    'totais', (select jsonb_build_object(
        'compras', count(*), 'vendas_cents', coalesce(sum(valor_compra_cents), 0),
        'desconto_cents', coalesce(sum(desconto_cents), 0),
        'tokens_usados', coalesce(sum(tokens_usados), 0), 'tokens_ganhos', coalesce(sum(tokens_ganhos), 0),
        'bora_paga_lojas_eur', round(coalesce(sum(desconto_cents), 0) / 100.0, 2),
        'lojas_pagam_bora_eur', round(coalesce(sum(custo_tokens_ganhos_eur), 0), 2))
      from public.moeda_movimentos where estado = 'registado' and dia_lisboa between v_desde and v_ate),
    'lojas', (select coalesce(jsonb_agg(jsonb_build_object(
        'restaurant_id', l.restaurant_id, 'nome', r.name, 'ativo', l.ativo, 'bloqueada_admin', l.bloqueada_admin,
        'max_compra_cents', l.max_compra_cents, 'max_desconto_dia_cents', l.max_desconto_dia_cents,
        'aderiu_em', l.aderiu_em, 'saiu_em', l.saiu_em,
        'compras', (select count(*) from public.moeda_movimentos m where m.restaurant_id = l.restaurant_id
                      and m.estado = 'registado' and m.dia_lisboa between v_desde and v_ate)) order by r.name), '[]'::jsonb)
      from public.moeda_lojas l join public.restaurants r on r.id = l.restaurant_id),
    'movimentos', (select coalesce(jsonb_agg(x order by x->>'criado_em' desc), '[]'::jsonb) from (
        select jsonb_build_object('id', m.id, 'criado_em', m.criado_em, 'restaurant_id', m.restaurant_id,
          'loja', r.name, 'user_id', m.user_id, 'registado_por', m.registado_por,
          'valor_compra_cents', m.valor_compra_cents, 'desconto_cents', m.desconto_cents,
          'tokens_usados', m.tokens_usados, 'valor_pago_cents', m.valor_pago_cents,
          'tokens_ganhos', m.tokens_ganhos, 'custo_tokens_ganhos_eur', m.custo_tokens_ganhos_eur,
          'estado', m.estado, 'motivo_anulacao', m.motivo_anulacao, 'settlement_id', m.settlement_id) x
          from public.moeda_movimentos m join public.restaurants r on r.id = m.restaurant_id
         where m.dia_lisboa between v_desde and v_ate
         order by m.criado_em desc limit 500) t),
    'recusas', (select coalesce(jsonb_object_agg(motivo, n), '{}'::jsonb) from (
        select coalesce(detalhe->>'motivo', tipo) motivo, count(*) n from public.moeda_eventos
         where tipo in ('recusa','codigo_errado')
           and (criado_em at time zone 'Europe/Lisbon')::date between v_desde and v_ate
         group by 1) t)
  ) into v_res;
  return v_res;
end $$;

-- O admin desliga uma loja, bloqueia-a, volta a ligar uma que já aderiu ou muda os limites dela (null = o geral).
create or replace function public.admin_moeda_loja(
  p_restaurant_id text, p_ativo boolean, p_bloqueada boolean,
  p_max_compra_cents integer default null, p_max_desconto_dia_cents integer default null)
returns jsonb language plpgsql security definer set search_path to 'public' as $$
begin
  if not public.is_admin() then raise exception 'admin_required' using errcode = '42501'; end if;
  if not exists (select 1 from public.restaurants where id = p_restaurant_id) then
    return jsonb_build_object('ok', false, 'motivo', 'nao_existe');
  end if;
  if coalesce(p_ativo, false) and not exists (select 1 from public.restaurants
                                               where id = p_restaurant_id and coalesce(is_partner, false)) then
    return jsonb_build_object('ok', false, 'motivo', 'so_lojas_parceiras');
  end if;
  -- A adesão é da loja (moeda_parceiro_aderir, com os termos). O admin só volta a ligar uma loja
  -- que já aceitou os termos; nunca liga uma que não aderiu (pagaria tokens sem ter aceitado).
  if coalesce(p_ativo, false) and not exists (select 1 from public.moeda_lojas
                                               where restaurant_id = p_restaurant_id and termos_versao is not null) then
    return jsonb_build_object('ok', false, 'motivo', 'loja_nao_aderiu');
  end if;
  insert into public.moeda_lojas as l (restaurant_id, ativo, bloqueada_admin, max_compra_cents,
                                       max_desconto_dia_cents, atualizado_em)
  values (p_restaurant_id, false,
          coalesce(p_bloqueada, false), p_max_compra_cents, p_max_desconto_dia_cents, now())
  on conflict (restaurant_id) do update
    set ativo = coalesce(p_ativo, l.ativo) and not coalesce(p_bloqueada, l.bloqueada_admin),
        bloqueada_admin = coalesce(p_bloqueada, l.bloqueada_admin),
        max_compra_cents = p_max_compra_cents,
        max_desconto_dia_cents = p_max_desconto_dia_cents,
        saiu_em = case when coalesce(p_ativo, l.ativo) and not coalesce(p_bloqueada, l.bloqueada_admin) then null else coalesce(l.saiu_em, now()) end,
        atualizado_em = now();
  perform public._moeda_evento(p_restaurant_id, 'admin_loja', null, jsonb_build_object(
    'ativo', p_ativo, 'bloqueada', p_bloqueada, 'max_compra_cents', p_max_compra_cents,
    'max_desconto_dia_cents', p_max_desconto_dia_cents));
  return jsonb_build_object('ok', true);
end $$;

create or replace function public.admin_moeda_anular(p_movimento_id uuid, p_motivo text)
returns jsonb language plpgsql security definer set search_path to 'public' as $$
begin
  if not public.is_admin() then raise exception 'admin_required' using errcode = '42501'; end if;
  return public._moeda_anular(p_movimento_id, p_motivo);
end $$;

-- ── 7. Permissões das funções NOVAS ───────────────────────────────────────────────────
-- (no Supabase nascem abertas a anon/authenticated; fecha-se aqui o que é só do servidor)
revoke all on function public._moeda_int(text, integer, integer, integer) from public, anon, authenticated;
revoke all on function public._moeda_ligada() from public, anon, authenticated;
revoke all on function public._moeda_token_x100() from public, anon, authenticated;
revoke all on function public._moeda_e_da_loja(text, uuid) from public, anon, authenticated;
revoke all on function public._moeda_metade_cents(integer) from public, anon, authenticated;
revoke all on function public._moeda_tokens_do_desconto(integer) from public, anon, authenticated;
revoke all on function public._moeda_tokens_ganhos(integer) from public, anon, authenticated;
revoke all on function public._moeda_evento(text, text, uuid, jsonb) from public, anon, authenticated;
revoke all on function public._moeda_anular(uuid, text) from public, anon, authenticated;
revoke all on function public.moeda_meu_codigo(integer) from public, anon;
revoke all on function public.moeda_codigo_estado(uuid) from public, anon;
revoke all on function public.moeda_parceiro_aderir(text, boolean) from public, anon;
revoke all on function public.moeda_parceiro_registar(text, text, integer, boolean) from public, anon;
revoke all on function public.moeda_parceiro_estado(text) from public, anon;
revoke all on function public.admin_moeda_painel(date, date) from public, anon;
revoke all on function public.admin_moeda_loja(text, boolean, boolean, integer, integer) from public, anon;
revoke all on function public.admin_moeda_anular(uuid, text) from public, anon;
grant execute on function public.moeda_meu_codigo(integer) to authenticated;
grant execute on function public.moeda_codigo_estado(uuid) to authenticated;
grant execute on function public.moeda_parceiro_aderir(text, boolean) to authenticated;
grant execute on function public.moeda_parceiro_registar(text, text, integer, boolean) to authenticated;
grant execute on function public.moeda_parceiro_estado(text) to authenticated;
grant execute on function public.admin_moeda_painel(date, date) to authenticated;
grant execute on function public.admin_moeda_loja(text, boolean, boolean, integer, integer) to authenticated;
grant execute on function public.admin_moeda_anular(uuid, text) to authenticated;
