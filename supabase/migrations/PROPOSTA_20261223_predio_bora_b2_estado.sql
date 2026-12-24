-- PROPOSTA (missão predio-bora-2026-12-23, bloco 2, VERSÃO 2 depois da mudança do Danilo de 23/12 16:13). Quem aplica é a
-- Claude.ai, fora das janelas 11:30-14:30 e 18:30-22:30 (Lisboa), DEPOIS da b1 v2 (79 lugares, fonte cron/radar/nenhuma,
-- horario, nota_sinal).
--
-- VER QUEM ESTÁ MESMO A TRABALHAR, para a cena 3D e para a lista do painel.
--   admin_predio_estado()  → jsonb {lido_em, andares[{andar,nome,acesa,a_trabalhar,lugares[...]}], totais, trabalhos[...]}.
--     estado de cada lugar: a-trabalhar (à mesa, luz verde: despacho em 'executando', corrida aberta ou sinal há < 6 min),
--     livre (anda pela sala: sinal < 24 h), parado (+24 h), sem-trabalho (+7 dias), desligado (de pé, apagado),
--     sem-sinal, vaga, candidato. Ninguém dorme; estar só ligado não acende nada (regra do Danilo 23/12).
--     fontes: corridas (agentes_corridas/despacho), e2e_log (fluxo ~* sinal_chave), ia_gastos (robo), cron (cron.job_run_details,
--     jobname começa por sinal_chave), radar (radar_videos.recolhido_em), maquina (maquinas.ultima_vez), nenhuma.
--   admin_predio_caminho(p_despacho) → o caminho real de um trabalho (origem → para → corridas → fiscal).
--   gatilho agentes_corridas_batimento_vps → bate o coração de maquinas.vps a cada corrida de agente da VPS.
-- Só leitura nas funções (is_admin()). Nada de dinheiro.
-- Desfazer: drop function if exists public.admin_predio_estado(); drop function if exists public.admin_predio_caminho(bigint);
--           drop trigger if exists agentes_corridas_batimento_vps on public.agentes_corridas;
--           drop function if exists public.agentes_corridas_bate_vps();

set local lock_timeout = '2s';
set local statement_timeout = '20s';

-- 1. Batimento da VPS a partir das corridas.
create or replace function public.agentes_corridas_bate_vps()
returns trigger
language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if exists (select 1 from public.agentes_estado e where e.agente = new.agente and coalesce(e.computador, 'vps') = 'vps') then
    update public.maquinas set ultima_vez = greatest(coalesce(ultima_vez, new.quando), coalesce(new.quando, now())),
           nota = 'Hostinger srv1786862 — sinal pelas corridas dos agentes (gatilho agentes_corridas_batimento_vps) e pelo despachante'
     where nome = 'vps';
    if not found then
      insert into public.maquinas (nome, ultima_vez, nota) values ('vps', coalesce(new.quando, now()), 'Hostinger srv1786862 — sinal pelas corridas dos agentes');
    end if;
  end if;
  return new;
end $$;
revoke all on function public.agentes_corridas_bate_vps() from public, anon, authenticated;
drop trigger if exists agentes_corridas_batimento_vps on public.agentes_corridas;
create trigger agentes_corridas_batimento_vps after insert on public.agentes_corridas
  for each row execute function public.agentes_corridas_bate_vps();

-- 2. O estado do prédio.
create or replace function public.admin_predio_estado()
returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare
  v jsonb;
  v_agora timestamptz := now();
begin
  if not coalesce(public.is_admin(), false) then
    raise exception 'só para administradores' using errcode = '42501';
  end if;

  with lug as (
    select * from public.predio_lugares
  ),
  s_corridas as (
    select c.agente, max(c.quando) as ultimo,
           bool_or(c.ok is null and c.quando > v_agora - interval '30 minutes') as corrida_aberta,
           count(*) filter (where c.quando > v_agora - interval '7 days') as corridas_7d,
           count(*) filter (where c.ok is false and c.quando > v_agora - interval '7 days') as falhas_7d,
           coalesce(sum(c.custo_eur) filter (where c.quando > v_agora - interval '7 days'), 0) as custo_7d_eur
    from public.agentes_corridas c where c.quando > v_agora - interval '60 days' group by c.agente
  ),
  s_despacho as (
    select d.para as agente, bool_or(d.estado = 'executando' and d.iniciada_em > v_agora - interval '30 minutes') as executando,
           max(d.terminada_em) as ultima_terminada,
           count(*) filter (where d.auditada is false and d.auditada_em > v_agora - interval '7 days') as chumbos_7d,
           count(*) filter (where d.estado = 'falhou' and d.atualizada_em > v_agora - interval '7 days') as falhou_7d,
           count(*) filter (where d.estado in ('aberta', 'a-espera-do-danilo', 'a-espera-do-pc')) as na_fila
    from public.despacho d where d.created_at > v_agora - interval '30 days' group by d.para
  ),
  ultima_tarefa as (
    select distinct on (d.para) d.para as agente, d.id, d.titulo, d.estado, left(d.resultado, 400) as resultado,
           left(d.prova, 300) as prova, d.iniciada_em, d.terminada_em, d.origem, d.auditada, left(d.auditoria_nota, 300) as auditoria_nota
    from public.despacho d where d.created_at > v_agora - interval '30 days'
    order by d.para, (d.estado = 'executando') desc, coalesce(d.terminada_em, d.iniciada_em, d.created_at) desc
  ),
  s_e2e as (
    select l.agente, max(e.created_at) as ultimo,
           count(*) filter (where e.created_at > v_agora - interval '24 hours') as sinais_24h,
           count(*) filter (where e.estado in ('erro', 'falhou', 'bloqueado') and e.created_at > v_agora - interval '7 days') as erros_7d,
           (array_agg(e.fluxo order by e.created_at desc))[1] as ultimo_fluxo
    from lug l
    join lateral (select e.created_at, e.estado, e.fluxo from public.e2e_log e
                  where e.created_at > v_agora - interval '30 days' and e.fluxo ~* l.sinal_chave) e on true
    where l.fonte_sinal = 'e2e_log' group by l.agente
  ),
  s_gastos as (
    select l.agente, max(g.quando) as ultimo, count(*) filter (where g.quando > v_agora - interval '24 hours') as sinais_24h,
           coalesce(sum(g.custo_usd) filter (where g.quando > v_agora - interval '7 days'), 0) as custo_7d_usd,
           count(*) filter (where g.ok is false and g.quando > v_agora - interval '7 days') as erros_7d
    from lug l join public.ia_gastos g on g.robo = l.sinal_chave and g.quando > v_agora - interval '30 days'
    where l.fonte_sinal = 'ia_gastos' group by l.agente
  ),
  s_cron as (
    select l.agente, max(r.start_time) as ultimo,
           count(*) filter (where r.start_time > v_agora - interval '24 hours') as sinais_24h,
           count(*) filter (where r.status = 'failed' and r.start_time > v_agora - interval '24 hours') as erros_7d
    from lug l
    join cron.job j on j.jobname like l.sinal_chave || '%'
    join cron.job_run_details r on r.jobid = j.jobid and r.start_time > v_agora - interval '2 days'
    where l.fonte_sinal = 'cron' group by l.agente
  ),
  s_radar as (
    select l.agente, (select max(recolhido_em) from public.radar_videos) as ultimo,
           (select count(*) from public.radar_videos where recolhido_em > v_agora - interval '24 hours') as sinais_24h
    from lug l where l.fonte_sinal = 'radar'
  ),
  s_maq as (
    select l.agente, m.ultima_vez as ultimo from lug l join public.maquinas m on m.nome = l.sinal_chave where l.fonte_sinal = 'maquina'
  ),
  tudo as (
    select l.*,
           case l.fonte_sinal
             when 'corridas'  then greatest(sc.ultimo, sd.ultima_terminada, l.ultima_corrida)
             when 'e2e_log'   then se.ultimo when 'ia_gastos' then sg.ultimo when 'cron' then scr.ultimo
             when 'radar'     then sr.ultimo when 'maquina'   then sm.ultimo else null
           end as ultimo_sinal,
           coalesce(sd.executando, false) or coalesce(sc.corrida_aberta, false) as tarefa_a_correr,
           coalesce(sc.corridas_7d, 0) as corridas_7d, coalesce(sc.falhas_7d, 0) + coalesce(sd.falhou_7d, 0) as falhas_7d,
           coalesce(sd.chumbos_7d, 0) as chumbos_fiscal_7d, coalesce(sd.na_fila, 0) as na_fila,
           coalesce(sc.custo_7d_eur, 0) as custo_7d_eur, coalesce(sg.custo_7d_usd, 0) as custo_7d_usd,
           coalesce(se.sinais_24h, 0) + coalesce(sg.sinais_24h, 0) + coalesce(scr.sinais_24h, 0) + coalesce(sr.sinais_24h, 0) as sinais_24h,
           coalesce(se.erros_7d, 0) + coalesce(sg.erros_7d, 0) + coalesce(scr.erros_7d, 0) as erros_sinal_7d,
           se.ultimo_fluxo,
           ut.id as tarefa_id, ut.titulo as tarefa_titulo, ut.estado as tarefa_estado, ut.resultado as tarefa_resultado,
           ut.prova as tarefa_prova, ut.origem as tarefa_origem, ut.iniciada_em as tarefa_inicio, ut.terminada_em as tarefa_fim,
           ut.auditada as tarefa_auditada, ut.auditoria_nota as tarefa_auditoria
    from lug l
    left join s_corridas sc on sc.agente = l.agente
    left join s_despacho sd on sd.agente = l.agente
    left join ultima_tarefa ut on ut.agente = l.agente
    left join s_e2e se on se.agente = l.agente
    left join s_gastos sg on sg.agente = l.agente
    left join s_cron scr on scr.agente = l.agente
    left join s_radar sr on sr.agente = l.agente
    left join s_maq sm on sm.agente = l.agente
  ),
  com_estado as (
    select t.*,
           (t.tarefa_a_correr or t.ultimo_sinal > v_agora - interval '6 minutes') as a_trabalhar_agora,
           case
             when t.fase in ('saiu', 'suspenso') then 'desligado'
             when t.fase = 'vaga' then 'vaga'
             when t.fase in ('entrevista', 'estagio') then 'candidato'
             when t.tarefa_a_correr or t.ultimo_sinal > v_agora - interval '6 minutes' then 'a-trabalhar'
             when t.fonte_sinal = 'corridas' and (t.arquivado or not t.ligado) then 'desligado'
             when t.ultimo_sinal is null then (case when t.horario is not null then 'livre' else 'sem-sinal' end)
             when t.ultimo_sinal > v_agora - interval '24 hours' then 'livre'
             when t.ultimo_sinal > v_agora - interval '7 days' then 'parado'
             else (case when t.horario is not null then 'livre' else 'sem-trabalho' end)
           end as estado,
           (t.tarefa_a_correr or t.ultimo_sinal > v_agora - interval '24 hours') as sala_acesa
    from tudo t
  )
  select jsonb_build_object(
           'lido_em', v_agora,
           'modo_reserva', false,
           'andares', (
             select jsonb_agg(jsonb_build_object('andar', x.andar, 'nome', x.andar_nome, 'acesa', x.acesa, 'a_trabalhar', x.a_trabalhar,
                                                 'lugares', x.lugares) order by x.andar desc)
             from (
               select andar, max(andar_nome) as andar_nome, bool_or(sala_acesa) as acesa, bool_or(estado = 'a-trabalhar') as a_trabalhar,
                      jsonb_agg(jsonb_build_object(
                        'agente', agente, 'nome', nome, 'chefe', chefe, 'papel', papel, 'fase', fase, 'estado', estado,
                        'sala_acesa', sala_acesa, 'ultimo_sinal', ultimo_sinal, 'fonte_sinal', fonte_sinal, 'horario', horario,
                        'nota_sinal', nota_sinal, 'ligado', ligado, 'computador', computador, 'substituto', substituto,
                        'teto_dia_eur', teto_dia_eur, 'corridas_7d', corridas_7d, 'falhas_7d', falhas_7d,
                        'chumbos_fiscal_7d', chumbos_fiscal_7d, 'na_fila', na_fila, 'custo_7d_eur', custo_7d_eur,
                        'custo_7d_usd', custo_7d_usd, 'sinais_24h', sinais_24h, 'erros_sinal_7d', erros_sinal_7d,
                        'ultimo_fluxo', ultimo_fluxo,
                        'tarefa', case when tarefa_id is null then null else jsonb_build_object(
                           'id', tarefa_id, 'titulo', tarefa_titulo, 'estado', tarefa_estado, 'resultado', tarefa_resultado,
                           'prova', tarefa_prova, 'origem', tarefa_origem, 'inicio', tarefa_inicio, 'fim', tarefa_fim,
                           'auditada', tarefa_auditada, 'auditoria_nota', tarefa_auditoria) end
                      ) order by (chefe in (select l2.agente from lug l2 where l2.andar = com_estado.andar)) nulls first, (fase = 'saiu'), agente) as lugares
               from com_estado
               where fase <> 'saiu' or ultimo_sinal > v_agora - interval '30 days'
               group by andar
             ) x),
           'totais', (select jsonb_build_object(
               'lugares', count(*) filter (where fase <> 'saiu'),
               'a_trabalhar', count(*) filter (where estado = 'a-trabalhar'),
               'livres', count(*) filter (where estado = 'livre'),
               'parados', count(*) filter (where estado in ('parado', 'sem-trabalho')),
               'sem_sinal', count(*) filter (where estado = 'sem-sinal'),
               'desligados', count(*) filter (where estado = 'desligado' and fase <> 'saiu'),
               'vagas', count(*) filter (where fase = 'vaga'),
               'em_entrevista', count(*) filter (where fase = 'entrevista'),
               'em_estagio', count(*) filter (where fase = 'estagio')) from com_estado),
           'trabalhos', (
             select coalesce(jsonb_agg(jsonb_build_object('id', y.id, 'titulo', y.titulo, 'origem', y.origem, 'para', y.para, 'estado', y.estado,
                                                          'criada', y.created_at, 'fim', y.terminada_em, 'passos', y.passos, 'fiscal', y.fiscal)
                                       order by y.id desc), '[]'::jsonb)
             from (select d.id, left(d.titulo, 110) as titulo, d.origem, d.para, d.estado, d.created_at, d.terminada_em,
                          coalesce((select jsonb_agg(r.agente order by r.quando) from public.agentes_corridas r where r.despacho_id = d.id), '[]'::jsonb) as passos,
                          left(d.auditoria_nota, 17) as fiscal
                   from public.despacho d order by d.id desc limit 14) y))
    into v;
  return v;
end $$;
revoke all on function public.admin_predio_estado() from public, anon;
grant execute on function public.admin_predio_estado() to authenticated;
comment on function public.admin_predio_estado() is 'Prédio da Bora (cena 3D + lista): estado de cada um dos 79 lugares; a-trabalhar só com tarefa a correr ou sinal há < 6 min. Só admin. Missão predio-bora-2026-12-23.';

-- 3. O caminho de um trabalho (vista "Segue um trabalho").
create or replace function public.admin_predio_caminho(p_despacho bigint)
returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare v jsonb;
begin
  if not coalesce(public.is_admin(), false) then
    raise exception 'só para administradores' using errcode = '42501';
  end if;
  select jsonb_build_object(
           'despacho', jsonb_build_object('id', d.id, 'origem', d.origem, 'para', d.para, 'titulo', d.titulo, 'estado', d.estado,
                                          'criada', d.created_at, 'inicio', d.iniciada_em, 'fim', d.terminada_em,
                                          'resultado', left(d.resultado, 600), 'prova', left(d.prova, 400),
                                          'precisa_auditoria', d.precisa_auditoria, 'auditada', d.auditada,
                                          'auditoria_nota', left(d.auditoria_nota, 400), 'auditada_em', d.auditada_em,
                                          'tentativas_fiscal', d.auditoria_tentativas),
           'passos', coalesce((
             select jsonb_agg(jsonb_build_object('n', c.n, 'agente', c.agente, 'origem', c.origem, 'quando', c.quando, 'ok', c.ok, 'ms', c.ms,
                                                 'modelo', c.modelo, 'custo_eur', c.custo_eur, 'pedido', left(c.pedido, 200),
                                                 'resultado', left(c.resultado, 300), 'erro', left(c.erro, 200), 'aberta', c.ok is null) order by c.n)
             from (select row_number() over (order by quando, id) as n, * from public.agentes_corridas where despacho_id = d.id) c), '[]'::jsonb))
    into v
  from public.despacho d where d.id = p_despacho;
  if v is null then
    raise exception 'tarefa % não existe', p_despacho using errcode = 'P0002';
  end if;
  return v;
end $$;
revoke all on function public.admin_predio_caminho(bigint) from public, anon;
grant execute on function public.admin_predio_caminho(bigint) to authenticated;
comment on function public.admin_predio_caminho(bigint) is 'Caminho real de uma tarefa pelos andares: despacho → corridas por despacho_id → fiscal. Só admin.';

-- PRONTO QUANDO: uma tarefa de teste aparece "a-trabalhar" enquanto corre e deixa de aparecer quando acaba (prova em
-- rollback no e2e_log); os 79 lugares vêm com estado; os robôs do relógio (cron) têm sinal.
