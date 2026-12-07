-- =====================================================================================
-- PROPOSTA (por aplicar) — nota-90-2026-12-05 · B37 Casa no automático
-- =====================================================================================
-- O QUE FAZ
--   1. Quatro definições em platform_settings (on conflict do nothing: nada que já exista muda):
--        feature_plano_casa        false  liga/desliga a função toda (nasce DESLIGADA; liga-se
--                                         no painel depois do plano de teste)
--        plano_casa_vespera_hora   18     hora de Lisboa (0-23) do aviso da véspera do cabaz
--        plano_casa_resumo_hora    19     hora de Lisboa (0-23) do resumo de domingo
--        plano_casa_max_cabazes    3      quantos cabazes ativos cada cliente pode ter (1-10)
--   2. Três tabelas novas, com RLS ligada; o cliente só LÊ as suas linhas, escreve-se só pelas
--      funções (security definer):
--        public.plano_casa_cabazes       cabaz semanal: um pedido antigo entregue (mercado ou
--                                        restaurante) que se repete num dia da semana
--        public.plano_casa_utilizadores  quem quer o resumo de domingo (o cliente escolhe)
--        public.plano_casa_eventos       registo: criado, confirmado, saltado, aviso da
--                                        véspera, resumo de domingo, desligado (painel/exportar)
--   3. Funções:
--        plano_casa_calendario(p_dias)     o calendário do cliente: limpezas (visitas já
--                                          marcadas + dias dos planos ativos), cabazes e
--                                          lembretes da farmácia, por dia
--        plano_casa_cabaz_criar / _mudar_dia / _desligar / _confirmar / _saltar
--        plano_casa_resumo_definir(p_ligado)
--        plano_casa_tick()                 de hora a hora (pg_cron): vira a semana dos cabazes
--                                          (o que não foi confirmado fica SALTADO: não se compra),
--                                          aviso na véspera, resumo ao domingo
--                                          (_plano_casa_resumo, uma vez por cliente e semana)
--        plano_casa_admin_resumo() / plano_casa_admin_listar(p_limite)   painel (só admin)
--   4. Um trabalho pg_cron "plano-casa-tick" (17 * * * *), criado só se não existir.
--
-- PORQUÊ
--   Bloco 37 da missão nota-90: um plano da casa num só calendário — limpeza recorrente
--   (planos que já existem), cabaz semanal do mercado (lista guardada que se repete com
--   confirmação na véspera; sem confirmação não compra) e lembretes da farmácia
--   (farmacia_lembretes, que já existem). Um resumo no domingo do que vem na semana.
--
-- NÃO MEXE EM DINHEIRO
--   Nada é cobrado nem comprado por este SQL. Confirmar o cabaz só regista a confirmação e
--   devolve o pedido antigo; a app enche o carrinho com ele (o "Pedir de novo" que já existe,
--   ReorderService) e o cliente paga no checkout de sempre (create_order,
--   quote_order_pricing). Sem confirmação não há compra nenhuma. Não toca em orders (só
--   LÊ o pedido antigo do próprio cliente), cleaning_bookings, cleaning_plans,
--   farmacia_lembretes (só LÊ), drivers, carteiras, ledger_entries nem bora_tokens.
--
-- NADA SE APAGA, NENHUMA PERMISSÃO DO QUE JÁ EXISTE MUDA (ordem da Claude.ai, 06/12 21:15)
--   Tudo é "create ... if not exists", "create or replace function" (só funções NOVAS,
--   prefixo plano_casa_, nenhuma existe hoje: conferido por SELECT a 06/12) ou "on conflict do
--   nothing"; as políticas e o cron só se criam se não existirem (DO $$ ... if not exists).
--   Os REVOKE são só sobre as tabelas e funções novas. Aplicar duas vezes dá o mesmo
--   resultado (provado na prova local).
--
-- PROVA EM ROLLBACK (corre-se depois de aplicar; não deixa nada gravado)
--   "Pronto" do bloco: plano de teste com as três coisas no calendário.
--   do $prova$
--   declare v_uid uuid; v_loja text; v_ord text;
--           v_cab uuid; v_cal jsonb; v_tipos jsonb; v_on jsonb; v_rls int;
--   begin
--     select value into v_on from public.platform_settings where key = 'feature_plano_casa';
--     -- um pedido entregue que JÁ existe (só se lê; nada se escreve em orders)
--     select id, user_id into v_ord, v_uid from public.orders
--      where status = 'delivered' and service_type = 'storeShopping' and user_id is not null
--        and jsonb_typeof(items) = 'array' and jsonb_array_length(items) > 0
--      order by created_at desc limit 1;
--     select id into v_loja from public.restaurants order by id limit 1;
--     update public.platform_settings set value = 'true'::jsonb where key = 'feature_plano_casa';
--     perform set_config('request.jwt.claims', jsonb_build_object('sub', v_uid, 'role', 'authenticated')::text, true);
--     insert into public.cleaning_plans (client_user_id, segment, frequency, days_of_week, visit_time,
--            start_date, hours, client_cents_per_hour, pro_cents_per_hour, total_per_visit_cents,
--            lat, lng, status)
--       values (v_uid, 'casa', 'weekly', array[2], '10:00', (now() at time zone 'Europe/Lisbon')::date,
--               3, 1500, 1000, 4500, 40.537, -7.268, 'active');
--     insert into public.farmacia_lembretes (user_id, restaurant_id, dia_do_mes, proximo_em)
--       values (v_uid, v_loja, 15, (now() at time zone 'Europe/Lisbon')::date + 5);
--     v_cab := public.plano_casa_cabaz_criar(v_ord, 4, 'Cabaz de teste');
--     v_cal := public.plano_casa_calendario(14);
--     select coalesce(jsonb_agg(distinct e ->> 'tipo'), '[]') into v_tipos from jsonb_array_elements(v_cal) e;
--     select count(*) into v_rls from pg_class
--       where relname in ('plano_casa_cabazes', 'plano_casa_utilizadores', 'plano_casa_eventos')
--         and relnamespace = 'public'::regnamespace and relrowsecurity;
--     raise exception 'RESULT %', jsonb_build_object(
--       'interruptor_antes', v_on, 'rls_ligada', v_rls, 'cabaz', v_cab is not null,
--       'tipos', v_tipos, 'eventos', jsonb_array_length(v_cal),
--       'veredicto', case when v_on = 'false'::jsonb and v_rls = 3 and v_cab is not null
--                          and v_tipos @> '["limpeza","cabaz","farmacia"]'::jsonb then 'PASSA' else 'FALHA' end);
--   end $prova$;
--
-- COMO SE REVERTE
--   Para só desligar, sem reverter: no painel, Clientes → "Casa no automático" → desligar (ou
--   Definições → CLIENTE → feature_plano_casa). A app esconde o calendário e o tick não faz
--   nada. Reverter de vez: o ficheiro à parte
--   .claude/.ai/provas/nota-90-2026-12-05/b37/REVERTER_b37.sql (corre-se à mão, nunca junto
--   com esta proposta; tira o cron, as funções, as três tabelas e as quatro definições).
-- =====================================================================================

-- 1) Definições ---------------------------------------------------------------------------------
insert into public.platform_settings (key, value, description, category) values
  ('feature_plano_casa', 'false'::jsonb,
   'Casa no automático (nota-90 B37): calendário da casa no app do cliente com as limpezas dos planos, o cabaz semanal do mercado (um pedido antigo que se repete num dia da semana, com confirmação na véspera; sem confirmação não compra nada) e os lembretes da farmácia. Resumo da semana no domingo para quem quiser. Desligado: o calendário some do app e os avisos param. Não muda nenhum valor cobrado ou pago.',
   'cliente'),
  ('plano_casa_vespera_hora', '18'::jsonb,
   'Casa no automático: hora de Lisboa (0 a 23) em que sai o aviso da véspera do cabaz ("amanhã é dia de encomendar o cabaz, confirme hoje ou amanhã").',
   'cliente'),
  ('plano_casa_resumo_hora', '19'::jsonb,
   'Casa no automático: hora de Lisboa (0 a 23) do resumo de domingo (o que vem na semana: limpezas, cabaz, farmácia).',
   'cliente'),
  ('plano_casa_max_cabazes', '3'::jsonb,
   'Casa no automático: quantos cabazes semanais ativos cada cliente pode ter (1 a 10).',
   'cliente')
on conflict (key) do nothing;

-- 2) Tabelas --------------------------------------------------------------------------------------
create table if not exists public.plano_casa_cabazes (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null,
  nome text not null default 'Cabaz da semana' check (char_length(nome) between 1 and 60),
  order_id text not null,
  loja text,
  itens jsonb not null default '[]'::jsonb,
  dia_semana smallint not null check (dia_semana between 1 and 7),
  ativo boolean not null default true,
  proxima_entrega date not null,
  confirmado_para date,
  confirmado_em timestamptz,
  vespera_aviso_para date,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index if not exists plano_casa_cabazes_user_idx on public.plano_casa_cabazes (user_id) where ativo;
create index if not exists plano_casa_cabazes_proxima_idx on public.plano_casa_cabazes (proxima_entrega) where ativo;

create table if not exists public.plano_casa_utilizadores (
  user_id uuid primary key,
  resumo_domingo boolean not null default false,  -- só quem liga no ecrã (nada nasce ligado)
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.plano_casa_eventos (
  id uuid primary key default gen_random_uuid(),
  created_at timestamptz not null default now(),
  user_id uuid not null,
  cabaz_id uuid,
  tipo text not null check (tipo in ('criado', 'confirmado', 'saltado', 'saltado_cliente',
                                      'aviso_vespera', 'resumo_domingo', 'mudou_dia', 'desligado')),
  para date,
  detalhe jsonb not null default '{}'::jsonb
);
create index if not exists plano_casa_eventos_criado_idx on public.plano_casa_eventos (created_at desc);
-- um só resumo por cliente e por semana (o tick corre de hora a hora)
create unique index if not exists plano_casa_eventos_resumo_uq
  on public.plano_casa_eventos (user_id, para) where tipo = 'resumo_domingo';

alter table public.plano_casa_cabazes enable row level security;
alter table public.plano_casa_utilizadores enable row level security;
alter table public.plano_casa_eventos enable row level security;
revoke all on public.plano_casa_cabazes from public, anon;
revoke all on public.plano_casa_utilizadores from public, anon;
revoke all on public.plano_casa_eventos from public, anon;
revoke insert, update, delete, truncate on public.plano_casa_cabazes from authenticated;
revoke insert, update, delete, truncate on public.plano_casa_utilizadores from authenticated;
revoke insert, update, delete, truncate on public.plano_casa_eventos from authenticated;
grant select on public.plano_casa_cabazes to authenticated;
grant select on public.plano_casa_utilizadores to authenticated;
grant select on public.plano_casa_eventos to authenticated;

do $pol$ begin
  if not exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'plano_casa_cabazes' and policyname = 'plano_casa_cabazes_ver') then
    create policy plano_casa_cabazes_ver on public.plano_casa_cabazes for select to authenticated
      using (user_id = auth.uid() or public.is_admin());
  end if;
  if not exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'plano_casa_utilizadores' and policyname = 'plano_casa_utilizadores_ver') then
    create policy plano_casa_utilizadores_ver on public.plano_casa_utilizadores for select to authenticated
      using (user_id = auth.uid() or public.is_admin());
  end if;
  if not exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'plano_casa_eventos' and policyname = 'plano_casa_eventos_ver') then
    create policy plano_casa_eventos_ver on public.plano_casa_eventos for select to authenticated
      using (user_id = auth.uid() or public.is_admin());
  end if;
end $pol$;

-- 3) Funções internas -----------------------------------------------------------------------------
create or replace function public._plano_casa_ligado()
returns boolean language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce((select (value #>> '{}') = 'true' from public.platform_settings where key = 'feature_plano_casa'), false);
$$;

-- Só lê as definições do próprio bloco (plano_casa_*): nunca uma chave secreta de platform_settings.
create or replace function public._plano_casa_int(p_key text, p_recurso integer)
returns integer language plpgsql stable security definer set search_path = public, pg_temp as $$
declare v integer;
begin
  if p_key is null or p_key not like 'plano\_casa\_%' then return p_recurso; end if;
  select (value #>> '{}')::integer into v from public.platform_settings where key = p_key;
  return coalesce(v, p_recurso);
exception when others then return p_recurso;
end $$;

-- Próximo dia da semana p_dia (1 = segunda … 7 = domingo) DEPOIS de p_desde.
create or replace function public._plano_casa_proxima(p_dia integer, p_desde date)
returns date language sql immutable as $$
  select p_desde + (((p_dia - extract(isodow from p_desde)::int + 7) % 7) + case
           when ((p_dia - extract(isodow from p_desde)::int + 7) % 7) = 0 then 7 else 0 end);
$$;

-- Aviso ao cliente: notificação na app + push (como os lembretes da farmácia). Nunca lança.
create or replace function public._plano_casa_avisar(p_user uuid, p_kind text, p_titulo text, p_corpo text, p_rel text)
returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare v_url text; v_key text;
begin
  begin
    perform public._push_in_app_notification(p_user, p_kind, p_titulo, p_corpo, p_rel);
  exception when others then raise notice 'plano_casa aviso in-app: %', sqlerrm;
  end;
  begin
    execute 'select decrypted_secret from vault.decrypted_secrets where name = ''project_url''' into v_url;
    execute 'select decrypted_secret from vault.decrypted_secrets where name = ''service_role_key''' into v_key;
    if v_url is not null and v_key is not null then
      perform net.http_post(url := v_url || '/functions/v1/notify-client',
        headers := jsonb_build_object('Authorization', 'Bearer ' || v_key, 'Content-Type', 'application/json'),
        body := jsonb_build_object('clientId', p_user, 'orderId', coalesce(p_rel, ''), 'type', p_kind,
                                   'status', p_kind, 'kind', 'plano_casa', 'title', p_titulo, 'body', p_corpo));
    end if;
  exception when others then raise notice 'plano_casa push: %', sqlerrm;
  end;
end $$;

-- Os acontecimentos da casa de um cliente entre p_de e p_ate (datas de Lisboa), por ordem.
-- Cada um: {tipo: limpeza|cabaz|farmacia, data, hora, nome, ref_id, itens, precisa_confirmar,
-- confirmado, estado}.
create or replace function public._plano_casa_eventos(p_uid uuid, p_de date, p_ate date)
returns jsonb language plpgsql stable security definer set search_path = public, pg_temp as $$
declare
  v jsonb := '[]'::jsonb;
  r record;
  d date;
  v_hoje date := (now() at time zone 'Europe/Lisbon')::date;
  v_lead integer;
begin
  if p_uid is null or p_ate < p_de then return v; end if;

  -- Limpeza: visitas já marcadas (avulsas ou de plano), só a 1.ª pessoa de cada equipa.
  for r in
    select b.id, b.plan_id, b.plan_visit_date, b.status,
           (b.scheduled_at at time zone 'Europe/Lisbon') as quando
      from public.cleaning_bookings b
     where b.client_user_id = p_uid
       and coalesce(b.team_slot, 1) = 1
       and b.status not like 'cancelled%'
       and b.status not in ('done', 'completed')
       and (b.scheduled_at at time zone 'Europe/Lisbon')::date between p_de and p_ate
  loop
    v := v || jsonb_build_object('tipo', 'limpeza', 'data', r.quando::date, 'hora', to_char(r.quando, 'HH24:MI'),
                                 'nome', null, 'ref_id', coalesce(r.plan_id::text, r.id::text),
                                 'estado', r.status, 'precisa_confirmar', false, 'confirmado', true);
  end loop;

  -- Limpeza: dias dos planos ativos que ainda não têm visita marcada (o gerador cria-as aos
  -- poucos). As mesmas regras do gerador (_cleaning_plan_gerar_visitas): dias da semana do
  -- plano, quinzenal = semanas (de segunda a domingo) pares a contar da do início, dias
  -- saltados fora; "uma vez" = só o primeiro dia, e só se ainda não houver visita nenhuma.
  -- Como o gerador: só dias a pelo menos cleaning_plan_min_lead_hours (36 h) daqui (antes disso
  -- ele já não cria a visita) e as visitas desmarcadas por mudança de horário ou de horas não
  -- contam (o gerador refá-las).
  v_lead := public._cleaning_setting_int('cleaning_plan_min_lead_hours', 36);
  for r in
    select p.id, p.frequency, p.days_of_week, p.visit_time, p.start_date, p.end_date, p.skipped_dates
      from public.cleaning_plans p
     where p.client_user_id = p_uid and p.status = 'active'
  loop
    if r.frequency = 'once' and exists (select 1 from public.cleaning_bookings b
                                         where b.plan_id = r.id and coalesce(b.team_slot, 1) = 1
                                           and not (b.status like 'cancelled%'
                                                    and b.cancel_reason in ('plano_mudou_horario', 'plano_mudou_horas'))) then
      continue;
    end if;
    d := r.start_date;
    while d <= p_ate and (r.end_date is null or d <= r.end_date) loop
      if extract(isodow from d)::int = any (r.days_of_week)
         and not (d = any (coalesce(r.skipped_dates, '{}'::date[])))
         and not (r.frequency = 'biweekly'
                  and ((date_trunc('week', d)::date - date_trunc('week', r.start_date)::date) / 7) % 2 <> 0)
      then
        if d >= p_de
           and ((d + r.visit_time) at time zone 'Europe/Lisbon') >= now() + make_interval(hours => v_lead)
           and not exists (select 1 from public.cleaning_bookings b
                            where b.plan_id = r.id and b.plan_visit_date = d
                              and not (b.status like 'cancelled%'
                                       and b.cancel_reason in ('plano_mudou_horario', 'plano_mudou_horas'))) then
          v := v || jsonb_build_object('tipo', 'limpeza', 'data', d, 'hora', to_char(r.visit_time, 'HH24:MI'),
                                       'nome', null, 'ref_id', r.id::text, 'estado', 'plano',
                                       'precisa_confirmar', false, 'confirmado', true);
        end if;
        exit when r.frequency = 'once';
      end if;
      d := d + 1;
    end loop;
  end loop;

  -- Cabaz semanal: cada semana a partir da próxima entrega. Só a próxima pede confirmação.
  for r in
    select c.* from public.plano_casa_cabazes c where c.user_id = p_uid and c.ativo
  loop
    d := r.proxima_entrega;
    while d <= p_ate loop
      if d >= p_de then
        v := v || jsonb_build_object('tipo', 'cabaz', 'data', d, 'hora', null, 'nome', coalesce(r.loja, r.nome),
                                     'cabaz', r.nome, 'ref_id', r.id::text, 'itens', jsonb_array_length(r.itens),
                                     'estado', case when r.confirmado_para = d then 'confirmado'
                                                    when d = r.proxima_entrega and v_hoje >= d - 1 then 'por_confirmar'
                                                    else 'agendado' end,
                                     'precisa_confirmar', d = r.proxima_entrega,
                                     'confirmado', r.confirmado_para = d);
      end if;
      d := d + 7;
    end loop;
  end loop;

  -- Farmácia: lembretes mensais ligados (só avisam; nada é pedido sem o cliente).
  for r in
    select l.id, l.proximo_em, rs.name as loja
      from public.farmacia_lembretes l
      left join public.restaurants rs on rs.id = l.restaurant_id
     where l.user_id = p_uid and l.ativo
  loop
    d := r.proximo_em;
    while d <= p_ate loop
      if d >= p_de then
        v := v || jsonb_build_object('tipo', 'farmacia', 'data', d, 'hora', null, 'nome', r.loja,
                                     'ref_id', r.id::text, 'estado', 'lembrete',
                                     'precisa_confirmar', false, 'confirmado', false);
      end if;
      d := (d + interval '1 month')::date;
    end loop;
  end loop;

  return coalesce((select jsonb_agg(e order by e ->> 'data', coalesce(e ->> 'hora', '99'), e ->> 'tipo')
                     from jsonb_array_elements(v) e), '[]'::jsonb);
end $$;

-- 4) Funções do cliente ---------------------------------------------------------------------------
create or replace function public.plano_casa_calendario(p_dias integer default 14)
returns jsonb language plpgsql stable security definer set search_path = public, pg_temp as $$
declare v_uid uuid := auth.uid(); v_hoje date := (now() at time zone 'Europe/Lisbon')::date;
begin
  if v_uid is null then raise exception 'SEM_SESSAO: Tem de entrar na sua conta.' using errcode = '42501'; end if;
  if not public._plano_casa_ligado() then return '[]'::jsonb; end if;
  return public._plano_casa_eventos(v_uid, v_hoje, v_hoje + greatest(1, least(coalesce(p_dias, 14), 31)) - 1);
end $$;

create or replace function public.plano_casa_cabaz_criar(p_order_id text, p_dia integer, p_nome text default null)
returns uuid language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_uid uuid := auth.uid(); v_id uuid; o record; v_itens jsonb;
  v_hoje date := (now() at time zone 'Europe/Lisbon')::date;
begin
  if v_uid is null then raise exception 'SEM_SESSAO: Tem de entrar na sua conta.' using errcode = '42501'; end if;
  if not public._plano_casa_ligado() then
    raise exception 'DESLIGADO: A Casa no automático ainda não está disponível.' using errcode = 'P0001';
  end if;
  if p_dia is null or p_dia < 1 or p_dia > 7 then
    raise exception 'DIA_INVALIDO: Escolha um dia da semana.' using errcode = 'P0001';
  end if;
  select id, user_id, status, service_type, vendor_name, items into o from public.orders where id = p_order_id;
  if o.id is null or o.user_id is distinct from v_uid then
    raise exception 'NAO_ENCONTRADO: Pedido não encontrado.' using errcode = 'P0002';
  end if;
  if o.status is distinct from 'delivered' or o.service_type not in ('storeShopping', 'restaurant') then
    raise exception 'PEDIDO_INVALIDO: Só um pedido entregue de mercado, loja ou restaurante serve de cabaz.' using errcode = 'P0001';
  end if;
  if (select count(*) from public.plano_casa_cabazes where user_id = v_uid and ativo)
       >= greatest(1, least(public._plano_casa_int('plano_casa_max_cabazes', 3), 10)) then
    raise exception 'DEMASIADOS_CABAZES: Já tem o máximo de cabazes ligados.' using errcode = 'P0001';
  end if;
  select coalesce(jsonb_agg(jsonb_build_object('nome', coalesce(i ->> 'name', '?'),
                                               'quantidade', coalesce((i ->> 'quantity')::numeric, 1))), '[]'::jsonb)
    into v_itens
    from jsonb_array_elements(case when jsonb_typeof(o.items) = 'array' then o.items else '[]'::jsonb end) i;
  if jsonb_array_length(v_itens) = 0 then
    raise exception 'PEDIDO_INVALIDO: O pedido não tem artigos.' using errcode = 'P0001';
  end if;
  insert into public.plano_casa_cabazes (user_id, nome, order_id, loja, itens, dia_semana, proxima_entrega)
  values (v_uid, coalesce(nullif(left(btrim(p_nome), 60), ''), 'Cabaz da semana'), o.id, o.vendor_name, v_itens,
          p_dia, public._plano_casa_proxima(p_dia, v_hoje))
  returning id into v_id;
  insert into public.plano_casa_utilizadores (user_id) values (v_uid) on conflict (user_id) do nothing;
  insert into public.plano_casa_eventos (user_id, cabaz_id, tipo, para, detalhe)
  values (v_uid, v_id, 'criado', public._plano_casa_proxima(p_dia, v_hoje),
          jsonb_build_object('order_id', o.id, 'dia_semana', p_dia, 'itens', jsonb_array_length(v_itens)));
  return v_id;
end $$;

create or replace function public.plano_casa_cabaz_mudar_dia(p_id uuid, p_dia integer)
returns date language plpgsql security definer set search_path = public, pg_temp as $$
declare v_uid uuid := auth.uid(); v_prox date; v_hoje date := (now() at time zone 'Europe/Lisbon')::date;
begin
  if v_uid is null then raise exception 'SEM_SESSAO: Tem de entrar na sua conta.' using errcode = '42501'; end if;
  if not public._plano_casa_ligado() then
    raise exception 'DESLIGADO: A Casa no automático ainda não está disponível.' using errcode = 'P0001';
  end if;
  if p_dia is null or p_dia < 1 or p_dia > 7 then
    raise exception 'DIA_INVALIDO: Escolha um dia da semana.' using errcode = 'P0001';
  end if;
  v_prox := public._plano_casa_proxima(p_dia, v_hoje);
  update public.plano_casa_cabazes
     set dia_semana = p_dia, proxima_entrega = v_prox, confirmado_para = null, confirmado_em = null,
         vespera_aviso_para = null, updated_at = now()
   where id = p_id and user_id = v_uid and ativo;
  if not found then raise exception 'NAO_ENCONTRADO: Cabaz não encontrado.' using errcode = 'P0002'; end if;
  insert into public.plano_casa_eventos (user_id, cabaz_id, tipo, para, detalhe)
  values (v_uid, p_id, 'mudou_dia', v_prox, jsonb_build_object('dia_semana', p_dia));
  return v_prox;
end $$;

create or replace function public.plano_casa_cabaz_desligar(p_id uuid)
returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare v_uid uuid := auth.uid();
begin
  if v_uid is null then raise exception 'SEM_SESSAO: Tem de entrar na sua conta.' using errcode = '42501'; end if;
  update public.plano_casa_cabazes set ativo = false, updated_at = now()
   where id = p_id and (user_id = v_uid or public.is_admin()) and ativo;
  if not found then raise exception 'NAO_ENCONTRADO: Cabaz não encontrado.' using errcode = 'P0002'; end if;
  insert into public.plano_casa_eventos (user_id, cabaz_id, tipo, detalhe)
  select user_id, id, 'desligado', jsonb_build_object('por', case when user_id = v_uid then 'cliente' else 'admin' end)
    from public.plano_casa_cabazes where id = p_id;
end $$;

-- Confirmar a entrega desta semana (na véspera ou no próprio dia). Não compra nada: devolve o
-- pedido antigo para a app encher o carrinho; o cliente paga no checkout de sempre.
create or replace function public.plano_casa_cabaz_confirmar(p_id uuid)
returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare v_uid uuid := auth.uid(); c record; v_hoje date := (now() at time zone 'Europe/Lisbon')::date;
begin
  if v_uid is null then raise exception 'SEM_SESSAO: Tem de entrar na sua conta.' using errcode = '42501'; end if;
  if not public._plano_casa_ligado() then
    raise exception 'DESLIGADO: A Casa no automático ainda não está disponível.' using errcode = 'P0001';
  end if;
  select * into c from public.plano_casa_cabazes where id = p_id and user_id = v_uid and ativo for update;
  if c.id is null then raise exception 'NAO_ENCONTRADO: Cabaz não encontrado.' using errcode = 'P0002'; end if;
  if v_hoje < c.proxima_entrega - 1 or v_hoje > c.proxima_entrega then
    raise exception 'FORA_DE_TEMPO: Só pode confirmar na véspera ou no próprio dia.' using errcode = 'P0001';
  end if;
  if c.confirmado_para is distinct from c.proxima_entrega then
    update public.plano_casa_cabazes set confirmado_para = c.proxima_entrega, confirmado_em = now(), updated_at = now()
     where id = c.id;
    insert into public.plano_casa_eventos (user_id, cabaz_id, tipo, para)
    values (v_uid, c.id, 'confirmado', c.proxima_entrega);
  end if;
  return jsonb_build_object('order_id', c.order_id, 'para', c.proxima_entrega);
end $$;

-- Saltar a entrega desta semana (fica para a semana seguinte).
create or replace function public.plano_casa_cabaz_saltar(p_id uuid)
returns date language plpgsql security definer set search_path = public, pg_temp as $$
declare v_uid uuid := auth.uid(); c record;
begin
  if v_uid is null then raise exception 'SEM_SESSAO: Tem de entrar na sua conta.' using errcode = '42501'; end if;
  if not public._plano_casa_ligado() then
    raise exception 'DESLIGADO: A Casa no automático ainda não está disponível.' using errcode = 'P0001';
  end if;
  select * into c from public.plano_casa_cabazes where id = p_id and user_id = v_uid and ativo for update;
  if c.id is null then raise exception 'NAO_ENCONTRADO: Cabaz não encontrado.' using errcode = 'P0002'; end if;
  update public.plano_casa_cabazes
     set proxima_entrega = c.proxima_entrega + 7, confirmado_para = null, confirmado_em = null,
         vespera_aviso_para = null, updated_at = now()
   where id = c.id;
  insert into public.plano_casa_eventos (user_id, cabaz_id, tipo, para)
  values (v_uid, c.id, 'saltado_cliente', c.proxima_entrega);
  return c.proxima_entrega + 7;
end $$;

create or replace function public.plano_casa_resumo_definir(p_ligado boolean)
returns boolean language plpgsql security definer set search_path = public, pg_temp as $$
declare v_uid uuid := auth.uid();
begin
  if v_uid is null then raise exception 'SEM_SESSAO: Tem de entrar na sua conta.' using errcode = '42501'; end if;
  insert into public.plano_casa_utilizadores (user_id, resumo_domingo) values (v_uid, coalesce(p_ligado, false))
  on conflict (user_id) do update set resumo_domingo = excluded.resumo_domingo, updated_at = now();
  return coalesce(p_ligado, false);
end $$;

-- Resumo da semana que começa em p_seg (segunda) a quem o quer. Uma vez por cliente e semana
-- (índice único); só se avisa quem tem alguma coisa nessa semana. Devolve quantos avisou.
create or replace function public._plano_casa_resumo(p_seg date)
returns integer language plpgsql security definer set search_path = public, pg_temp as $$
declare r record; v_ev jsonb; n_l int; n_c int; n_f int; v_partes text[]; n integer := 0; v_id uuid;
begin
  for r in select u.user_id from public.plano_casa_utilizadores u
            where u.resumo_domingo
              and not exists (select 1 from public.plano_casa_eventos e
                               where e.user_id = u.user_id and e.tipo = 'resumo_domingo' and e.para = p_seg) loop
    v_ev := public._plano_casa_eventos(r.user_id, p_seg, p_seg + 6);
    select count(*) filter (where e ->> 'tipo' = 'limpeza'), count(*) filter (where e ->> 'tipo' = 'cabaz'),
           count(*) filter (where e ->> 'tipo' = 'farmacia')
      into n_l, n_c, n_f from jsonb_array_elements(v_ev) e;
    v_id := null;
    insert into public.plano_casa_eventos (user_id, tipo, para, detalhe)
    values (r.user_id, 'resumo_domingo', p_seg,
            jsonb_build_object('limpeza', n_l, 'cabaz', n_c, 'farmacia', n_f, 'enviado', (n_l + n_c + n_f) > 0))
    on conflict do nothing
    returning id into v_id;
    if v_id is not null and (n_l + n_c + n_f) > 0 then
      v_partes := array[]::text[];
      if n_l > 0 then v_partes := v_partes || (n_l || case when n_l = 1 then ' limpeza' else ' limpezas' end); end if;
      if n_c > 0 then v_partes := v_partes || (n_c || case when n_c = 1 then ' cabaz' else ' cabazes' end); end if;
      if n_f > 0 then v_partes := v_partes || (n_f || case when n_f = 1 then ' lembrete da farmácia' else ' lembretes da farmácia' end); end if;
      perform public._plano_casa_avisar(r.user_id, 'plano_casa_resumo', 'A sua semana em casa',
        'Esta semana: ' || array_to_string(v_partes, ', ') || '. Toque para ver o calendário.', p_seg::text);
      n := n + 1;
    end if;
  end loop;
  return n;
end $$;

-- 5) De hora a hora ------------------------------------------------------------------------------
create or replace function public.plano_casa_tick()
returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_agora timestamp := now() at time zone 'Europe/Lisbon';
  v_hoje date := (now() at time zone 'Europe/Lisbon')::date;
  v_hora integer := extract(hour from (now() at time zone 'Europe/Lisbon'))::int;
  r record;
  n_virados int := 0; n_saltados int := 0; n_avisos int := 0; n_resumos int := 0;
begin
  if not public._plano_casa_ligado() then return jsonb_build_object('ligado', false); end if;

  -- a) Virar a semana: dia de entrega já passou. Sem confirmação NÃO se compra (fica saltado).
  for r in select * from public.plano_casa_cabazes where ativo and proxima_entrega < v_hoje for update loop
    if r.confirmado_para is distinct from r.proxima_entrega then
      insert into public.plano_casa_eventos (user_id, cabaz_id, tipo, para, detalhe)
      values (r.user_id, r.id, 'saltado', r.proxima_entrega, '{"motivo":"sem_confirmacao"}');
      n_saltados := n_saltados + 1;
    end if;
    update public.plano_casa_cabazes
       set proxima_entrega = r.proxima_entrega + 7 * ceil((v_hoje - r.proxima_entrega) / 7.0)::int,
           confirmado_para = null, confirmado_em = null, vespera_aviso_para = null, updated_at = now()
     where id = r.id;
    n_virados := n_virados + 1;
  end loop;

  -- b) Véspera: amanhã é dia do cabaz e ainda não está confirmado.
  if v_hora >= greatest(0, least(public._plano_casa_int('plano_casa_vespera_hora', 18), 23)) then
    for r in select * from public.plano_casa_cabazes
              where ativo and proxima_entrega = v_hoje + 1
                and confirmado_para is distinct from proxima_entrega
                and vespera_aviso_para is distinct from proxima_entrega
              for update loop
      update public.plano_casa_cabazes set vespera_aviso_para = r.proxima_entrega, updated_at = now() where id = r.id;
      insert into public.plano_casa_eventos (user_id, cabaz_id, tipo, para)
      values (r.user_id, r.id, 'aviso_vespera', r.proxima_entrega);
      perform public._plano_casa_avisar(r.user_id, 'plano_casa_vespera',
        'Amanhã é dia de encomendar o seu cabaz',
        'Confirme o ' || r.nome || coalesce(' (' || r.loja || ')', '') ||
        ' hoje ou amanhã e o pedido segue logo para a loja. Sem a sua confirmação não fazemos a compra.', r.id::text);
      n_avisos := n_avisos + 1;
    end loop;
  end if;

  -- c) Domingo: resumo da semana que vem (segunda a domingo), uma vez por cliente.
  if extract(isodow from v_agora)::int = 7
     and v_hora >= greatest(0, least(public._plano_casa_int('plano_casa_resumo_hora', 19), 23)) then
    n_resumos := public._plano_casa_resumo(v_hoje + 1);
  end if;

  return jsonb_build_object('ligado', true, 'virados', n_virados, 'saltados', n_saltados,
                            'avisos_vespera', n_avisos, 'resumos', n_resumos);
end $$;

-- 6) Painel (só admin) ---------------------------------------------------------------------------
create or replace function public.plano_casa_admin_resumo()
returns jsonb language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  if not public.is_admin() then raise exception 'SO_ADMIN' using errcode = '42501'; end if;
  return jsonb_build_object(
    'ligado', public._plano_casa_ligado(),
    'vespera_hora', public._plano_casa_int('plano_casa_vespera_hora', 18),
    'resumo_hora', public._plano_casa_int('plano_casa_resumo_hora', 19),
    'max_cabazes', public._plano_casa_int('plano_casa_max_cabazes', 3),
    'cabazes_ativos', (select count(*) from public.plano_casa_cabazes where ativo),
    'clientes_com_cabaz', (select count(distinct user_id) from public.plano_casa_cabazes where ativo),
    'clientes_resumo', (select count(*) from public.plano_casa_utilizadores where resumo_domingo),
    'confirmados_30d', (select count(*) from public.plano_casa_eventos where tipo = 'confirmado' and created_at > now() - interval '30 days'),
    'saltados_30d', (select count(*) from public.plano_casa_eventos where tipo in ('saltado', 'saltado_cliente') and created_at > now() - interval '30 days'),
    'avisos_30d', (select count(*) from public.plano_casa_eventos where tipo = 'aviso_vespera' and created_at > now() - interval '30 days'),
    'resumos_30d', (select count(*) from public.plano_casa_eventos where tipo = 'resumo_domingo' and (detalhe ->> 'enviado')::boolean and created_at > now() - interval '30 days'));
end $$;

create or replace function public.plano_casa_admin_listar(p_limite integer default 200)
returns jsonb language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  if not public.is_admin() then raise exception 'SO_ADMIN' using errcode = '42501'; end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object(
             'id', c.id, 'nome', c.nome, 'loja', c.loja, 'itens', jsonb_array_length(c.itens),
             'dia_semana', c.dia_semana, 'ativo', c.ativo, 'proxima_entrega', c.proxima_entrega,
             'confirmado_para', c.confirmado_para, 'criado_em', c.created_at,
             'cliente', left(c.user_id::text, 8),
             'confirmados', (select count(*) from public.plano_casa_eventos e where e.cabaz_id = c.id and e.tipo = 'confirmado'),
             'saltados', (select count(*) from public.plano_casa_eventos e where e.cabaz_id = c.id and e.tipo in ('saltado', 'saltado_cliente')))
           order by c.created_at desc)
      from (select * from public.plano_casa_cabazes order by created_at desc
             limit greatest(1, least(coalesce(p_limite, 200), 1000))) c), '[]'::jsonb);
end $$;

-- 7) Permissões: só as funções novas -------------------------------------------------------------
revoke all on function public._plano_casa_ligado() from public, anon, authenticated;
revoke all on function public._plano_casa_int(text, integer) from public, anon, authenticated;
revoke all on function public._plano_casa_proxima(integer, date) from public, anon;
revoke all on function public._plano_casa_avisar(uuid, text, text, text, text) from public, anon, authenticated;
revoke all on function public._plano_casa_eventos(uuid, date, date) from public, anon, authenticated;
revoke all on function public.plano_casa_tick() from public, anon, authenticated;
revoke all on function public._plano_casa_resumo(date) from public, anon, authenticated;
revoke all on function public.plano_casa_calendario(integer) from public, anon;
revoke all on function public.plano_casa_cabaz_criar(text, integer, text) from public, anon;
revoke all on function public.plano_casa_cabaz_mudar_dia(uuid, integer) from public, anon;
revoke all on function public.plano_casa_cabaz_desligar(uuid) from public, anon;
revoke all on function public.plano_casa_cabaz_confirmar(uuid) from public, anon;
revoke all on function public.plano_casa_cabaz_saltar(uuid) from public, anon;
revoke all on function public.plano_casa_resumo_definir(boolean) from public, anon;
revoke all on function public.plano_casa_admin_resumo() from public, anon;
revoke all on function public.plano_casa_admin_listar(integer) from public, anon;
grant execute on function public.plano_casa_calendario(integer) to authenticated;
grant execute on function public.plano_casa_cabaz_criar(text, integer, text) to authenticated;
grant execute on function public.plano_casa_cabaz_mudar_dia(uuid, integer) to authenticated;
grant execute on function public.plano_casa_cabaz_desligar(uuid) to authenticated;
grant execute on function public.plano_casa_cabaz_confirmar(uuid) to authenticated;
grant execute on function public.plano_casa_cabaz_saltar(uuid) to authenticated;
grant execute on function public.plano_casa_resumo_definir(boolean) to authenticated;
grant execute on function public.plano_casa_admin_resumo() to authenticated;
grant execute on function public.plano_casa_admin_listar(integer) to authenticated;

-- 8) Tick de hora a hora (só se o pg_cron existir e o trabalho ainda não existir) -----------------
do $cron$ begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    if not exists (select 1 from cron.job where jobname = 'plano-casa-tick') then
      perform cron.schedule('plano-casa-tick', '17 * * * *', 'select public.plano_casa_tick()');
    end if;
  end if;
end $cron$;
