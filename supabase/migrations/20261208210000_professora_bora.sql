-- Professora Bora v1 (missão professora-bora-2026-12-08).
-- App web (bora-professor.pages.dev) que ensina a FALAR outra língua com o Gemini Live.
-- O progresso fica no aparelho E aqui, sem conta nem escrita: o aparelho é identificado por um
-- código aleatório guardado no navegador (aqui só fica o sha256). Para mudar de telemóvel: número
-- de telefone + código de 4 números (só os sha256 ficam guardados).
-- Ninguém de fora lê ou escreve nestas tabelas: RLS ligado e sem políticas; só a Edge Function
-- professora-live (service_role) chama as funções professora_*; o painel usa admin_professora_*.
-- Também aqui: tetos de minutos (por aparelho, por dia e global) para o custo do Gemini não fugir.

create table if not exists public.professora_definicoes (
  chave text primary key,
  valor jsonb not null,
  descricao text not null default '',
  atualizado_em timestamptz not null default now()
);

insert into public.professora_definicoes (chave, valor, descricao) values
  ('ligado', 'true', 'Liga/desliga a Professora Bora para todos'),
  ('minutos_dia_aparelho', '30', 'Minutos de aula por dia em cada aparelho'),
  ('minutos_dia_total', '600', 'Teto de minutos por dia somando todos os aparelhos'),
  ('sessoes_dia_aparelho', '25', 'Ligações ao Gemini por dia em cada aparelho (inclui religar)'),
  ('aparelhos_novos_ip_dia', '20', 'Aparelhos novos por dia vindos do mesmo IP'),
  ('minutos_sessao_max', '30', 'Duração máxima de uma ligação ao Gemini (minutos)'),
  ('custo_minuto_usd', '0.03', 'Custo estimado do Gemini Live por minuto de aula (USD)')
on conflict (chave) do nothing;

create table if not exists public.professora_alunos (
  id uuid primary key default gen_random_uuid(),
  perfil jsonb not null default '{}'::jsonb,
  progresso jsonb not null default '{}'::jsonb,
  telefone_hash text unique,
  codigo_hash text,
  bloqueado boolean not null default false,
  criado_em timestamptz not null default now(),
  atualizado_em timestamptz not null default now(),
  visto_em timestamptz not null default now(),
  constraint professora_progresso_tamanho check (pg_column_size(progresso) < 400000),
  constraint professora_perfil_tamanho check (pg_column_size(perfil) < 20000)
);

create table if not exists public.professora_aparelhos (
  aparelho_hash text primary key,
  aluno_id uuid not null references public.professora_alunos(id) on delete cascade,
  ip_criacao text,
  criado_em timestamptz not null default now(),
  visto_em timestamptz not null default now()
);
create index if not exists professora_aparelhos_aluno on public.professora_aparelhos (aluno_id);
create index if not exists professora_aparelhos_ip_dia on public.professora_aparelhos (ip_criacao, criado_em);

create table if not exists public.professora_sessoes (
  id uuid primary key default gen_random_uuid(),
  aluno_id uuid not null references public.professora_alunos(id) on delete cascade,
  aparelho_hash text not null,
  dia date not null default (now() at time zone 'Europe/Lisbon')::date,
  iniciada_em timestamptz not null default now(),
  ultimo_pulso_em timestamptz not null default now(),
  segundos integer not null default 0 check (segundos >= 0),
  ip text
);
create index if not exists professora_sessoes_dia on public.professora_sessoes (dia);
create index if not exists professora_sessoes_aluno_dia on public.professora_sessoes (aluno_id, dia);

create table if not exists public.professora_tentativas (
  id bigint generated always as identity primary key,
  telefone_hash text not null,
  ip text,
  criado_em timestamptz not null default now()
);
create index if not exists professora_tentativas_tel on public.professora_tentativas (telefone_hash, criado_em);

alter table public.professora_definicoes enable row level security;
alter table public.professora_alunos enable row level security;
alter table public.professora_aparelhos enable row level security;
alter table public.professora_sessoes enable row level security;
alter table public.professora_tentativas enable row level security;
revoke all on public.professora_definicoes, public.professora_alunos, public.professora_aparelhos,
  public.professora_sessoes, public.professora_tentativas from anon, authenticated;

-- ─── leitura das definições ─────────────────────────────────────────────────
create or replace function public._professora_def(p_chave text, p_padrao numeric)
returns numeric language sql stable security definer set search_path = public as $$
  select coalesce((select case jsonb_typeof(valor)
                            when 'boolean' then case when valor = 'true'::jsonb then 1 else 0 end
                            when 'number' then (valor #>> '{}')::numeric end
                     from public.professora_definicoes where chave = p_chave), p_padrao);
$$;

create or replace function public._professora_hoje()
returns date language sql stable as $$ select (now() at time zone 'Europe/Lisbon')::date $$;

-- Segundos já gastos hoje por um aluno: cada ligação conta pelo menos 60 s (quem não manda
-- pulsos não fica de graça) e nunca mais do que o tempo real que passou desde que abriu.
create or replace function public._professora_segundos_aluno(p_aluno uuid)
returns integer language sql stable security definer set search_path = public as $$
  select coalesce(sum(greatest(s.segundos, 60)), 0)::integer
    from public.professora_sessoes s
   where s.aluno_id = p_aluno and s.dia = public._professora_hoje();
$$;

create or replace function public._professora_segundos_total()
returns integer language sql stable security definer set search_path = public as $$
  select coalesce(sum(greatest(s.segundos, 60)), 0)::integer
    from public.professora_sessoes s where s.dia = public._professora_hoje();
$$;

-- ─── entrar (cria o aluno na primeira vez) ──────────────────────────────────
create or replace function public.professora_entrar(p_aparelho text, p_ip text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_aluno uuid; v_novos integer; a public.professora_alunos;
begin
  if p_aparelho is null or length(p_aparelho) <> 64 then
    return jsonb_build_object('ok', false, 'motivo', 'aparelho');
  end if;
  select aluno_id into v_aluno from public.professora_aparelhos where aparelho_hash = p_aparelho;
  if v_aluno is null then
    select count(*) into v_novos from public.professora_aparelhos
     where ip_criacao = p_ip and criado_em > now() - interval '24 hours';
    if p_ip is not null and v_novos >= public._professora_def('aparelhos_novos_ip_dia', 20) then
      return jsonb_build_object('ok', false, 'motivo', 'muitos_aparelhos');
    end if;
    insert into public.professora_alunos default values returning id into v_aluno;
    insert into public.professora_aparelhos (aparelho_hash, aluno_id, ip_criacao) values (p_aparelho, v_aluno, p_ip);
  else
    update public.professora_aparelhos set visto_em = now() where aparelho_hash = p_aparelho;
  end if;
  update public.professora_alunos set visto_em = now() where id = v_aluno returning * into a;
  return jsonb_build_object(
    'ok', true,
    'perfil', a.perfil,
    'progresso', a.progresso,
    'atualizado_em', a.atualizado_em,
    'telefone_ligado', a.telefone_hash is not null,
    'bloqueado', a.bloqueado,
    'segundos_hoje', public._professora_segundos_aluno(v_aluno),
    'limite_segundos', (public._professora_def('minutos_dia_aparelho', 30) * 60)::integer
  );
end $$;

-- ─── pedir uma ligação ao Gemini (verifica todos os tetos) ───────────────────
create or replace function public.professora_pedir_sessao(p_aparelho text, p_ip text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  v_aluno uuid; v_bloq boolean; v_usado integer; v_limite integer; v_total integer; v_teto integer;
  v_sessoes integer; v_id uuid; v_restante integer; v_max_sessao integer;
begin
  select ap.aluno_id, al.bloqueado into v_aluno, v_bloq
    from public.professora_aparelhos ap join public.professora_alunos al on al.id = ap.aluno_id
   where ap.aparelho_hash = p_aparelho;
  if v_aluno is null then return jsonb_build_object('ok', false, 'motivo', 'aparelho'); end if;
  if public._professora_def('ligado', 1) = 0 then return jsonb_build_object('ok', false, 'motivo', 'desligado'); end if;
  if v_bloq then return jsonb_build_object('ok', false, 'motivo', 'bloqueado'); end if;

  -- um pedido de cada vez por aluno (dois separadores ao mesmo tempo não furam o teto)
  perform pg_advisory_xact_lock(hashtext('professora:' || v_aluno::text));

  v_usado := public._professora_segundos_aluno(v_aluno);
  v_limite := (public._professora_def('minutos_dia_aparelho', 30) * 60)::integer;
  if v_usado >= v_limite then
    return jsonb_build_object('ok', false, 'motivo', 'limite_dia', 'segundos_hoje', v_usado, 'limite_segundos', v_limite);
  end if;
  v_total := public._professora_segundos_total();
  v_teto := (public._professora_def('minutos_dia_total', 600) * 60)::integer;
  if v_total >= v_teto then return jsonb_build_object('ok', false, 'motivo', 'limite_total'); end if;
  select count(*) into v_sessoes from public.professora_sessoes
   where aluno_id = v_aluno and dia = public._professora_hoje();
  if v_sessoes >= public._professora_def('sessoes_dia_aparelho', 25) then
    return jsonb_build_object('ok', false, 'motivo', 'limite_sessoes');
  end if;

  insert into public.professora_sessoes (aluno_id, aparelho_hash, ip) values (v_aluno, p_aparelho, p_ip) returning id into v_id;
  v_max_sessao := (public._professora_def('minutos_sessao_max', 30) * 60)::integer;
  v_restante := least(v_limite - v_usado, v_teto - v_total);
  return jsonb_build_object('ok', true, 'sessao', v_id,
    'restante_segundos', v_restante,
    'sessao_segundos', greatest(60, least(v_restante, v_max_sessao)),
    'segundos_hoje', v_usado, 'limite_segundos', v_limite);
end $$;

-- ─── pulso (de minuto a minuto, conta o tempo da aula) ──────────────────────
create or replace function public.professora_pulso(p_aparelho text, p_sessao uuid, p_segundos integer)
returns jsonb language plpgsql security definer set search_path = public as $$
declare s public.professora_sessoes; v_add integer; v_usado integer; v_limite integer; v_total integer; v_teto integer;
begin
  select * into s from public.professora_sessoes where id = p_sessao and aparelho_hash = p_aparelho for update;
  if s.id is null then return jsonb_build_object('ok', false, 'motivo', 'sessao'); end if;
  -- nunca mais do que o tempo que passou desde o último pulso (+5 s de folga), nem mais de 120 s
  v_add := least(greatest(coalesce(p_segundos, 0), 0), 120,
                 ceil(extract(epoch from now() - s.ultimo_pulso_em))::integer + 5);
  update public.professora_sessoes set segundos = segundos + v_add, ultimo_pulso_em = now() where id = s.id;
  update public.professora_alunos set visto_em = now() where id = s.aluno_id;
  v_usado := public._professora_segundos_aluno(s.aluno_id);
  v_limite := (public._professora_def('minutos_dia_aparelho', 30) * 60)::integer;
  v_total := public._professora_segundos_total();
  v_teto := (public._professora_def('minutos_dia_total', 600) * 60)::integer;
  return jsonb_build_object('ok', true,
    'restante_segundos', greatest(0, least(v_limite - v_usado, v_teto - v_total)),
    'segundos_hoje', v_usado, 'limite_segundos', v_limite,
    'desligado', public._professora_def('ligado', 1) = 0);
end $$;

-- ─── guardar perfil e progresso ─────────────────────────────────────────────
create or replace function public.professora_guardar(p_aparelho text, p_perfil jsonb, p_progresso jsonb)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_aluno uuid; v_em timestamptz;
begin
  select aluno_id into v_aluno from public.professora_aparelhos where aparelho_hash = p_aparelho;
  if v_aluno is null then return jsonb_build_object('ok', false, 'motivo', 'aparelho'); end if;
  if jsonb_typeof(coalesce(p_perfil, '{}')) <> 'object' or jsonb_typeof(coalesce(p_progresso, '{}')) <> 'object' then
    return jsonb_build_object('ok', false, 'motivo', 'formato');
  end if;
  update public.professora_alunos
     set perfil = coalesce(p_perfil, perfil), progresso = coalesce(p_progresso, progresso),
         atualizado_em = now(), visto_em = now()
   where id = v_aluno returning atualizado_em into v_em;
  return jsonb_build_object('ok', true, 'atualizado_em', v_em);
end $$;

-- ─── telefone + código: guardar e entrar noutro aparelho ─────────────────────
create or replace function public.professora_ligar_telefone(p_aparelho text, p_tel text, p_codigo text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_aluno uuid; v_dono uuid;
begin
  if length(coalesce(p_tel, '')) <> 64 or length(coalesce(p_codigo, '')) <> 64 then
    return jsonb_build_object('ok', false, 'motivo', 'formato');
  end if;
  select aluno_id into v_aluno from public.professora_aparelhos where aparelho_hash = p_aparelho;
  if v_aluno is null then return jsonb_build_object('ok', false, 'motivo', 'aparelho'); end if;
  select id into v_dono from public.professora_alunos where telefone_hash = p_tel;
  if v_dono is not null and v_dono <> v_aluno then
    return jsonb_build_object('ok', false, 'motivo', 'telefone_usado');
  end if;
  update public.professora_alunos set telefone_hash = p_tel, codigo_hash = p_codigo, atualizado_em = now() where id = v_aluno;
  return jsonb_build_object('ok', true);
end $$;

create or replace function public.professora_entrar_telefone(p_aparelho text, p_tel text, p_codigo text, p_ip text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_falhas integer; a public.professora_alunos;
begin
  if length(coalesce(p_aparelho, '')) <> 64 or length(coalesce(p_tel, '')) <> 64 then
    return jsonb_build_object('ok', false, 'motivo', 'formato');
  end if;
  select count(*) into v_falhas from public.professora_tentativas
   where (telefone_hash = p_tel or (p_ip is not null and ip = p_ip)) and criado_em > now() - interval '1 hour';
  if v_falhas >= 5 then return jsonb_build_object('ok', false, 'motivo', 'muitas_tentativas'); end if;
  select * into a from public.professora_alunos where telefone_hash = p_tel and codigo_hash = p_codigo;
  if a.id is null then
    insert into public.professora_tentativas (telefone_hash, ip) values (p_tel, p_ip);
    return jsonb_build_object('ok', false, 'motivo', 'errado');
  end if;
  insert into public.professora_aparelhos (aparelho_hash, aluno_id, ip_criacao) values (p_aparelho, a.id, p_ip)
  on conflict (aparelho_hash) do update set aluno_id = excluded.aluno_id, visto_em = now();
  return jsonb_build_object('ok', true, 'perfil', a.perfil, 'progresso', a.progresso, 'atualizado_em', a.atualizado_em);
end $$;

-- ─── painel admin (PT-BR) ───────────────────────────────────────────────────
create or replace function public.admin_professora_resumo(p_dias integer default 14)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare v_custo numeric; v_dias integer := greatest(1, least(coalesce(p_dias, 14), 90));
begin
  if not public.is_admin() then raise exception 'so admin' using errcode = '42501'; end if;
  v_custo := public._professora_def('custo_minuto_usd', 0.03);
  return jsonb_build_object(
    'hoje', public._professora_hoje(),
    'custo_minuto_usd', v_custo,
    'alunos_total', (select count(*) from public.professora_alunos),
    'alunos_com_telefone', (select count(*) from public.professora_alunos where telefone_hash is not null),
    'definicoes', (select coalesce(jsonb_agg(jsonb_build_object('chave', chave, 'valor', valor, 'descricao', descricao, 'atualizado_em', atualizado_em) order by chave), '[]'::jsonb) from public.professora_definicoes),
    'dias', (
      select coalesce(jsonb_agg(jsonb_build_object(
        'dia', d.dia::date,
        'alunos', coalesce(x.alunos, 0),
        'novos', coalesce(n.novos, 0),
        'sessoes', coalesce(x.sessoes, 0),
        'minutos', round(coalesce(x.segundos, 0) / 60.0, 1),
        'custo_usd', round(coalesce(x.segundos, 0) / 60.0 * v_custo, 2)
      ) order by d.dia desc), '[]'::jsonb)
      from generate_series(public._professora_hoje() - (v_dias - 1), public._professora_hoje(), interval '1 day') as d(dia)
      left join (select dia, count(distinct aluno_id) alunos, count(*) sessoes, sum(segundos) segundos
                   from public.professora_sessoes group by dia) x on x.dia = d.dia::date
      left join (select (criado_em at time zone 'Europe/Lisbon')::date dia, count(*) novos
                   from public.professora_alunos group by 1) n on n.dia = d.dia::date
    )
  );
end $$;

create or replace function public.admin_professora_alunos(p_limite integer default 100)
returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  if not public.is_admin() then raise exception 'so admin' using errcode = '42501'; end if;
  return (select coalesce(jsonb_agg(r order by r.visto_em desc), '[]'::jsonb) from (
    select a.id, a.perfil->>'language' as lingua, a.perfil->>'level' as nivel, a.perfil->>'goal' as objetivo,
           coalesce((a.progresso->>'aulas')::int, 0) as aulas,
           coalesce(jsonb_array_length(case when jsonb_typeof(a.progresso->'frases') = 'array' then a.progresso->'frases' end), 0) as frases,
           round(coalesce((select sum(s.segundos) from public.professora_sessoes s
                            where s.aluno_id = a.id and s.dia > public._professora_hoje() - 7), 0) / 60.0, 1) as minutos_7d,
           (select count(*) from public.professora_aparelhos ap where ap.aluno_id = a.id) as aparelhos,
           a.telefone_hash is not null as tem_telefone, a.bloqueado, a.criado_em, a.visto_em
      from public.professora_alunos a
     order by a.visto_em desc
     limit greatest(1, least(coalesce(p_limite, 100), 500))) r);
end $$;

create or replace function public.admin_professora_definir(p_chave text, p_valor jsonb)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_antes jsonb;
begin
  if not public.is_admin() then raise exception 'so admin' using errcode = '42501'; end if;
  select valor into v_antes from public.professora_definicoes where chave = p_chave;
  if not found then raise exception 'chave desconhecida: %', p_chave; end if;
  if p_chave = 'ligado' then
    if jsonb_typeof(p_valor) <> 'boolean' then raise exception 'ligado tem de ser true/false'; end if;
  elsif jsonb_typeof(p_valor) <> 'number' or (p_valor #>> '{}')::numeric < 0 then
    raise exception 'valor tem de ser um número >= 0';
  end if;
  update public.professora_definicoes set valor = p_valor, atualizado_em = now() where chave = p_chave;
  perform public.log_admin_action('professora_definir'::text, 'professora_definicoes'::text, p_chave,
    jsonb_build_object('antes', v_antes, 'depois', p_valor));
  return jsonb_build_object('ok', true, 'chave', p_chave, 'valor', p_valor);
end $$;

create or replace function public.admin_professora_bloquear(p_aluno uuid, p_bloquear boolean)
returns jsonb language plpgsql security definer set search_path = public as $$
begin
  if not public.is_admin() then raise exception 'so admin' using errcode = '42501'; end if;
  update public.professora_alunos set bloqueado = coalesce(p_bloquear, false) where id = p_aluno;
  if not found then raise exception 'aluno nao encontrado'; end if;
  perform public.log_admin_action('professora_bloquear'::text, 'professora_alunos'::text, p_aluno::text,
    jsonb_build_object('bloqueado', p_bloquear));
  return jsonb_build_object('ok', true);
end $$;

revoke all on function public._professora_def(text, numeric) from public, anon, authenticated;
revoke all on function public._professora_segundos_aluno(uuid) from public, anon, authenticated;
revoke all on function public._professora_segundos_total() from public, anon, authenticated;
revoke all on function public.professora_entrar(text, text) from public, anon, authenticated;
revoke all on function public.professora_pedir_sessao(text, text) from public, anon, authenticated;
revoke all on function public.professora_pulso(text, uuid, integer) from public, anon, authenticated;
revoke all on function public.professora_guardar(text, jsonb, jsonb) from public, anon, authenticated;
revoke all on function public.professora_ligar_telefone(text, text, text) from public, anon, authenticated;
revoke all on function public.professora_entrar_telefone(text, text, text, text) from public, anon, authenticated;
revoke all on function public.admin_professora_resumo(integer) from public, anon;
revoke all on function public.admin_professora_alunos(integer) from public, anon;
revoke all on function public.admin_professora_definir(text, jsonb) from public, anon;
revoke all on function public.admin_professora_bloquear(uuid, boolean) from public, anon;
grant execute on function public.professora_entrar(text, text) to service_role;
grant execute on function public.professora_pedir_sessao(text, text) to service_role;
grant execute on function public.professora_pulso(text, uuid, integer) to service_role;
grant execute on function public.professora_guardar(text, jsonb, jsonb) to service_role;
grant execute on function public.professora_ligar_telefone(text, text, text) to service_role;
grant execute on function public.professora_entrar_telefone(text, text, text, text) to service_role;
grant execute on function public.admin_professora_resumo(integer) to authenticated;
grant execute on function public.admin_professora_alunos(integer) to authenticated;
grant execute on function public.admin_professora_definir(text, jsonb) to authenticated;
grant execute on function public.admin_professora_bloquear(uuid, boolean) to authenticated;
