-- =============================================================================
-- Atendente de voz: chamadas de SAÍDA (missão hermes-vps-e-voz-saida-2026-12-07, bloco B).
--
-- A central da VPS (voz/atendente) já atendia o número da Bora. Agora também LIGA:
--   * à loja parceira com um pedido por aceitar há 5 min;
--   * ao restaurante com uma reserva sem resposta há 15 min;
--   * aos estafetas, um a um, quando um pedido está há 5 min à procura de estafeta.
-- Mesma voz e mesmo cérebro (voz-cerebro). Cada chamada fica em chamadas_voz com direcao='saida'.
--
-- Porta única: voz_ligar(p_numero, p_motivo, p_pedido_id, ...) põe a chamada na fila
-- voz_chamadas_saida; a central vai buscar a seguinte (voz_saida_reclamar, pela Edge
-- voz-ferramentas) e liga pelo Asterisk. O Hermes chama voz_ligar pela hermes-porta (rpc).
--
-- Limites (dentro da voz_ligar, valem para todos — Hermes, painel e regras):
--   * só números de lojas/restaurantes PARCEIROS, estafetas aprovados registados na base
--     e os números próprios da Bora listados em voz_definicoes (voz_saida_numeros_bora);
--   * nunca o número pessoal do Danilo (931 992 662), mesmo que apareça numa ficha;
--   * no máximo 1 chamada por número a cada 10 minutos;
--   * só entre as 08:00 e as 23:30 (hora de Lisboa).
--
-- Zona verde: as regras só LEEM pedidos, reservas e estafetas (nada de escrita nessas
-- tabelas, nada de dinheiro, nada do motor de despacho). Idempotente.
-- =============================================================================

-- ─── 1. chamadas_voz: direção da chamada ─────────────────────────────────────
alter table public.chamadas_voz
  add column if not exists direcao text not null default 'entrada' check (direcao in ('entrada','saida'));
alter table public.chamadas_voz add column if not exists motivo text;
alter table public.chamadas_voz add column if not exists saida_id uuid;
comment on column public.chamadas_voz.direcao is
  'entrada = alguém ligou para a Bora; saida = a Bora ligou (voz_ligar, 07/12/2026).';
comment on column public.chamadas_voz.motivo is 'Chamadas de saída: o motivo dito logo no início.';
create index if not exists chamadas_voz_direcao_idx on public.chamadas_voz (direcao, inicio desc);

-- ─── 2. Definições novas (painel: admin_voz_definir) ─────────────────────────
insert into public.voz_definicoes (key, value, description, category) values
  ('voz_saida_ativa', 'true'::jsonb,
   'Chamadas de SAÍDA (a Bora liga): desligado = a fila não anda, ninguém é chamado.', 'atendente_voz'),
  ('voz_saida_regras_ativas', 'true'::jsonb,
   'Regras automáticas de chamada: loja com pedido por aceitar há 5 min, reserva sem resposta há 15 min, falta de estafeta há 5 min (liga um a um).',
   'atendente_voz'),
  ('voz_saida_numeros_bora', '["937501673"]'::jsonb,
   'Números próprios da Bora para onde também se pode ligar (provas). Nunca o número pessoal do Danilo.',
   'atendente_voz')
on conflict (key) do nothing;

-- ─── 3. Fila das chamadas de saída ───────────────────────────────────────────
create table if not exists public.voz_chamadas_saida (
  id             uuid primary key default gen_random_uuid(),
  criado_em      timestamptz not null default now(),
  atualizado_em  timestamptz not null default now(),
  numero         text not null,                 -- só algarismos, com 351 à frente
  tel9           text not null,
  papel          text not null check (papel in ('loja','restaurante','estafeta','bora')),
  alvo_id        text,                          -- restaurants.id ou drivers.id
  nome           text,
  motivo_tipo    text not null default 'manual'
                 check (motivo_tipo in ('loja_por_aceitar','reserva_sem_resposta','falta_estafeta','manual','teste')),
  motivo         text not null check (length(motivo) between 3 and 400),
  pedido_id      text,
  reserva_id     uuid,
  origem         text not null default 'hermes',
  pedido_por     uuid,
  estado         text not null default 'pendente'
                 check (estado in ('pendente','a_ligar','em_curso','concluida','sem_resposta','falhou','cancelada')),
  tentativa_em   timestamptz,
  chamada_id     uuid references public.chamadas_voz(id) on delete set null,
  erro           text,
  teste          boolean not null default false
);
comment on table public.voz_chamadas_saida is
  'Fila das chamadas de saída do atendente de voz (07/12/2026). voz_ligar põe aqui; a central da VPS reclama a seguinte e liga pelo Asterisk/Zadarma.';
create index if not exists voz_chamadas_saida_estado_idx on public.voz_chamadas_saida (estado, criado_em);
create index if not exists voz_chamadas_saida_tel9_idx on public.voz_chamadas_saida (tel9, criado_em desc);
create index if not exists voz_chamadas_saida_pedido_idx on public.voz_chamadas_saida (pedido_id) where pedido_id is not null;
create index if not exists voz_chamadas_saida_reserva_idx on public.voz_chamadas_saida (reserva_id) where reserva_id is not null;

alter table public.voz_chamadas_saida enable row level security;
revoke all on public.voz_chamadas_saida from anon;
create policy voz_chamadas_saida_admin_ler on public.voz_chamadas_saida
  for select to authenticated using (public.is_admin());

-- ─── 4. Quem chama: admin, servidor (service_role) ou o próprio banco (cron) ──
create or replace function public._voz_saida_quem_pode()
returns boolean language sql stable security definer set search_path = public as $$
  select coalesce(public.is_admin(), false)
      or coalesce(auth.role(), '') = 'service_role'
      or session_user in ('postgres', 'supabase_admin')
$$;

-- ─── 5. voz_ligar: a porta única ─────────────────────────────────────────────
create or replace function public.voz_ligar(
  p_numero      text,
  p_motivo      text,
  p_pedido_id   text default null,
  p_motivo_tipo text default 'manual',
  p_reserva_id  uuid default null,
  p_origem      text default 'hermes',
  p_teste       boolean default false)
returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_dig   text := regexp_replace(coalesce(p_numero, ''), '\D', '', 'g');
  v9      text;
  v_num   text;
  v_papel text;
  v_alvo  text;
  v_nome  text;
  v_hora  time := (now() at time zone 'Europe/Lisbon')::time;
  v_def   jsonb;
  v_id    uuid;
  r       record;
begin
  if not public._voz_saida_quem_pode() then
    return jsonb_build_object('ok', false, 'erro', 'sem_permissao');
  end if;
  if v_dig like '00%' then v_dig := substr(v_dig, 3); end if;
  if length(v_dig) = 9 then v_dig := '351' || v_dig; end if;
  if v_dig !~ '^3519[1236]\d{7}$' and v_dig !~ '^3512\d{8}$' then
    return jsonb_build_object('ok', false, 'erro', 'numero_invalido', 'detalhe', 'só números portugueses (móvel 9x ou fixo 2x)');
  end if;
  v9 := right(v_dig, 9);
  v_num := v_dig;
  -- Nunca o número pessoal do Danilo.
  if v9 = '931992662' then
    return jsonb_build_object('ok', false, 'erro', 'numero_bloqueado', 'detalhe', 'número pessoal do dono: nunca se liga');
  end if;
  if coalesce(trim(p_motivo), '') = '' or length(trim(p_motivo)) < 3 then
    return jsonb_build_object('ok', false, 'erro', 'sem_motivo');
  end if;
  if coalesce(p_motivo_tipo, 'manual') not in ('loja_por_aceitar','reserva_sem_resposta','falta_estafeta','manual','teste') then
    return jsonb_build_object('ok', false, 'erro', 'motivo_tipo_invalido');
  end if;

  -- Interruptor geral.
  select value into v_def from public.voz_definicoes where key = 'voz_saida_ativa';
  if v_def is distinct from 'true'::jsonb then
    return jsonb_build_object('ok', false, 'erro', 'saida_desligada', 'detalhe', 'chamadas de saída desligadas no painel');
  end if;

  -- Só números conhecidos: loja/restaurante parceiro, estafeta aprovado, número da Bora.
  select id, name, category into r from public.restaurants
   where coalesce(is_partner, false)
     and (public.voz_tel9(phone) = v9 or public.voz_tel9(alert_call_phone) = v9)
   order by (approval_status = 'approved') desc limit 1;
  if found then
    v_papel := case when r.category = 'restaurant' then 'restaurante' else 'loja' end;
    v_alvo := r.id; v_nome := r.name;
  else
    select id, name into r from public.drivers
     where public.voz_tel9(phone) = v9 and deleted_at is null
       and coalesce(approval_status, '') = 'approved' and not coalesce(is_banned, false)
     limit 1;
    if found then
      v_papel := 'estafeta'; v_alvo := r.id::text; v_nome := split_part(coalesce(r.name, ''), ' ', 1);
    else
      select value into v_def from public.voz_definicoes where key = 'voz_saida_numeros_bora';
      if exists (select 1 from jsonb_array_elements_text(coalesce(v_def, '[]'::jsonb)) e
                  where public.voz_tel9(e) = v9) then
        v_papel := 'bora'; v_nome := 'Bora';
      end if;
    end if;
  end if;
  if v_papel is null then
    return jsonb_build_object('ok', false, 'erro', 'numero_nao_autorizado',
      'detalhe', 'só se liga a lojas/restaurantes parceiros, estafetas aprovados ou números da Bora');
  end if;

  -- Horário: 08:00 às 23:30 de Lisboa.
  if v_hora < time '08:00' or v_hora > time '23:30' then
    return jsonb_build_object('ok', false, 'erro', 'fora_de_horas', 'detalhe', 'só entre as 08:00 e as 23:30 (Lisboa)');
  end if;

  -- 1 chamada por número a cada 10 min (conta tudo menos as canceladas antes de ligar).
  if exists (select 1 from public.voz_chamadas_saida s
              where s.tel9 = v9 and s.criado_em > now() - interval '10 minutes'
                and s.estado <> 'cancelada') then
    return jsonb_build_object('ok', false, 'erro', 'limite_10_min', 'detalhe', 'já houve chamada para este número nos últimos 10 minutos');
  end if;

  insert into public.voz_chamadas_saida (numero, tel9, papel, alvo_id, nome, motivo_tipo, motivo,
                                         pedido_id, reserva_id, origem, pedido_por, teste)
  values (v_num, v9, v_papel, v_alvo, v_nome, coalesce(p_motivo_tipo, 'manual'), left(trim(p_motivo), 400),
          nullif(p_pedido_id, ''), p_reserva_id, left(coalesce(nullif(p_origem, ''), 'hermes'), 40),
          auth.uid(), coalesce(p_teste, false))
  returning id into v_id;
  return jsonb_build_object('ok', true, 'id', v_id, 'papel', v_papel, 'nome', v_nome, 'estado', 'pendente');
end $$;
comment on function public.voz_ligar(text, text, text, text, uuid, text, boolean) is
  'Põe uma chamada de saída na fila do atendente de voz. Só números de parceiros/estafetas/Bora, nunca o 931992662, 1 por número a cada 10 min, 08:00-23:30 Lisboa. Devolve {ok, id} ou {ok:false, erro}.';

-- ─── 6. A central reclama a chamada seguinte (pela Edge voz-ferramentas) ──────
create or replace function public.voz_saida_reclamar()
returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_hora time := (now() at time zone 'Europe/Lisbon')::time;
  r public.voz_chamadas_saida%rowtype;
begin
  if not public._voz_saida_quem_pode() then raise exception 'so servidor' using errcode = '42501'; end if;
  -- Arrumar: pendentes com mais de 15 min já não fazem sentido; "a ligar" há 3 min sem chamada = sem resposta.
  update public.voz_chamadas_saida set estado = 'cancelada', erro = coalesce(erro, 'expirou na fila (15 min)'), atualizado_em = now()
   where estado = 'pendente' and criado_em < now() - interval '15 minutes';
  update public.voz_chamadas_saida set estado = 'sem_resposta', erro = coalesce(erro, 'sem atender em 3 min'), atualizado_em = now()
   where estado = 'a_ligar' and tentativa_em < now() - interval '3 minutes';
  if (select value from public.voz_definicoes where key = 'voz_saida_ativa') is distinct from 'true'::jsonb
     or v_hora < time '08:00' or v_hora > time '23:30' then
    return jsonb_build_object('ok', true, 'chamada', null);
  end if;
  select * into r from public.voz_chamadas_saida
   where estado = 'pendente' order by criado_em limit 1 for update skip locked;
  if not found then return jsonb_build_object('ok', true, 'chamada', null); end if;
  update public.voz_chamadas_saida set estado = 'a_ligar', tentativa_em = now(), atualizado_em = now() where id = r.id;
  return jsonb_build_object('ok', true, 'chamada', jsonb_build_object(
    'id', r.id, 'numero', r.numero, 'papel', r.papel, 'nome', r.nome, 'motivo_tipo', r.motivo_tipo,
    'motivo', r.motivo, 'pedido_id', r.pedido_id, 'reserva_id', r.reserva_id, 'teste', r.teste));
end $$;

-- ─── 7. A central conta como correu (e liga a linha da chamada à fila) ───────
create or replace function public.voz_saida_estado(
  p_id uuid, p_estado text, p_erro text default null, p_chamada_id uuid default null)
returns jsonb
language plpgsql security definer set search_path = public as $$
declare r public.voz_chamadas_saida%rowtype;
begin
  if not public._voz_saida_quem_pode() then raise exception 'so servidor' using errcode = '42501'; end if;
  if p_estado not in ('a_ligar','em_curso','concluida','sem_resposta','falhou','cancelada') then
    return jsonb_build_object('ok', false, 'erro', 'estado_invalido');
  end if;
  update public.voz_chamadas_saida
     set estado = p_estado, erro = coalesce(left(p_erro, 500), erro),
         chamada_id = coalesce(p_chamada_id, chamada_id), atualizado_em = now()
   where id = p_id
  returning * into r;
  if not found then return jsonb_build_object('ok', false, 'erro', 'nao_existe'); end if;
  if p_chamada_id is not null then
    update public.chamadas_voz
       set direcao = 'saida', motivo = r.motivo, saida_id = r.id, teste = teste or r.teste,
           nome_identificado = coalesce(nome_identificado, r.nome)
     where id = p_chamada_id;
  end if;
  return jsonb_build_object('ok', true, 'id', r.id, 'estado', r.estado, 'motivo', r.motivo,
    'motivo_tipo', r.motivo_tipo, 'papel', r.papel, 'nome', r.nome, 'pedido_id', r.pedido_id, 'teste', r.teste);
end $$;

-- ─── 8. Regras automáticas (cron de minuto a minuto) ─────────────────────────
create or replace function public.voz_saida_regras()
returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  r record; d record; res jsonb;
  n_loja int := 0; n_reserva int := 0; n_estafeta int := 0;
begin
  if not public._voz_saida_quem_pode() then raise exception 'so servidor' using errcode = '42501'; end if;
  if (select value from public.voz_definicoes where key = 'voz_saida_regras_ativas') is distinct from 'true'::jsonb
     or (select value from public.voz_definicoes where key = 'voz_saida_ativa') is distinct from 'true'::jsonb then
    return jsonb_build_object('ok', true, 'desligado', true);
  end if;

  -- (a) Loja parceira com pedido por aceitar há 5 min (uma chamada por pedido).
  for r in
    select o.id, coalesce(nullif(rs.alert_call_phone, ''), rs.phone) as tel
      from public.orders o
      join public.restaurants rs on rs.id = o.restaurant_id
     where o.status = 'created'
       and o.scheduled_for is null
       and o.created_at < now() - interval '5 minutes'
       and o.created_at > now() - interval '30 minutes'
       and coalesce(rs.is_partner, false)
       and coalesce(coalesce(nullif(rs.alert_call_phone, ''), rs.phone), '') <> ''
       and not exists (select 1 from public.voz_chamadas_saida s
                        where s.pedido_id = o.id and s.motivo_tipo = 'loja_por_aceitar')
     limit 5
  loop
    begin
      res := public.voz_ligar(r.tel,
        'Tem um pedido à espera de ser aceite na vossa app da Bora há mais de 5 minutos. Consegue ver, por favor?',
        r.id, 'loja_por_aceitar', null, 'regra-loja-5min');
      if (res->>'ok')::boolean then n_loja := n_loja + 1; end if;
    exception when others then raise notice 'voz_saida_regras loja: %', sqlerrm;
    end;
  end loop;

  -- (b) Reserva sem resposta há 15 min (uma chamada por reserva).
  for r in
    select v.id, coalesce(nullif(rs.alert_call_phone, ''), rs.phone) as tel
      from public.reservations v
      join public.restaurants rs on rs.id = v.restaurant_id
     where v.status = 'pending'
       and v.created_at < now() - interval '15 minutes'
       and v.created_at > now() - interval '2 hours'
       and coalesce(coalesce(nullif(rs.alert_call_phone, ''), rs.phone), '') <> ''
       and not exists (select 1 from public.voz_chamadas_saida s where s.reserva_id = v.id)
     limit 5
  loop
    begin
      res := public.voz_ligar(r.tel,
        'Tem um pedido de reserva sem resposta há mais de 15 minutos na vossa app da Bora. Consegue aceitar ou recusar, por favor?',
        null, 'reserva_sem_resposta', r.id, 'regra-reserva-15min');
      if (res->>'ok')::boolean then n_reserva := n_reserva + 1; end if;
    exception when others then raise notice 'voz_saida_regras reserva: %', sqlerrm;
    end;
  end loop;

  -- (c) Pedido há 5 min à procura de estafeta: liga aos estafetas UM A UM (no máximo 6 por pedido),
  --     só quando a chamada anterior desse pedido já acabou.
  for r in
    select o.id, o.vendor_name
      from public.orders o
     where o.status = 'callingDriver'
       and coalesce(o.assigned_driver_id, '') = ''
       and coalesce(o.status_updated_at, o.created_at) < now() - interval '5 minutes'
       and o.created_at > now() - interval '3 hours'
       and not exists (select 1 from public.voz_chamadas_saida s
                        where s.pedido_id = o.id and s.motivo_tipo = 'falta_estafeta'
                          and (s.estado in ('pendente','a_ligar','em_curso') or s.atualizado_em > now() - interval '1 minute'))
       and (select count(*) from public.voz_chamadas_saida s
             where s.pedido_id = o.id and s.motivo_tipo = 'falta_estafeta') < 6
     limit 3
  loop
    for d in
      select dr.id, dr.phone
        from public.drivers dr
       where dr.deleted_at is null
         and coalesce(dr.approval_status, '') = 'approved'
         and not coalesce(dr.is_banned, false)
         and coalesce(dr.phone, '') <> ''
         and public.voz_tel9(dr.phone) <> '931992662'
         and not exists (select 1 from public.voz_chamadas_saida s
                          where s.pedido_id = r.id and s.motivo_tipo = 'falta_estafeta'
                            and s.tel9 = public.voz_tel9(dr.phone))
         and not exists (select 1 from public.voz_chamadas_saida s
                          where s.tel9 = public.voz_tel9(dr.phone) and s.criado_em > now() - interval '10 minutes')
       order by coalesce(dr.is_online, false) desc, dr.last_heartbeat_at desc nulls last
       limit 1
    loop
      begin
        res := public.voz_ligar(d.phone,
          'Há um pedido' || coalesce(' de ' || nullif(r.vendor_name, ''), '') ||
          ' à espera de estafeta há mais de 5 minutos. Pode abrir a app da Bora e aceitar, por favor?',
          r.id, 'falta_estafeta', null, 'regra-estafeta-5min');
        if (res->>'ok')::boolean then n_estafeta := n_estafeta + 1; end if;
      exception when others then raise notice 'voz_saida_regras estafeta: %', sqlerrm;
      end;
    end loop;
  end loop;

  return jsonb_build_object('ok', true, 'loja', n_loja, 'reserva', n_reserva, 'estafeta', n_estafeta);
end $$;

-- ─── 9. Painel: lista com a direção e a fila de saída ────────────────────────
create or replace function public.admin_chamadas_voz_v2(
  p_estado text default null, p_limite integer default 100, p_incluir_teste boolean default true,
  p_direcao text default null)
returns table(id uuid, inicio timestamptz, duracao_s integer, telefone text, papel text, nome_identificado text,
              estado text, etiquetas text[], resumo text, custo_usd numeric, motor text, tem_audio boolean,
              teste boolean, revisto_em timestamptz, falas integer, direcao text, motivo text)
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.is_admin() then raise exception 'so admin' using errcode = '42501'; end if;
  return query
  select c.id, c.inicio, c.duracao_s, c.telefone, c.papel, c.nome_identificado, c.estado, c.etiquetas,
         c.resumo, c.custo_usd, c.motor, c.audio_path is not null, c.teste, c.revisto_em,
         (select count(*)::int from public.chamadas_voz_falas f where f.chamada_id = c.id),
         c.direcao, c.motivo
    from public.chamadas_voz c
   where (p_estado is null or p_estado = '' or c.estado = p_estado)
     and (coalesce(p_incluir_teste, true) or not c.teste)
     and (p_direcao is null or p_direcao = '' or c.direcao = p_direcao)
   order by c.inicio desc
   limit greatest(1, least(coalesce(p_limite, 100), 1000));
end $$;

create or replace function public.admin_voz_saidas(p_limite integer default 50)
returns setof public.voz_chamadas_saida
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.is_admin() then raise exception 'so admin' using errcode = '42501'; end if;
  return query select * from public.voz_chamadas_saida
   order by criado_em desc limit greatest(1, least(coalesce(p_limite, 50), 500));
end $$;

-- Ligar à mão pelo painel (mesmos limites da voz_ligar; fica auditado).
create or replace function public.admin_voz_ligar(p_numero text, p_motivo text, p_teste boolean default false)
returns jsonb
language plpgsql security definer set search_path = public as $$
declare v jsonb;
begin
  if not public.is_admin() then raise exception 'so admin' using errcode = '42501'; end if;
  v := public.voz_ligar(p_numero, p_motivo, null, case when p_teste then 'teste' else 'manual' end, null, 'painel', p_teste);
  perform public.log_admin_action('voz_ligar'::text, 'voz_chamadas_saida'::text, coalesce(v->>'id', ''),
    jsonb_build_object('numero_fim', right(regexp_replace(coalesce(p_numero, ''), '\D', '', 'g'), 3), 'resultado', v));
  return v;
end $$;

-- Definições novas no painel: admin_voz_definir passa a aceitar as 3 chaves de saída.
create or replace function public.admin_voz_definir(p_key text, p_value jsonb)
returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_antes jsonb;
begin
  if not public.is_admin() then raise exception 'so admin' using errcode = '42501'; end if;
  if p_key not in ('voz_atendente_ativo','voz_saudacao','voz_voz','voz_motor','voz_motor_reserva',
                   'voz_opus_teto_chamada_eur','voz_opus_teto_dia_eur','voz_duracao_max_min',
                   'voz_email_suporte','voz_linhas_simultaneas',
                   'voz_saida_ativa','voz_saida_regras_ativas','voz_saida_numeros_bora') then
    raise exception 'definicao nao permitida: %', p_key;
  end if;
  if p_key in ('voz_atendente_ativo','voz_saida_ativa','voz_saida_regras_ativas') and jsonb_typeof(p_value) <> 'boolean' then
    raise exception 'tem de ser verdadeiro/falso';
  end if;
  if p_key = 'voz_saida_numeros_bora' and (jsonb_typeof(p_value) <> 'array'
     or exists (select 1 from jsonb_array_elements_text(p_value) e where public.voz_tel9(e) = '931992662')) then
    raise exception 'lista de numeros da Bora (nunca o numero pessoal do Danilo)';
  end if;
  if p_key in ('voz_opus_teto_chamada_eur','voz_opus_teto_dia_eur','voz_duracao_max_min','voz_linhas_simultaneas')
     and (jsonb_typeof(p_value) <> 'number' or (p_value)::text::numeric <= 0 or (p_value)::text::numeric > 100) then
    raise exception 'numero entre 0 e 100';
  end if;
  if p_key = 'voz_saudacao' and (jsonb_typeof(p_value) <> 'string'
     or p_value #>> '{}' not ilike '%assistente virtual%' or p_value #>> '{}' not ilike '%gravad%') then
    raise exception 'a saudacao tem de dizer "assistente virtual" e que a chamada e gravada (lei)';
  end if;
  if p_key = 'voz_voz' and p_value #>> '{}' not in ('pt-PT-RaquelNeural','pt-PT-DuarteNeural') then
    raise exception 'voz tem de ser pt-PT (RaquelNeural ou DuarteNeural)';
  end if;
  select value into v_antes from public.voz_definicoes where key = p_key;
  update public.voz_definicoes set value = p_value, updated_at = now(), updated_by = auth.uid() where key = p_key;
  perform public.log_admin_action('voz_definir'::text, 'voz_definicoes'::text, p_key,
    jsonb_build_object('antes', v_antes, 'depois', p_value));
  return jsonb_build_object('ok', true, 'key', p_key, 'value', p_value);
end $$;

-- ─── 10. Permissões ──────────────────────────────────────────────────────────
revoke all on function public._voz_saida_quem_pode() from public, anon;
revoke all on function public.voz_ligar(text, text, text, text, uuid, text, boolean) from public, anon;
revoke all on function public.voz_saida_reclamar() from public, anon, authenticated;
revoke all on function public.voz_saida_estado(uuid, text, text, uuid) from public, anon, authenticated;
revoke all on function public.voz_saida_regras() from public, anon, authenticated;
revoke all on function public.admin_chamadas_voz_v2(text, integer, boolean, text) from public, anon;
revoke all on function public.admin_voz_saidas(integer) from public, anon;
revoke all on function public.admin_voz_ligar(text, text, boolean) from public, anon;
grant execute on function public._voz_saida_quem_pode() to authenticated, service_role;
grant execute on function public.voz_ligar(text, text, text, text, uuid, text, boolean) to authenticated, service_role;
grant execute on function public.voz_saida_reclamar() to service_role;
grant execute on function public.voz_saida_estado(uuid, text, text, uuid) to service_role;
grant execute on function public.voz_saida_regras() to service_role;
grant execute on function public.admin_chamadas_voz_v2(text, integer, boolean, text) to authenticated;
grant execute on function public.admin_voz_saidas(integer) to authenticated;
grant execute on function public.admin_voz_ligar(text, text, boolean) to authenticated;

-- ─── 11. Hermes: voz_ligar abre-se pela hermes-porta; o resto não ───────────
insert into public.hermes_porta_classes (tipo, objeto, classe, motivo, manual)
select x.tipo, x.objeto, x.classe, x.motivo, true from (values
  ('funcao', 'voz_ligar', 'livre', 'liga pelo atendente de voz; limites dentro da funcao (so parceiros/estafetas/Bora, 1 por 10 min, 08:00-23:30, nunca o numero pessoal do Danilo)'),
  ('funcao', 'voz_saida_reclamar', 'controlo', 'so a central de voz (pela Edge voz-ferramentas)'),
  ('funcao', 'voz_saida_estado', 'controlo', 'so a central de voz (pela Edge voz-ferramentas)'),
  ('funcao', 'voz_saida_regras', 'controlo', 'so o cron do banco'),
  ('funcao', '_voz_saida_quem_pode', 'controlo', 'auxiliar interna'),
  ('tabela', 'voz_chamadas_saida', 'controlo', 'fila das chamadas de saida: escreve-se so pela voz_ligar (que tem os limites)')
) as x(tipo, objeto, classe, motivo)
where not exists (select 1 from public.hermes_porta_classes h where h.tipo = x.tipo and h.objeto = x.objeto);

-- ─── 12. Cron: regras de minuto a minuto ─────────────────────────────────────
select cron.schedule('voz-saida-regras', '* * * * *', 'select public.voz_saida_regras()');
