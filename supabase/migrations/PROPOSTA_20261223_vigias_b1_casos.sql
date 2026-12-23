-- PROPOSTA (missão vigias-painel-2026-12-23, BLOCO 1 — CASOS EM VEZ DE AVISOS). Quem aplica é a Claude.ai, fora das
-- janelas 11:30-14:30 e 18:30-22:30 (Lisboa). Depende da PROPOSTA_20261223_predio_bora_b1 (agentes_estado.andar/chefe).
--
-- PORQUÊ: 2646 avisos em sentinela_eventos desde 22/11, 0 fechados. O mesmo erro com texto variável ("memoria 59 MB" /
-- "memoria 140 MB") contava como erros diferentes. Agora cada aviso soma a um CASO (assinatura única), o caso tem área,
-- prioridade (P0-P3), chefe do andar, estado e fecho automático; P0/P1 abrem UMA tarefa no despacho; P2 vai num resumo
-- diário por área; P3 fica no painel. O evento continua a ser gravado como hoje (nada se perde).
-- O que mexe: tabela nova sentinela_casos; coluna nova sentinela_eventos.caso_id; sentinela_registar (mesma assinatura,
-- passa a somar ao caso); funções novas _sentinela_assinatura, _sentinela_caso_area, _sentinela_caso_prioridade,
-- _sentinela_caso_chefe, _sentinela_caso_somar, sentinela_casos_fechar_automatico, sentinela_casos_escalar,
-- sentinela_casos_resumo_diario, sentinela_casos_migrar, admin_casos_listar, admin_caso_acao. Nada de dinheiro.
-- Desfazer: drop function if exists public.admin_caso_acao(bigint,text,text), public.admin_casos_listar(text,text,integer),
--   public.sentinela_casos_migrar(), public.sentinela_casos_resumo_diario(), public.sentinela_casos_escalar(),
--   public.sentinela_casos_fechar_automatico(), public._sentinela_caso_somar(bigint,text,text,text,text,jsonb),
--   public._sentinela_caso_chefe(text), public._sentinela_caso_prioridade(text,text,text,jsonb),
--   public._sentinela_caso_area(text,text,jsonb), public._sentinela_assinatura(text,text,text,jsonb);
--   alter table public.sentinela_eventos drop column if exists caso_id; drop table if exists public.sentinela_casos;
--   e repor sentinela_registar da versão de 20/11 (hermes-diretor B10).

set local lock_timeout = '2s';
set local statement_timeout = '30s';

-- 1. A tabela dos casos.
create table if not exists public.sentinela_casos (
  id               bigserial primary key,
  assinatura       text not null unique,
  area             text not null check (area in ('cliente','estafeta','loja','limpeza','montagem','dinheiro','painel','servidor','robos')),
  prioridade       text not null check (prioridade in ('P0','P1','P2','P3')),
  chefe            text,
  titulo           text not null,
  tipo             text,
  gravidade        text,
  primeira_vez     timestamptz not null default now(),
  ultima_vez       timestamptz not null default now(),
  vezes            integer not null default 1,
  pessoas_afetadas integer not null default 0,
  estado           text not null default 'aberto'
                   check (estado in ('aberto','com-o-chefe','com-a-claude','a-consertar','em-observacao','fechado','ignorado')),
  motivo_ignorado  text,
  causa            text,
  conserto         text,
  prova            text,
  passos           text,
  espera_danilo    boolean not null default false,
  despacho_id      bigint,
  ultimo_evento_id bigint,
  dados            jsonb not null default '{}'::jsonb,
  fechado_em       timestamptz,
  fechado_por      text,
  reaberto_vezes   integer not null default 0,
  criado_em        timestamptz not null default now(),
  atualizado_em    timestamptz not null default now()
);
comment on table public.sentinela_casos is 'Casos do vigia (missão vigias-painel-2026-12-23): um por assinatura; os avisos de sentinela_eventos somam aqui. P0 dinheiro ou pedido em risco; P1 alguém impedido; P2 funciona mal; P3 sem impacto.';
create index if not exists sentinela_casos_estado_idx on public.sentinela_casos (estado, prioridade, ultima_vez desc);
create index if not exists sentinela_casos_area_idx on public.sentinela_casos (area, estado);
alter table public.sentinela_casos enable row level security;
drop policy if exists sentinela_casos_admin on public.sentinela_casos;
create policy sentinela_casos_admin on public.sentinela_casos for all to authenticated
  using (coalesce(public.is_admin(), false)) with check (coalesce(public.is_admin(), false));
grant select, update on public.sentinela_casos to authenticated;

alter table public.sentinela_eventos add column if not exists caso_id bigint;
create index if not exists sentinela_eventos_caso_idx on public.sentinela_eventos (caso_id);

-- 2. Assinatura: o mesmo erro com números diferentes é o mesmo caso.
create or replace function public._sentinela_assinatura(p_tipo text, p_chave text, p_titulo text, p_dados jsonb)
returns text language plpgsql immutable as $$
declare
  v_origem text := coalesce(p_dados->>'origem', '');
  v_fonte text := coalesce(p_dados->>'ecra', p_dados->>'componente', p_dados->>'robo', p_dados->>'job', '');
  v_amostra text := coalesce(p_dados->>'amostra', p_titulo, '');
  v_norm text;
begin
  -- números, uuids, horas e tamanhos desaparecem: "memoria 59 MB" e "memoria 140 MB" ficam iguais
  v_norm := lower(v_amostra);
  v_norm := regexp_replace(v_norm, '[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}', '#', 'g');
  v_norm := regexp_replace(v_norm, '[0-9]+([.,][0-9]+)?', '#', 'g');
  v_norm := regexp_replace(v_norm, '\s+', ' ', 'g');
  if p_tipo = 'erro_repetido' and v_origem <> '' then
    return 'erro:' || v_origem || ':' || lower(v_fonte) || ':' || left(md5(v_norm), 12);
  end if;
  if p_tipo in ('pedido_parado', 'pagamento_estranho', 'robo_em_apuros', 'sistema') then
    return p_tipo || ':' || coalesce(p_chave, '');   -- cada pedido, achado ou conversa é um caso: precisa de ação própria
  end if;
  if p_tipo = 'carrinho_abandonado' then
    return 'carrinho_abandonado';                      -- resumo diário: um caso só, que conta os dias
  end if;
  if p_dados ? 'assinatura' then
    return p_tipo || ':' || (p_dados->>'assinatura');  -- os vigias por área (bloco 2) dizem a assinatura deles
  end if;
  return p_tipo || ':' || regexp_replace(regexp_replace(lower(coalesce(p_chave, '')),
           '[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}', '#', 'g'), '[0-9]+', '#', 'g');
end $$;

create or replace function public._sentinela_caso_area(p_tipo text, p_chave text, p_dados jsonb)
returns text language sql immutable as $$
  select case
    when p_dados->>'area' in ('cliente','estafeta','loja','limpeza','montagem','dinheiro','painel','servidor','robos') then p_dados->>'area'
    when p_tipo = 'pagamento_estranho' then 'dinheiro'
    when p_tipo = 'sistema' then 'servidor'
    when p_tipo = 'robo_em_apuros' then 'cliente'
    when p_tipo = 'carrinho_abandonado' then 'cliente'
    when p_tipo = 'pedido_parado' then (case when p_dados->>'regra' = 'loja_por_aceitar' then 'loja' else 'estafeta' end)
    when p_tipo = 'erro_repetido' then (case p_dados->>'origem'
        when 'order_lifecycle_errors' then 'estafeta' when 'ia_gastos' then 'robos' when 'robot_runs' then 'robos'
        when 'cron.job_run_details' then 'robos' when 'vigia_servidor_registos' then 'servidor' else 'cliente' end)
    else 'painel' end
$$;

create or replace function public._sentinela_caso_prioridade(p_tipo text, p_gravidade text, p_chave text, p_dados jsonb)
returns text language sql immutable as $$
  select case
    when p_dados->>'prioridade' in ('P0','P1','P2','P3') then p_dados->>'prioridade'
    when p_tipo in ('pedido_parado', 'pagamento_estranho') then 'P0'       -- pedido ou dinheiro em risco
    when p_tipo = 'sistema' then 'P1'
    when p_tipo = 'robo_em_apuros' then (case when p_dados->>'motivo' in ('pede_humano','passagem_pendente') then 'P1' else 'P2' end)
    when p_tipo = 'carrinho_abandonado' then 'P3'
    when p_gravidade = 'urgente' then 'P1'
    when p_gravidade = 'normal' then 'P2'
    else 'P3' end
$$;

-- O chefe do andar de cada área (o prédio: PROPOSTA_20261223_predio_bora_b1).
create or replace function public._sentinela_caso_chefe(p_area text)
returns text language sql immutable as $$
  select case p_area
    when 'cliente' then 'atendimento' when 'estafeta' then 'torre' when 'loja' then 'gestor-parceiros'
    when 'limpeza' then 'gestor-servicos' when 'montagem' then 'gestor-servicos' when 'dinheiro' then 'financeiro'
    when 'painel' then 'engenheiro' when 'servidor' then 'zelador' else 'emerson' end
$$;

-- 3. Somar um evento ao caso (cria, soma ou reabre). Devolve o id do caso. Abre a tarefa P0/P1 (1 por caso aberto).
create or replace function public._sentinela_caso_somar(p_evento_id bigint, p_tipo text, p_gravidade text, p_chave text, p_titulo text, p_dados jsonb)
returns bigint language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_ass text := public._sentinela_assinatura(p_tipo, p_chave, p_titulo, coalesce(p_dados, '{}'::jsonb));
  v_area text := public._sentinela_caso_area(p_tipo, p_chave, coalesce(p_dados, '{}'::jsonb));
  v_prio text := public._sentinela_caso_prioridade(p_tipo, p_gravidade, p_chave, coalesce(p_dados, '{}'::jsonb));
  v_chefe text := public._sentinela_caso_chefe(v_area);
  v_titulo text := regexp_replace(coalesce(p_titulo, p_tipo), '\s*\([^)]*\d[^)]*\)\s*$', '');  -- "(5 vezes em 30 min)" sai do título do caso
  v_pessoa text := coalesce(p_dados->>'user_id', p_dados->>'order_id', p_dados->>'ref', '');
  c public.sentinela_casos%rowtype;
  v_nova boolean := false; v_reaberto boolean := false; v_desp bigint; v_desp_estado text;
begin
  select * into c from public.sentinela_casos where assinatura = v_ass for update;
  if not found then
    insert into public.sentinela_casos (assinatura, area, prioridade, chefe, titulo, tipo, gravidade, ultimo_evento_id, dados,
                                        pessoas_afetadas, estado)
    values (v_ass, v_area, v_prio, v_chefe, v_titulo, p_tipo, p_gravidade, p_evento_id, coalesce(p_dados, '{}'::jsonb),
            case when v_pessoa <> '' then 1 else 0 end, case when v_prio in ('P0','P1') then 'com-o-chefe' else 'aberto' end)
    returning * into c;
    v_nova := true;
  else
    if c.estado in ('fechado', 'ignorado') then
      v_reaberto := c.estado = 'fechado';   -- ignorado com motivo não reabre sozinho: só conta
    end if;
    update public.sentinela_casos
       set ultima_vez = now(), vezes = vezes + 1, ultimo_evento_id = p_evento_id, atualizado_em = now(),
           gravidade = p_gravidade,
           prioridade = case when v_prio < prioridade then v_prio else prioridade end,   -- 'P0' < 'P1': sobe, nunca desce sozinho
           dados = coalesce(dados, '{}'::jsonb) || coalesce(p_dados, '{}'::jsonb),
           pessoas_afetadas = pessoas_afetadas + (case when v_pessoa <> '' and (dados->>'ultima_pessoa') is distinct from v_pessoa then 1 else 0 end),
           estado = case when v_reaberto then (case when v_prio in ('P0','P1') then 'com-o-chefe' else 'aberto' end) else estado end,
           reaberto_vezes = reaberto_vezes + (case when v_reaberto then 1 else 0 end),
           fechado_em = case when v_reaberto then null else fechado_em end,
           fechado_por = case when v_reaberto then null else fechado_por end
     where id = c.id returning * into c;
  end if;
  update public.sentinela_casos set dados = dados || jsonb_build_object('ultima_pessoa', v_pessoa) where id = c.id and v_pessoa <> '';

  -- P0 e P1: uma tarefa no despacho na hora, no máximo 1 por caso aberto
  if c.prioridade in ('P0', 'P1') and c.estado not in ('ignorado', 'fechado') then
    v_desp_estado := null;
    if c.despacho_id is not null then
      select estado into v_desp_estado from public.despacho where id = c.despacho_id;
    end if;
    if c.despacho_id is null or v_desp_estado in ('feita', 'falhou', 'cancelada', 'sem-acao') then
      if v_nova or v_reaberto then   -- nunca por repetição: o que falhou sobe à Claude em sentinela_casos_escalar
        begin
          insert into public.despacho (origem, para, tipo, prioridade, titulo, tarefa)
          values ('evento', c.chefe, 'tarefa', case when c.prioridade = 'P0' then 95 else 85 end,
                  '[caso ' || c.id || ' ' || c.prioridade || '] ' || left(c.titulo, 120),
                  'Caso ' || c.id || ' (' || c.area || ', ' || c.prioridade || ', ' || c.vezes || ' vez(es) desde ' ||
                  to_char(c.primeira_vez at time zone 'Europe/Lisbon', 'DD/MM HH24:MI') || '). ' ||
                  'Vê o que se passa, conserta o que podes e escreve a causa, o conserto e a prova no resultado. ' ||
                  'Se não for teu, diz a quem é. Dinheiro não se mexe: fica à espera do Danilo. Dados: ' || c.dados::text)
          returning id into v_desp;
          update public.sentinela_casos set despacho_id = v_desp, estado = 'com-o-chefe', atualizado_em = now() where id = c.id;
        exception when others then
          null;  -- um despacho que falha nunca pode apagar o evento nem o caso
        end;
      end if;
    end if;
  end if;
  update public.sentinela_eventos set caso_id = c.id, despacho_id = coalesce(despacho_id, (select despacho_id from public.sentinela_casos where id = c.id))
   where id = p_evento_id;
  return c.id;
end $$;
revoke all on function public._sentinela_caso_somar(bigint,text,text,text,text,jsonb) from public, anon, authenticated;

-- 4. sentinela_registar: a mesma assinatura; grava o evento como hoje e soma ao caso. A tarefa dos urgentes passa a ser
--    a do caso (1 por caso) em vez de 1 por evento.
create or replace function public.sentinela_registar(p_tipo text, p_gravidade text, p_chave text, p_titulo text, p_dados jsonb, p_janela_min integer default 30)
returns bigint language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_id bigint;
begin
  if exists (select 1 from public.sentinela_eventos
              where chave_dedup = p_chave and criado_em > now() - make_interval(mins => greatest(p_janela_min, 1))) then
    return null;
  end if;
  insert into public.sentinela_eventos (tipo, gravidade, chave_dedup, titulo, dados)
  values (p_tipo, p_gravidade, p_chave, p_titulo, coalesce(p_dados, '{}'::jsonb))
  returning id into v_id;
  begin
    perform public._sentinela_caso_somar(v_id, p_tipo, p_gravidade, p_chave, p_titulo, coalesce(p_dados, '{}'::jsonb));
  exception when others then
    null;  -- o caso é um extra: o evento fica sempre
  end;
  return v_id;
end $$;

-- 5. Fecho automático: 48 h sem repetir se o caso tinha 3 ou mais repetições por dia; 7 dias nos outros.
create or replace function public.sentinela_casos_fechar_automatico()
returns integer language plpgsql security definer set search_path = public, pg_temp as $$
declare n integer := 0; r record;
begin
  for r in
    select id, (vezes::numeric / greatest(extract(epoch from (ultima_vez - primeira_vez)) / 86400.0, 1)) >= 3 as frequente
      from public.sentinela_casos
     where estado not in ('fechado', 'ignorado')
  loop
    if exists (select 1 from public.sentinela_casos c where c.id = r.id
                and c.ultima_vez < now() - (case when c.tipo = 'pedido_parado' then interval '24 hours'  -- o pedido já acabou
                                                 when r.frequente then interval '48 hours' else interval '7 days' end)) then
      update public.sentinela_casos set estado = 'fechado', fechado_em = now(), fechado_por = 'fecho-automatico', atualizado_em = now() where id = r.id;
      update public.sentinela_eventos set tratado_em = now(), tratado_por = 'fecho-automatico' where caso_id = r.id and tratado_em is null;
      n := n + 1;
    end if;
  end loop;
  return n;
end $$;

-- 6. Escalar: o que o chefe não resolve passa a "com a Claude", com causa provável, passos e linhas de prova.
create or replace function public.sentinela_casos_escalar()
returns integer language plpgsql security definer set search_path = public, pg_temp as $$
declare n integer := 0; r record;
begin
  for r in
    select c.id, c.area, c.titulo, c.dados, d.estado as d_estado, d.resultado, d.created_at
      from public.sentinela_casos c left join public.despacho d on d.id = c.despacho_id
     where c.estado = 'com-o-chefe'
       and (d.estado in ('falhou', 'sem-acao') or (d.created_at < now() - interval '24 hours' and coalesce(d.estado, '') not in ('feita', 'executando')))
  loop
    update public.sentinela_casos
       set estado = 'com-a-claude',
           espera_danilo = (r.area = 'dinheiro'),
           causa = coalesce(causa, 'Provável: ' || coalesce(r.resultado, 'o chefe (' || coalesce(r.d_estado, 'sem tarefa') || ') não conseguiu em 24 h')),
           passos = coalesce(passos, '1) ler os eventos do caso (sentinela_eventos.caso_id = ' || r.id || '); 2) reproduzir com os dados; 3) consertar e escrever a prova; ' ||
                     case when r.area = 'dinheiro' then '4) DINHEIRO: preparar e esperar o autorizo do Danilo' else '4) fechar o caso' end),
           prova = coalesce(prova, 'select id, criado_em, titulo, dados from public.sentinela_eventos where caso_id = ' || r.id || ' order by criado_em desc limit 20;'),
           atualizado_em = now()
     where id = r.id;
    n := n + 1;
  end loop;
  return n;
end $$;

-- 7. Resumo diário dos P2 por área (uma tarefa por área, para o chefe). P3 fica só no painel.
create or replace function public.sentinela_casos_resumo_diario()
returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare r record; v jsonb := '{}'::jsonb; v_desp bigint;
begin
  for r in
    select area, public._sentinela_caso_chefe(area) as chefe, count(*) as n,
           string_agg('#' || id || ' ' || left(titulo, 80) || ' (' || vezes || 'x)', E'\n' order by vezes desc) as lista
      from public.sentinela_casos
     where prioridade = 'P2' and estado in ('aberto', 'em-observacao') and ultima_vez > now() - interval '24 hours'
     group by area
  loop
    begin
      insert into public.despacho (origem, para, tipo, prioridade, titulo, tarefa)
      values ('relogio', r.chefe, 'tarefa', 40, 'Resumo do dia: ' || r.n || ' caso(s) P2 em ' || r.area,
              'Casos P2 da tua área nas últimas 24 h. Olha para cada um, conserta o que der e escreve o resultado. Lista:' || E'\n' || r.lista)
      returning id into v_desp;
      v := v || jsonb_build_object(r.area, jsonb_build_object('casos', r.n, 'despacho_id', v_desp));
    exception when others then
      v := v || jsonb_build_object(r.area, jsonb_build_object('casos', r.n, 'erro', left(sqlerrm, 120)));
    end;
  end loop;
  return v;
end $$;

-- 8. Migrar os avisos dos últimos 30 dias para casos; os mais antigos fecham-se como "histórico".
create or replace function public.sentinela_casos_migrar()
returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare r record; n integer := 0; v_hist integer; v_ass text; c_id bigint;
begin
  for r in
    select id, tipo, gravidade, chave_dedup, titulo, dados, criado_em, tratado_em
      from public.sentinela_eventos
     where caso_id is null and criado_em > now() - interval '30 days'
     order by criado_em
  loop
    v_ass := public._sentinela_assinatura(r.tipo, r.chave_dedup, r.titulo, coalesce(r.dados, '{}'::jsonb));
    insert into public.sentinela_casos (assinatura, area, prioridade, chefe, titulo, tipo, gravidade, primeira_vez, ultima_vez, vezes, ultimo_evento_id, dados, estado)
    values (v_ass, public._sentinela_caso_area(r.tipo, r.chave_dedup, coalesce(r.dados, '{}'::jsonb)),
            public._sentinela_caso_prioridade(r.tipo, r.gravidade, r.chave_dedup, coalesce(r.dados, '{}'::jsonb)),
            public._sentinela_caso_chefe(public._sentinela_caso_area(r.tipo, r.chave_dedup, coalesce(r.dados, '{}'::jsonb))),
            regexp_replace(coalesce(r.titulo, r.tipo), '\s*\([^)]*\d[^)]*\)\s*$', ''), r.tipo, r.gravidade, r.criado_em, r.criado_em, 1, r.id,
            coalesce(r.dados, '{}'::jsonb), 'aberto')
    on conflict (assinatura) do update
       set vezes = public.sentinela_casos.vezes + 1,
           ultima_vez = greatest(public.sentinela_casos.ultima_vez, excluded.ultima_vez),
           primeira_vez = least(public.sentinela_casos.primeira_vez, excluded.primeira_vez),
           ultimo_evento_id = excluded.ultimo_evento_id
    returning id into c_id;
    update public.sentinela_eventos set caso_id = c_id where id = r.id;
    n := n + 1;
  end loop;
  -- ligar os casos migrados às tarefas que os eventos já tinham (a mais recente)
  update public.sentinela_casos c
     set despacho_id = coalesce(c.despacho_id, (select e.despacho_id from public.sentinela_eventos e where e.caso_id = c.id and e.despacho_id is not null order by e.criado_em desc limit 1))
   where c.despacho_id is null;
  update public.sentinela_eventos set tratado_em = now(), tratado_por = 'historico'
   where tratado_em is null and criado_em <= now() - interval '30 days';
  get diagnostics v_hist = row_count;
  perform public.sentinela_casos_fechar_automatico();
  return jsonb_build_object('eventos_migrados', n, 'casos', (select count(*) from public.sentinela_casos), 'historico_fechado', v_hist,
                            'por_estado', (select jsonb_object_agg(estado, qt) from (select estado, count(*) as qt from public.sentinela_casos group by estado) s));
end $$;

-- Só o relógio (dono da base) chama estas: criam tarefas e fecham casos.
revoke all on function public.sentinela_casos_fechar_automatico(), public.sentinela_casos_escalar(),
  public.sentinela_casos_resumo_diario(), public.sentinela_casos_migrar() from public, anon, authenticated;

-- 9. O painel: lista e ações (ver, manda consertar, ignorar com motivo, reabrir).
create or replace function public.admin_casos_listar(p_area text default null, p_estado text default 'abertos', p_limite integer default 200)
returns jsonb language plpgsql stable security definer set search_path = public, pg_temp as $$
declare v jsonb;
begin
  if not coalesce(public.is_admin(), false) then raise exception 'só para administradores' using errcode = '42501'; end if;
  select jsonb_build_object(
    'lido_em', now(),
    'totais', (select jsonb_build_object(
        'abertos', count(*) filter (where estado not in ('fechado','ignorado')),
        'p0', count(*) filter (where estado not in ('fechado','ignorado') and prioridade = 'P0'),
        'p1', count(*) filter (where estado not in ('fechado','ignorado') and prioridade = 'P1'),
        'com_a_claude', count(*) filter (where estado = 'com-a-claude'),
        'espera_danilo', count(*) filter (where espera_danilo and estado not in ('fechado','ignorado')),
        'fechados_7d', count(*) filter (where estado = 'fechado' and fechado_em > now() - interval '7 days'))
       from public.sentinela_casos),
    'por_area', (select coalesce(jsonb_object_agg(area, n), '{}'::jsonb) from (
        select area, count(*) as n from public.sentinela_casos where estado not in ('fechado','ignorado') group by area) a),
    'casos', (select coalesce(jsonb_agg(to_jsonb(c) - 'dados' || jsonb_build_object(
                 'dados', c.dados - 'ultima_pessoa',
                 'tarefa_estado', (select d.estado from public.despacho d where d.id = c.despacho_id),
                 'historia', (select coalesce(jsonb_agg(jsonb_build_object('id', e.id, 'quando', e.criado_em, 'titulo', e.titulo) order by e.criado_em desc), '[]'::jsonb)
                              from (select * from public.sentinela_eventos e where e.caso_id = c.id order by e.criado_em desc limit 10) e))
               order by c.prioridade, c.ultima_vez desc), '[]'::jsonb)
              from (select * from public.sentinela_casos c
                     where (p_area is null or c.area = p_area)
                       and (case p_estado when 'abertos' then c.estado not in ('fechado','ignorado')
                                          when 'todos' then true else c.estado = p_estado end)
                     order by c.prioridade, c.ultima_vez desc limit greatest(coalesce(p_limite, 200), 1)) c))
  into v;
  return v;
end $$;
revoke all on function public.admin_casos_listar(text,text,integer) from public, anon;
grant execute on function public.admin_casos_listar(text,text,integer) to authenticated;

create or replace function public.admin_caso_acao(p_id bigint, p_acao text, p_motivo text default null)
returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare c public.sentinela_casos%rowtype; v_desp bigint; v_admin record;
begin
  select * into v_admin from public._admin_op_guard();
  select * into c from public.sentinela_casos where id = p_id for update;
  if not found then raise exception 'caso % não existe', p_id using errcode = 'P0002'; end if;
  if p_acao = 'consertar' then
    insert into public.despacho (origem, para, tipo, prioridade, titulo, tarefa)
    values ('evento', c.chefe, 'tarefa', 90, '[caso ' || c.id || ' ' || c.prioridade || '] ' || left(c.titulo, 120),
            'O Danilo mandou consertar o caso ' || c.id || ' (' || c.area || '). ' || coalesce('Nota dele: ' || p_motivo || '. ', '') ||
            'Escreve a causa, o conserto e a prova no resultado. Dados: ' || c.dados::text)
    returning id into v_desp;
    update public.sentinela_casos set estado = 'a-consertar', despacho_id = v_desp, atualizado_em = now() where id = p_id;
  elsif p_acao = 'ignorar' then
    if coalesce(trim(p_motivo), '') = '' then raise exception 'ignorar precisa de motivo' using errcode = '22023'; end if;
    update public.sentinela_casos set estado = 'ignorado', motivo_ignorado = trim(p_motivo), fechado_em = now(), fechado_por = 'danilo', atualizado_em = now() where id = p_id;
    update public.sentinela_eventos set tratado_em = now(), tratado_por = 'ignorado' where caso_id = p_id and tratado_em is null;
  elsif p_acao = 'reabrir' then
    update public.sentinela_casos set estado = case when prioridade in ('P0','P1') then 'com-o-chefe' else 'aberto' end,
           fechado_em = null, fechado_por = null, motivo_ignorado = null, reaberto_vezes = reaberto_vezes + 1, atualizado_em = now() where id = p_id;
  elsif p_acao = 'fechar' then
    update public.sentinela_casos set estado = 'fechado', fechado_em = now(), fechado_por = 'danilo', conserto = coalesce(p_motivo, conserto), atualizado_em = now() where id = p_id;
    update public.sentinela_eventos set tratado_em = now(), tratado_por = 'admin' where caso_id = p_id and tratado_em is null;
  elsif p_acao = 'observar' then
    update public.sentinela_casos set estado = 'em-observacao', atualizado_em = now() where id = p_id;
  else
    raise exception 'ação % desconhecida', p_acao using errcode = '22023';
  end if;
  insert into public.admin_audit_log (admin_id, admin_email, action, entity_type, entity_id_text, details)
  values (v_admin.admin_id, v_admin.admin_email, 'caso_' || p_acao, 'sentinela_caso', p_id::text, jsonb_build_object('motivo', p_motivo, 'despacho_id', v_desp));
  return jsonb_build_object('ok', true, 'id', p_id, 'acao', p_acao, 'despacho_id', v_desp);
end $$;
revoke all on function public.admin_caso_acao(bigint,text,text) from public, anon;
grant execute on function public.admin_caso_acao(bigint,text,text) to authenticated;

-- 10. Relógio: fecho automático e escalar de hora a hora; resumo diário às 08:10 Lisboa (07:10 UTC no inverno).
select cron.schedule('sentinela-casos-hora', '7 * * * *', $$select public.sentinela_casos_fechar_automatico(), public.sentinela_casos_escalar();$$)
 where not exists (select 1 from cron.job where jobname = 'sentinela-casos-hora');
select cron.schedule('sentinela-casos-resumo-diario', '10 7 * * *', $$select public.sentinela_casos_resumo_diario();$$)
 where not exists (select 1 from cron.job where jobname = 'sentinela-casos-resumo-diario');

-- 11. Migrar os avisos que já existem (uma vez; pode repetir-se, só apanha os sem caso).
select public.sentinela_casos_migrar();

-- PRONTO QUANDO: os avisos de 30 dias dão uma lista de casos sem repetidos; um erro de teste abre um caso só mesmo repetido
-- 5 vezes (chaves diferentes, mesma assinatura); as leituras ficam no e2e_log (prova em rollback).
