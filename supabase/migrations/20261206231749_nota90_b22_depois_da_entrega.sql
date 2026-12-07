-- Aplicada em produção a 2026-12-06; ficheiro recuperado de supabase_migrations.schema_migrations pela missão fecho-tudo-2026-12-07
-- Origem: supabase/migrations/PROPOSTA_20261206_nota90_b22_depois_da_entrega.sql (texto igual ao de produção).
-- =============================================================================
-- PROPOSTA · nota-90 B22 "Depois da entrega" (06/12/2026). NÃO APLICADA EM PRODUÇÃO.
--
-- ⚠️ ISTO MEXE EM PAGAMENTO/DINHEIRO (cupões pagos pela loja, descontados no acerto
-- semanal). Está tudo pronto e provado na base local — só se aplica com o "autorizo" do
-- Danilo, com data. Até lá tudo nasce DESLIGADO.
--
-- O que faz:
--   1. AGRADECER: a loja manda uma mensagem de agradecimento ao cliente de um pedido
--      ENTREGUE (até agradecer_prazo_dias dias depois; uma por pedido; máximo
--      agradecer_max_por_dia por loja em 24 h). Chega ao cliente nas notificações da app
--      (in_app_notifications, kind 'agradecimento_loja'). Não mexe em dinheiro.
--      Interruptor: feature_agradecer_cliente (nasce false).
--   2. CUPÕES DA LOJA: a loja cria um cupão (valor fixo ou %, pedido mínimo, validade) para
--      quem JÁ COMPROU nela nos últimos N dias. Cada cliente recebe o seu cupão pessoal e uma
--      notificação (kind 'cupao_loja'). A loja nunca vê quem são: só quantos.
--      Interruptor: feature_cupoes_loja (nasce false).
--   3. QUEM PAGA (a conta, cupão C em cêntimos):
--        cliente  paga  total − C
--        loja     recebe parte_da_loja − C   (linha NEGATIVA na tabela nova cupoes_loja_razao)
--        Bora     igual (comissão e taxas não mudam)
--        estafeta igual
--      Igual ao cartão de fidelidade (PROPOSTA_20261205_cartao_fidelidade_b4_pagamento.sql),
--      que já está em produção e foi o molde.
--   4. ACERTO SEMANAL (aditivo): coluna nova partner_weekly_settlements.cupoes_loja_total e
--      um remendo por âncoras ao compute_partner_weekly_settlement que SOMA as linhas da
--      cupoes_loja_razao (negativas) ao líquido, ao lado da embalagem e do cartão de fidelidade.
--      Nada do que lá está é tirado nem mudado. Razão próprio: só se ACRESCENTA.
--      Versão SEM DROP (06/12/2026 21:15): ledger_entries e a sua restrição de tipos NÃO são
--      tocados (antes trocava-se a ledger_entries_type_check, o que pedia um DROP CONSTRAINT).
--      post_order_to_ledger e apply_order_financial_split NÃO são tocados.
--
-- O que NÃO está aqui (POR-DECIDIR.md do bloco, com o desenho exato e âncoras conferidas):
--   o _create_order_core e o quote_order_pricing chamarem cupao_loja_usar_no_pedido /
--   cupao_loja_desconto_previsto (é o checkout: valor cobrado ao cliente). Enquanto isso não
--   for decidido, o interruptor de servidor cupoes_loja_desconto_no_pagamento fica false e
--   parceiro_criar_cupao RECUSA (motivo 'pagamento_desligado'): nenhum cliente recebe a
--   promessa de um desconto que o checkout ainda não dá (revisão de 06/12/2026).
--
-- Funções novas: fechadas a anon (revoke from public, anon); as da app só a authenticated;
-- as do checkout só a service_role. RLS ligada nas três tabelas novas.
-- Idempotente: pode correr duas vezes (a prova local corre-a duas vezes).
-- =============================================================================

-- 1. Interruptores e limites (nunca desfaz uma escolha do admin) --------------------
insert into public.platform_settings (key, value, description, category) values
  ('feature_agradecer_cliente', 'false'::jsonb,
   'B22: a loja pode mandar uma mensagem de agradecimento ao cliente de um pedido entregue (chega nas notificações da app). Desligado: o botão não aparece e a função recusa.',
   'parceiros'),
  ('feature_cupoes_loja', 'false'::jsonb,
   'B22 (DINHEIRO): a loja cria cupões pagos por ela para quem já comprou; o valor sai do acerto semanal da loja numa linha própria. Desligado: o ecrã não aparece e a função recusa.',
   'parceiros'),
  ('cupoes_loja_desconto_no_pagamento', 'false'::jsonb,
   'B22 (DINHEIRO): o cupão da loja desconta no total do cliente no checkout. Só ligar depois de o create_order chamar cupao_loja_usar_no_pedido (ver POR-DECIDIR do B22).',
   'parceiros'),
  ('cupoes_loja_max_valor_cents', '1000'::jsonb,
   'B22: valor máximo de um cupão de valor fixo, em cêntimos (1000 = 10 €).', 'parceiros'),
  ('cupoes_loja_max_pct', '30'::jsonb,
   'B22: percentagem máxima de um cupão em % (sobre os produtos).', 'parceiros'),
  ('cupoes_loja_max_ativos', '3'::jsonb,
   'B22: quantos cupões ativos uma loja pode ter ao mesmo tempo.', 'parceiros'),
  ('agradecer_max_por_dia', '50'::jsonb,
   'B22: máximo de mensagens de agradecimento por loja em 24 horas.', 'parceiros'),
  ('agradecer_prazo_dias', '7'::jsonb,
   'B22: até quantos dias depois da entrega a loja ainda pode agradecer.', 'parceiros')
on conflict (key) do nothing;

-- 2. Ajudas ---------------------------------------------------------------------------
create or replace function public._b22_ligado(p_key text)
returns boolean language sql stable security definer set search_path to 'public' as $$
  select coalesce((select (s.value #>> '{}') = 'true' from public.platform_settings s where s.key = p_key), false);
$$;

create or replace function public._b22_inteiro(p_key text, p_recurso int)
returns int language plpgsql stable security definer set search_path to 'public' as $$
declare v int;
begin
  select (s.value #>> '{}')::int into v from public.platform_settings s where s.key = p_key;
  return coalesce(v, p_recurso);
exception when others then
  return p_recurso;
end $$;

-- Dono da loja (as DUAS colunas de dono que existem em produção) ou admin.
create or replace function public._b22_dono_da_loja(p_restaurant_id text)
returns boolean language sql stable security definer set search_path to 'public' as $$
  select auth.uid() is not null and (
    public.is_admin()
    or exists (select 1 from public.restaurants r
                where r.id = p_restaurant_id
                  and (r.user_id = auth.uid() or r.user_ = auth.uid())));
$$;

-- Euros à portuguesa para os textos ("2,50 €").
create or replace function public._b22_euros(p_cents int)
returns text language sql immutable as $$
  select replace(to_char(coalesce(p_cents, 0) / 100.0, 'FM9999990.00'), '.', ',') || ' €';
$$;

revoke all on function public._b22_ligado(text) from public, anon;
revoke all on function public._b22_inteiro(text, int) from public, anon;
revoke all on function public._b22_dono_da_loja(text) from public, anon;
revoke all on function public._b22_euros(int) from public, anon;
grant execute on function public._b22_ligado(text), public._b22_inteiro(text, int),
  public._b22_dono_da_loja(text), public._b22_euros(int) to authenticated, service_role;

-- 3. Tabelas ---------------------------------------------------------------------------
create table if not exists public.parceiro_agradecimentos (
  id uuid primary key default gen_random_uuid(),
  order_id text not null,
  restaurant_id text not null,
  user_id uuid not null,           -- o cliente que recebe
  texto text not null check (char_length(texto) between 2 and 300),
  enviado_por uuid not null,
  criado_em timestamptz not null default now()
);
create unique index if not exists parceiro_agradecimentos_pedido_uq on public.parceiro_agradecimentos (order_id);
create index if not exists parceiro_agradecimentos_loja_idx on public.parceiro_agradecimentos (restaurant_id, criado_em desc);

create table if not exists public.cupoes_loja (
  id uuid primary key default gen_random_uuid(),
  restaurant_id text not null,
  titulo text,
  tipo text not null check (tipo in ('valor', 'pct')),
  valor_cents int,
  pct int,
  min_pedido_cents int not null default 0 check (min_pedido_cents >= 0),
  publico_dias int not null,       -- clientes com pedido entregue nos últimos N dias
  valido_ate timestamptz not null,
  ativo boolean not null default true,
  destinatarios int not null default 0,
  criado_por uuid not null,
  criado_em timestamptz not null default now(),
  constraint cupoes_loja_valor_ok check (
    (tipo = 'valor' and valor_cents is not null and valor_cents > 0 and pct is null) or
    (tipo = 'pct' and pct is not null and pct between 1 and 100 and valor_cents is null))
);
create index if not exists cupoes_loja_loja_idx on public.cupoes_loja (restaurant_id, criado_em desc);

create table if not exists public.cupoes_loja_clientes (
  id uuid primary key default gen_random_uuid(),
  cupao_id uuid not null references public.cupoes_loja(id) on delete cascade,
  restaurant_id text not null,
  user_id uuid not null,
  estado text not null default 'ativo' check (estado in ('ativo', 'usado', 'anulado')),
  usado_no_order_id text,
  usado_em timestamptz,
  desconto_cents int,
  criado_em timestamptz not null default now(),
  unique (cupao_id, user_id)
);
create unique index if not exists cupoes_loja_clientes_pedido_uq
  on public.cupoes_loja_clientes (usado_no_order_id) where usado_no_order_id is not null;
create index if not exists cupoes_loja_clientes_user_idx
  on public.cupoes_loja_clientes (user_id, restaurant_id, estado);

alter table public.parceiro_agradecimentos enable row level security;
alter table public.cupoes_loja enable row level security;
alter table public.cupoes_loja_clientes enable row level security;

-- Só leitura pela RLS; escrever só pelas funções abaixo.
revoke all on public.parceiro_agradecimentos, public.cupoes_loja, public.cupoes_loja_clientes from anon;
revoke insert, update, delete, truncate on public.parceiro_agradecimentos, public.cupoes_loja,
  public.cupoes_loja_clientes from authenticated;
grant select on public.parceiro_agradecimentos, public.cupoes_loja, public.cupoes_loja_clientes to authenticated;

do $pol$ begin
  if not exists (select 1 from pg_policies where schemaname = 'public'
                   and tablename = 'parceiro_agradecimentos' and policyname = 'parceiro_agradecimentos_ver') then
    create policy parceiro_agradecimentos_ver on public.parceiro_agradecimentos for select to authenticated
      using (user_id = auth.uid() or public._b22_dono_da_loja(restaurant_id));
  end if;
end $pol$;

do $pol$ begin
  if not exists (select 1 from pg_policies where schemaname = 'public'
                   and tablename = 'cupoes_loja' and policyname = 'cupoes_loja_ver') then
    create policy cupoes_loja_ver on public.cupoes_loja for select to authenticated
      using (public._b22_dono_da_loja(restaurant_id)
             or exists (select 1 from public.cupoes_loja_clientes cc
                         where cc.cupao_id = cupoes_loja.id and cc.user_id = auth.uid()));
  end if;
end $pol$;

-- O cliente vê os SEUS cupões; a loja não vê quem recebeu (só contagens pela função).
do $pol$ begin
  if not exists (select 1 from pg_policies where schemaname = 'public'
                   and tablename = 'cupoes_loja_clientes' and policyname = 'cupoes_loja_clientes_ver') then
    create policy cupoes_loja_clientes_ver on public.cupoes_loja_clientes for select to authenticated
      using (user_id = auth.uid() or public.is_admin());
  end if;
end $pol$;

-- 4. AGRADECER ---------------------------------------------------------------------------
create or replace function public.parceiro_pedidos_para_agradecer(p_restaurant_id text)
returns jsonb language plpgsql stable security definer set search_path to 'public' as $$
declare
  v_prazo int := public._b22_inteiro('agradecer_prazo_dias', 7);
begin
  if auth.uid() is null then return jsonb_build_object('ok', false, 'motivo', 'sem_sessao'); end if;
  if not public._b22_ligado('feature_agradecer_cliente') then
    return jsonb_build_object('ok', false, 'motivo', 'desligado');
  end if;
  if not public._b22_dono_da_loja(p_restaurant_id) then
    return jsonb_build_object('ok', false, 'motivo', 'sem_permissao');
  end if;
  return jsonb_build_object('ok', true, 'pedidos', coalesce((
    select jsonb_agg(jsonb_build_object(
             'order_id', o.id,
             'cliente', nullif(split_part(btrim(coalesce(o.customer_name, '')), ' ', 1), ''),
             'total', coalesce(o.final_total, o.total, o.price, 0),
             'entregue_em', o.delivered_at,
             'agradecido', a.id is not null) order by o.delivered_at desc)
      from (select * from public.orders
             where restaurant_id = p_restaurant_id and status = 'delivered' and user_id is not null
               and delivered_at >= now() - make_interval(days => v_prazo)
             order by delivered_at desc limit 50) o
      left join public.parceiro_agradecimentos a on a.order_id = o.id), '[]'::jsonb));
end $$;

create or replace function public.parceiro_agradecer_cliente(p_order_id text, p_texto text)
returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare
  v_t text := btrim(coalesce(p_texto, ''));
  v_o record;
  v_id uuid;
begin
  if auth.uid() is null then return jsonb_build_object('ok', false, 'motivo', 'sem_sessao'); end if;
  if not public._b22_ligado('feature_agradecer_cliente') then
    return jsonb_build_object('ok', false, 'motivo', 'desligado');
  end if;
  if char_length(v_t) < 2 or char_length(v_t) > 300 then
    return jsonb_build_object('ok', false, 'motivo', 'texto_invalido');
  end if;
  select o.id, o.user_id, o.status, o.restaurant_id, o.delivered_at, r.name as loja
    into v_o
    from public.orders o join public.restaurants r on r.id = o.restaurant_id
   where o.id = p_order_id;
  if not found then return jsonb_build_object('ok', false, 'motivo', 'pedido_nao_encontrado'); end if;
  if not public._b22_dono_da_loja(v_o.restaurant_id) then
    return jsonb_build_object('ok', false, 'motivo', 'sem_permissao');
  end if;
  if v_o.status is distinct from 'delivered' then
    return jsonb_build_object('ok', false, 'motivo', 'nao_entregue');
  end if;
  if v_o.user_id is null then return jsonb_build_object('ok', false, 'motivo', 'sem_cliente'); end if;
  if v_o.delivered_at < now() - make_interval(days => public._b22_inteiro('agradecer_prazo_dias', 7)) then
    return jsonb_build_object('ok', false, 'motivo', 'fora_de_prazo');
  end if;
  -- Tranca por loja até ao fim da transação: dois envios ao mesmo tempo não passam
  -- ambos a contagem do teto diário (revisão 06/12).
  perform pg_advisory_xact_lock(hashtext('b22_agradecer'), hashtext(v_o.restaurant_id));
  if (select count(*) from public.parceiro_agradecimentos a
       where a.restaurant_id = v_o.restaurant_id and a.criado_em > now() - interval '24 hours')
     >= public._b22_inteiro('agradecer_max_por_dia', 50) then
    return jsonb_build_object('ok', false, 'motivo', 'limite_diario');
  end if;
  insert into public.parceiro_agradecimentos (order_id, restaurant_id, user_id, texto, enviado_por)
  values (v_o.id, v_o.restaurant_id, v_o.user_id, v_t, auth.uid())
  on conflict (order_id) do nothing
  returning id into v_id;
  if v_id is null then return jsonb_build_object('ok', false, 'motivo', 'ja_agradecido'); end if;
  insert into public.in_app_notifications (user_id, kind, title, body, related_id)
  values (v_o.user_id, 'agradecimento_loja', 'Mensagem de ' || coalesce(v_o.loja, 'a loja'), v_t, v_o.id);
  return jsonb_build_object('ok', true, 'id', v_id);
end $$;

-- 5. CUPÕES: criar, ver, desligar -------------------------------------------------------
-- Quem já comprou: pedido entregue com cliente nos últimos p_dias dias (pedidos de teste fora).
create or replace function public._b22_clientes_da_loja(p_restaurant_id text, p_dias int)
returns table(user_id uuid) language sql stable security definer set search_path to 'public' as $$
  select distinct o.user_id from public.orders o
   where o.restaurant_id = p_restaurant_id and o.status = 'delivered' and o.user_id is not null
     and not coalesce(o.is_test_order, false)
     and o.delivered_at >= now() - make_interval(days => greatest(coalesce(p_dias, 0), 1));
$$;
revoke all on function public._b22_clientes_da_loja(text, int) from public, anon, authenticated;

create or replace function public.parceiro_cupao_previsto(p_restaurant_id text, p_dias int)
returns jsonb language plpgsql stable security definer set search_path to 'public' as $$
begin
  if auth.uid() is null then return jsonb_build_object('ok', false, 'motivo', 'sem_sessao'); end if;
  if not public._b22_ligado('feature_cupoes_loja') then return jsonb_build_object('ok', false, 'motivo', 'desligado'); end if;
  if not public._b22_dono_da_loja(p_restaurant_id) then return jsonb_build_object('ok', false, 'motivo', 'sem_permissao'); end if;
  return jsonb_build_object('ok', true, 'clientes',
    (select count(*) from public._b22_clientes_da_loja(p_restaurant_id, p_dias)));
end $$;

create or replace function public.parceiro_criar_cupao(
  p_restaurant_id text, p_tipo text, p_valor_cents int, p_pct int,
  p_min_pedido_cents int, p_dias_publico int, p_validade_dias int, p_titulo text default null)
returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare
  v_loja text;
  v_id uuid;
  v_n int;
  v_ate timestamptz;
  v_desc text;
  v_titulo text := nullif(btrim(coalesce(p_titulo, '')), '');
begin
  if auth.uid() is null then return jsonb_build_object('ok', false, 'motivo', 'sem_sessao'); end if;
  if not public._b22_ligado('feature_cupoes_loja') then return jsonb_build_object('ok', false, 'motivo', 'desligado'); end if;
  -- Revisão 06/12: nunca prometer ao cliente um desconto que o checkout não dá. Enquanto o
  -- desconto no pagamento (cupoes_loja_desconto_no_pagamento + create_order ligado, ver
  -- POR-DECIDIR) estiver desligado, a loja NÃO cria cupões e ninguém recebe aviso.
  if not public._cupao_loja_pagamento_ligado() then
    return jsonb_build_object('ok', false, 'motivo', 'pagamento_desligado');
  end if;
  if not public._b22_dono_da_loja(p_restaurant_id) then return jsonb_build_object('ok', false, 'motivo', 'sem_permissao'); end if;
  if p_tipo = 'valor' then
    if p_valor_cents is null or p_valor_cents < 50
       or p_valor_cents > public._b22_inteiro('cupoes_loja_max_valor_cents', 1000) then
      return jsonb_build_object('ok', false, 'motivo', 'valor_invalido');
    end if;
  elsif p_tipo = 'pct' then
    if p_pct is null or p_pct < 5 or p_pct > public._b22_inteiro('cupoes_loja_max_pct', 30) then
      return jsonb_build_object('ok', false, 'motivo', 'valor_invalido');
    end if;
  else
    return jsonb_build_object('ok', false, 'motivo', 'tipo_invalido');
  end if;
  if coalesce(p_min_pedido_cents, 0) < 0 or coalesce(p_min_pedido_cents, 0) > 10000
     or p_dias_publico is null or p_dias_publico < 7 or p_dias_publico > 365
     or p_validade_dias is null or p_validade_dias < 1 or p_validade_dias > 60
     or char_length(coalesce(v_titulo, '')) > 60 then
    return jsonb_build_object('ok', false, 'motivo', 'dados_invalidos');
  end if;
  -- Tranca por loja até ao fim da transação: dois cupões criados ao mesmo tempo não passam
  -- ambos a contagem do máximo de ativos (revisão 06/12).
  perform pg_advisory_xact_lock(hashtext('b22_cupao'), hashtext(p_restaurant_id));
  if (select count(*) from public.cupoes_loja c
       where c.restaurant_id = p_restaurant_id and c.ativo and c.valido_ate > now())
     >= public._b22_inteiro('cupoes_loja_max_ativos', 3) then
    return jsonb_build_object('ok', false, 'motivo', 'demasiados_ativos');
  end if;
  select count(*) into v_n from public._b22_clientes_da_loja(p_restaurant_id, p_dias_publico);
  if v_n = 0 then return jsonb_build_object('ok', false, 'motivo', 'sem_clientes'); end if;

  select name into v_loja from public.restaurants where id = p_restaurant_id;
  v_ate := date_trunc('day', now() at time zone 'Europe/Lisbon')
           + make_interval(days => p_validade_dias + 1) - interval '1 second';
  v_ate := v_ate at time zone 'Europe/Lisbon';
  insert into public.cupoes_loja (restaurant_id, titulo, tipo, valor_cents, pct, min_pedido_cents,
                                  publico_dias, valido_ate, destinatarios, criado_por)
  values (p_restaurant_id, v_titulo, p_tipo,
          case when p_tipo = 'valor' then p_valor_cents end,
          case when p_tipo = 'pct' then p_pct end,
          coalesce(p_min_pedido_cents, 0), p_dias_publico, v_ate, v_n, auth.uid())
  returning id into v_id;

  insert into public.cupoes_loja_clientes (cupao_id, restaurant_id, user_id)
  select v_id, p_restaurant_id, c.user_id from public._b22_clientes_da_loja(p_restaurant_id, p_dias_publico) c;

  v_desc := case when p_tipo = 'valor' then public._b22_euros(p_valor_cents) else p_pct || ' %' end
            || ' de desconto'
            || case when coalesce(p_min_pedido_cents, 0) > 0
                    then ' em pedidos a partir de ' || public._b22_euros(p_min_pedido_cents) else '' end
            || '. Válido até ' || to_char(v_ate at time zone 'Europe/Lisbon', 'DD/MM') || '. Oferta da loja.';
  insert into public.in_app_notifications (user_id, kind, title, body, related_id)
  select c.user_id, 'cupao_loja',
         coalesce(v_titulo, 'Tens um cupão de ' || coalesce(v_loja, 'uma loja')), v_desc, v_id::text
    from public.cupoes_loja_clientes c where c.cupao_id = v_id;

  return jsonb_build_object('ok', true, 'cupao_id', v_id, 'destinatarios', v_n, 'valido_ate', v_ate);
end $$;

create or replace function public.parceiro_cupoes_da_loja(p_restaurant_id text)
returns jsonb language plpgsql stable security definer set search_path to 'public' as $$
begin
  if auth.uid() is null then return jsonb_build_object('ok', false, 'motivo', 'sem_sessao'); end if;
  if not public._b22_dono_da_loja(p_restaurant_id) then return jsonb_build_object('ok', false, 'motivo', 'sem_permissao'); end if;
  return jsonb_build_object('ok', true,
    'ligado', public._b22_ligado('feature_cupoes_loja'),
    'no_pagamento', public._b22_ligado('cupoes_loja_desconto_no_pagamento'),
    'cupoes', coalesce((
      select jsonb_agg(jsonb_build_object(
               'id', c.id, 'titulo', c.titulo, 'tipo', c.tipo, 'valor_cents', c.valor_cents,
               'pct', c.pct, 'min_pedido_cents', c.min_pedido_cents, 'publico_dias', c.publico_dias,
               'valido_ate', c.valido_ate, 'ativo', c.ativo, 'criado_em', c.criado_em,
               'enviados', c.destinatarios,
               'usados', (select count(*) from public.cupoes_loja_clientes cc where cc.cupao_id = c.id and cc.estado = 'usado'),
               'descontado_cents', (select coalesce(sum(cc.desconto_cents), 0) from public.cupoes_loja_clientes cc
                                     where cc.cupao_id = c.id and cc.estado = 'usado'))
             order by c.criado_em desc)
        from public.cupoes_loja c where c.restaurant_id = p_restaurant_id), '[]'::jsonb));
end $$;

create or replace function public.parceiro_desligar_cupao(p_cupao_id uuid)
returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare v_loja text;
begin
  if auth.uid() is null then return jsonb_build_object('ok', false, 'motivo', 'sem_sessao'); end if;
  select restaurant_id into v_loja from public.cupoes_loja where id = p_cupao_id;
  if not found then return jsonb_build_object('ok', false, 'motivo', 'nao_encontrado'); end if;
  if not public._b22_dono_da_loja(v_loja) then return jsonb_build_object('ok', false, 'motivo', 'sem_permissao'); end if;
  update public.cupoes_loja set ativo = false where id = p_cupao_id;
  -- Os já usados ficam como estão (já foram pagos); os por usar deixam de valer.
  update public.cupoes_loja_clientes set estado = 'anulado' where cupao_id = p_cupao_id and estado = 'ativo';
  return jsonb_build_object('ok', true);
end $$;

-- Painel admin (PT-BR): tudo de todas as lojas, só para admin.
create or replace function public.admin_cupoes_loja_resumo()
returns jsonb language plpgsql stable security definer set search_path to 'public' as $$
begin
  if not public.is_admin() then raise exception 'forbidden' using errcode = '42501'; end if;
  return jsonb_build_object(
    'agradecimentos_30d', (select count(*) from public.parceiro_agradecimentos where criado_em > now() - interval '30 days'),
    'cupoes', coalesce((
      select jsonb_agg(jsonb_build_object(
               'id', c.id, 'restaurant_id', c.restaurant_id, 'loja', r.name, 'titulo', c.titulo,
               'tipo', c.tipo, 'valor_cents', c.valor_cents, 'pct', c.pct,
               'min_pedido_cents', c.min_pedido_cents, 'publico_dias', c.publico_dias,
               'valido_ate', c.valido_ate, 'ativo', c.ativo, 'criado_em', c.criado_em,
               'enviados', c.destinatarios,
               'usados', (select count(*) from public.cupoes_loja_clientes cc where cc.cupao_id = c.id and cc.estado = 'usado'),
               'descontado_cents', (select coalesce(sum(cc.desconto_cents), 0) from public.cupoes_loja_clientes cc
                                     where cc.cupao_id = c.id and cc.estado = 'usado'))
             order by c.criado_em desc)
        from (select * from public.cupoes_loja order by criado_em desc limit 500) c
        left join public.restaurants r on r.id = c.restaurant_id), '[]'::jsonb));
end $$;

revoke all on function public.parceiro_pedidos_para_agradecer(text) from public, anon;
revoke all on function public.parceiro_agradecer_cliente(text, text) from public, anon;
revoke all on function public.parceiro_cupao_previsto(text, int) from public, anon;
revoke all on function public.parceiro_criar_cupao(text, text, int, int, int, int, int, text) from public, anon;
revoke all on function public.parceiro_cupoes_da_loja(text) from public, anon;
revoke all on function public.parceiro_desligar_cupao(uuid) from public, anon;
revoke all on function public.admin_cupoes_loja_resumo() from public, anon;
grant execute on function public.parceiro_pedidos_para_agradecer(text), public.parceiro_agradecer_cliente(text, text),
  public.parceiro_cupao_previsto(text, int), public.parceiro_criar_cupao(text, text, int, int, int, int, int, text),
  public.parceiro_cupoes_da_loja(text), public.parceiro_desligar_cupao(uuid), public.admin_cupoes_loja_resumo()
  to authenticated;

-- 6. O cupão no pedido (só o checkout chama; a ligação ao checkout está no POR-DECIDIR) ---
create or replace function public.cupao_loja_desconto_calc(
  p_tipo text, p_valor_cents int, p_pct int, p_itens_cents int, p_restante_cents int)
returns int language sql immutable as $$
  select greatest(0, least(
           case when p_tipo = 'pct'
                then round(greatest(coalesce(p_itens_cents, 0), 0) * greatest(coalesce(p_pct, 0), 0) / 100.0)::int
                else least(greatest(coalesce(p_valor_cents, 0), 0), greatest(coalesce(p_itens_cents, 0), 0))
           end,
           greatest(coalesce(p_restante_cents, 0), 0)))::int;
$$;
revoke all on function public.cupao_loja_desconto_calc(text, int, int, int, int) from public, anon;
grant execute on function public.cupao_loja_desconto_calc(text, int, int, int, int) to authenticated, service_role;

create or replace function public._cupao_loja_pagamento_ligado()
returns boolean language sql stable security definer set search_path to 'public' as $$
  select public._b22_ligado('feature_cupoes_loja') and public._b22_ligado('cupoes_loja_desconto_no_pagamento');
$$;
revoke all on function public._cupao_loja_pagamento_ligado() from public, anon, authenticated;

-- Pré-visualização (carrinho / quote): quanto desconta, sem gastar.
create or replace function public.cupao_loja_desconto_previsto(
  p_user_id uuid, p_restaurant_id text, p_itens_cents int, p_restante_cents int)
returns int language plpgsql stable security definer set search_path to 'public' as $$
begin
  if p_user_id is null or p_restaurant_id is null or not public._cupao_loja_pagamento_ligado() then
    return 0;
  end if;
  return coalesce((
    select max(public.cupao_loja_desconto_calc(c.tipo, c.valor_cents, c.pct, p_itens_cents, p_restante_cents))
      from public.cupoes_loja_clientes cc join public.cupoes_loja c on c.id = cc.cupao_id
     where cc.user_id = p_user_id and cc.restaurant_id = p_restaurant_id and cc.estado = 'ativo'
       and c.ativo and c.valido_ate > now() and c.min_pedido_cents <= coalesce(p_itens_cents, 0)), 0);
end $$;
revoke all on function public.cupao_loja_desconto_previsto(uuid, text, int, int) from public, anon, authenticated;
grant execute on function public.cupao_loja_desconto_previsto(uuid, text, int, int) to service_role;

-- Gastar o melhor cupão válido deste cliente nesta loja (trancado: dois pedidos ao mesmo
-- tempo nunca gastam o mesmo cupão; índice único por pedido).
create or replace function public.cupao_loja_usar_no_pedido(
  p_user_id uuid, p_restaurant_id text, p_order_id text, p_itens_cents int, p_restante_cents int)
returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare
  v_cc_id uuid;
  v_desc int;
begin
  if p_user_id is null or p_restaurant_id is null or p_order_id is null
     or not public._cupao_loja_pagamento_ligado() then
    return jsonb_build_object('used', false, 'desconto_cents', 0);
  end if;
  select cc.id, public.cupao_loja_desconto_calc(c.tipo, c.valor_cents, c.pct, p_itens_cents, p_restante_cents)
    into v_cc_id, v_desc
    from public.cupoes_loja_clientes cc join public.cupoes_loja c on c.id = cc.cupao_id
   where cc.user_id = p_user_id and cc.restaurant_id = p_restaurant_id and cc.estado = 'ativo'
     and c.ativo and c.valido_ate > now() and c.min_pedido_cents <= coalesce(p_itens_cents, 0)
   order by 2 desc, c.valido_ate asc
   limit 1
   for update of cc skip locked;
  if v_cc_id is null or coalesce(v_desc, 0) <= 0 then
    return jsonb_build_object('used', false, 'desconto_cents', 0);
  end if;
  update public.cupoes_loja_clientes
     set estado = 'usado', usado_no_order_id = p_order_id, usado_em = now(), desconto_cents = v_desc
   where id = v_cc_id and estado = 'ativo';
  return jsonb_build_object('used', true, 'desconto_cents', v_desc, 'cupao_cliente_id', v_cc_id);
end $$;
revoke all on function public.cupao_loja_usar_no_pedido(uuid, text, text, int, int) from public, anon, authenticated;
grant execute on function public.cupao_loja_usar_no_pedido(uuid, text, text, int, int) to service_role;

-- 7. Razão próprio do cupão: entregue → a loja paga; cancelado → o cupão volta.
-- Versão SEM DROP (regra da Claude.ai, 06/12/2026 21:15): a restrição ledger_entries_type_check
-- de produção NÃO é trocada (trocá-la obrigava a um DROP CONSTRAINT). Em vez de um tipo novo
-- 'cupao_loja' no ledger_entries, cada cupão gasto num pedido entregue fica numa tabela NOVA,
-- só de acrescentar (uma linha por pedido), e o acerto semanal soma-a dali.
create table if not exists public.cupoes_loja_razao (
  order_id      text primary key,
  restaurant_id text not null,
  cupao_cliente_id uuid not null,
  amount        numeric not null check (amount < 0),
  criado_em     timestamptz not null default now()
);
create index if not exists cupoes_loja_razao_loja_idx on public.cupoes_loja_razao (restaurant_id, criado_em desc);
comment on table public.cupoes_loja_razao is
  'B22: cupões da loja gastos em pedidos entregues (valor negativo: a loja paga). Só se acrescenta; o acerto semanal soma daqui.';
alter table public.cupoes_loja_razao enable row level security;
revoke all on public.cupoes_loja_razao from public, anon, authenticated;
grant all on public.cupoes_loja_razao to service_role;

create or replace function public._cupao_loja_no_razao()
returns trigger language plpgsql security definer set search_path to 'public' as $$
declare
  v_cc public.cupoes_loja_clientes%rowtype;
begin
  if new.status = 'delivered' then
    -- Mesmas condições do post_order_to_ledger / cartão de fidelidade (pedidos pagos de loja parceira).
    if new.payment_status is distinct from 'paid' or not coalesce(new.is_partner_store, false) then
      return new;
    end if;
    select * into v_cc from public.cupoes_loja_clientes
     where usado_no_order_id = new.id and estado = 'usado' and coalesce(desconto_cents, 0) > 0;
    if not found then return new; end if;
    -- Dinheiro que fica na loja (ir buscar / loja chamou): já recebeu total − C em mão.
    if new.payment_method = 'cash'
       and (new.takeaway_picked_up_at is not null
            or public.pedido_parceiro_chamou(new.is_partner_store, new.order_type, new.user_id)) then
      return new;
    end if;
    insert into public.cupoes_loja_razao (order_id, restaurant_id, cupao_cliente_id, amount)
    values (new.id::text, new.restaurant_id::text, v_cc.id, -round(v_cc.desconto_cents / 100.0, 2))
    on conflict (order_id) do nothing;
  elsif new.status in ('cancelled', 'rejected') then
    update public.cupoes_loja_clientes
       set estado = 'ativo', usado_no_order_id = null, usado_em = null, desconto_cents = null
     where usado_no_order_id = new.id and estado = 'usado';
  end if;
  return new;
exception when others then
  -- Nunca trava a entrega nem o cancelamento; a conferência do fecho apanha a falta.
  raise warning '[cupao_loja_no_razao] pedido %: %', new.id, sqlerrm;
  return new;
end $$;
revoke all on function public._cupao_loja_no_razao() from public, anon, authenticated;

-- Gatilho só nasce se ainda não existir (idempotente, sem DROP).
do $trg$ begin
  if not exists (select 1 from pg_trigger
                  where tgname = 'orders_cupao_loja_razao' and tgrelid = 'public.orders'::regclass) then
    create trigger orders_cupao_loja_razao
      after update of status on public.orders
      for each row
      when (new.status is distinct from old.status and new.status in ('delivered', 'cancelled', 'rejected'))
      execute function public._cupao_loja_no_razao();
  end if;
end $trg$;

-- 8. Acerto semanal da loja: coluna nova + remendo ADITIVO por âncoras -----------------------
alter table public.partner_weekly_settlements
  add column if not exists cupoes_loja_total numeric not null default 0;
comment on column public.partner_weekly_settlements.cupoes_loja_total is
  'B22: cupões da loja descontados aos clientes na semana (negativo: a loja paga). Já entra no net_balance.';

create or replace function pg_temp._remendar(p_func regprocedure, p_marca text, p_pares text[])
returns void language plpgsql as $function$
declare
  v_d text := pg_get_functiondef(p_func);
  v_i int;
  v_n int;
begin
  if position(p_marca in v_d) > 0 then
    raise notice '% já tem o remendo do B22', p_func;
    return;
  end if;
  for v_i in 1 .. array_length(p_pares, 1) / 2 loop
    v_n := (length(v_d) - length(replace(v_d, p_pares[2 * v_i - 1], ''))) / length(p_pares[2 * v_i - 1]);
    if v_n <> 1 then
      raise exception '%: âncora % aparece % vezes (tem de ser 1) — nada aplicado', p_func, v_i, v_n;
    end if;
    v_d := replace(v_d, p_pares[2 * v_i - 1], p_pares[2 * v_i]);
  end loop;
  execute v_d;
end;
$function$;

-- Âncoras conferidas a 06/12/2026 na produção (compute_partner_weekly_settlement md5
-- cb2ccd124d2f9c090d017e8cc5ee2d36): cada uma aparece UMA vez.
select pg_temp._remendar('public.compute_partner_weekly_settlement(text,timestamptz,boolean)'::regprocedure, 'v_cupoes_loja', array[
E'  v_fidelidade numeric := 0; -- 05/12/2026 cartão de fidelidade: prémios que a loja paga (negativo)\n',
E'  v_fidelidade numeric := 0; -- 05/12/2026 cartão de fidelidade: prémios que a loja paga (negativo)\n  v_cupoes_loja numeric := 0; -- 06/12/2026 B22: cupões pagos pela loja (negativo)\n',

E'  v_net := ROUND(v_share + v_deposit + v_embalagem + v_fidelidade - v_cash_partner - v_extra_receitas, 2);',
E'  -- 06/12/2026 B22: os cupões da loja descontados aos clientes saem da parte da loja (linha própria).\n' ||
E'  SELECT COALESCE(SUM(cr.amount), 0) INTO v_cupoes_loja\n' ||
E'    FROM public.cupoes_loja_razao cr\n' ||
E'    JOIN public.orders o ON o.id = cr.order_id\n' ||
E'   WHERE o.restaurant_id = p_partner_id\n' ||
E'     AND o.status = ''delivered''\n' ||
E'     AND o.delivered_at >= v_bounds.week_start\n' ||
E'     AND o.delivered_at <= v_bounds.week_end;\n' ||
E'  v_net := ROUND(v_share + v_deposit + v_embalagem + v_fidelidade + v_cupoes_loja - v_cash_partner - v_extra_receitas, 2);',

E'embalagem_total, cartao_fidelidade_total\n',
E'embalagem_total, cartao_fidelidade_total, cupoes_loja_total\n',

E'v_embalagem, v_fidelidade\n',
E'v_embalagem, v_fidelidade, v_cupoes_loja\n',

E'      cartao_fidelidade_total = EXCLUDED.cartao_fidelidade_total,\n',
E'      cartao_fidelidade_total = EXCLUDED.cartao_fidelidade_total,\n      cupoes_loja_total       = EXCLUDED.cupoes_loja_total,\n',

E'    ''cartao_fidelidade_total'', v_fidelidade,\n',
E'    ''cartao_fidelidade_total'', v_fidelidade,\n    ''cupoes_loja_total'', v_cupoes_loja,\n'
]);
