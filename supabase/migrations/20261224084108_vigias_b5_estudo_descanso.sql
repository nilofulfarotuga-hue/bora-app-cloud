-- PROPOSTA (missão vigias-painel-2026-12-23, BLOCO 5 — ESTUDO E DESCANSO). Quem aplica é a Claude.ai, fora das janelas
-- 11:30-14:30 e 18:30-22:30 (Lisboa). Depende de PROPOSTA_20261223_predio_bora_b1 e b2 (prédio) e da b1 desta missão.
--
-- robo_estudos: liga um vídeo a um robô com motivo medido, o que aprendeu, teste antes/depois e a decisão do chefe.
-- Aprovado entra em licoes_robos. No máximo 1 por robô por semana. admin_predio_estado() passa a devolver também
-- estado_cena (a-trabalhar, no-sofa, a-estudar, a-dormir, em-revisao, a-chegar), motivo_dormir, dias_dormir e em_revisao,
-- sem tirar nenhum campo (o contrato postMessage da cena 3D só ganha campos). Fiscal dos Erros: ronda diária que lista os
-- casos fora do prazo e abre uma tarefa para a Claude.
-- O que mexe: tabela nova robo_estudos (+RLS); coluna nova agentes_estado.papel_prevencao; gatilho robo_estudos_aprovado;
-- admin_predio_estado (versão 3: substitui a da b2 do prédio); função nova fiscal_erros_ronda; linha nova em agentes_estado.
-- Desfazer: drop function if exists public.fiscal_erros_ronda(); drop trigger if exists robo_estudos_aprovado on public.robo_estudos;
--   drop function if exists public._robo_estudos_aprovado(); drop table if exists public.robo_estudos;
--   alter table public.agentes_estado drop column if exists papel_prevencao; repor admin_predio_estado da b2 do prédio.

set local lock_timeout = '2s';
set local statement_timeout = '30s';

-- 1. Estudos dos robôs.
create table if not exists public.robo_estudos (
  id             bigserial primary key,
  robo           text not null references public.agentes_estado(agente),
  youtube_id     text,
  video_titulo   text,
  motivo_medido  text not null,          -- a necessidade medida (ex.: "3 chumbos do fiscal em 7 dias por prova fraca")
  aprendeu       text,
  teste_antes    text,
  teste_depois   text,
  decisao_chefe  text check (decisao_chefe in ('pendente', 'aprovado', 'recusado')) default 'pendente',
  quem_decidiu   text,
  decidido_em    timestamptz,
  aberto_em      timestamptz not null default now(),
  semana_lisboa  date not null default (date_trunc('week', now() at time zone 'Europe/Lisbon'))::date,  -- a segunda-feira (Lisboa) da semana em que abriu
  fechado_em     timestamptz,
  licao_id       bigint
);
comment on table public.robo_estudos is 'Estudo de um robô (vigias-painel-2026-12-23 B5): vídeo + motivo medido + teste antes/depois + decisão do chefe. Máx. 1 por robô por semana (semana_lisboa). Aprovado → licoes_robos.';
create unique index if not exists robo_estudos_um_por_semana on public.robo_estudos (robo, semana_lisboa);
create index if not exists robo_estudos_abertos_idx on public.robo_estudos (robo) where fechado_em is null;
alter table public.robo_estudos enable row level security;
drop policy if exists robo_estudos_admin on public.robo_estudos;
create policy robo_estudos_admin on public.robo_estudos for all to authenticated
  using (coalesce(public.is_admin(), false)) with check (coalesce(public.is_admin(), false));
grant select, insert, update on public.robo_estudos to authenticated;

create or replace function public._robo_estudos_aprovado()
returns trigger language plpgsql security definer set search_path = public, pg_temp as $$
declare v_id bigint;
begin
  if new.decisao_chefe = 'aprovado' and (old.decisao_chefe is distinct from 'aprovado') and new.licao_id is null then
    insert into public.licoes_robos (robo, errou, regra, origem, vezes, ativa)
    values (new.robo, coalesce(new.motivo_medido, 'estudo'), coalesce(new.aprendeu, '(sem texto)'), 'estudo ' || new.id || coalesce(' / yt ' || new.youtube_id, ''), 1, true)
    returning id into v_id;
    new.licao_id := v_id;
    new.decidido_em := coalesce(new.decidido_em, now());
    new.fechado_em := coalesce(new.fechado_em, now());
  elsif new.decisao_chefe = 'recusado' and (old.decisao_chefe is distinct from 'recusado') then
    new.decidido_em := coalesce(new.decidido_em, now());
    new.fechado_em := coalesce(new.fechado_em, now());
  end if;
  return new;
end $$;
drop trigger if exists robo_estudos_aprovado on public.robo_estudos;
create trigger robo_estudos_aprovado before update on public.robo_estudos for each row execute function public._robo_estudos_aprovado();

-- 2. Papéis de prevenção (vigias, fiscais, guardas) não entram em revisão por dormirem.
alter table public.agentes_estado add column if not exists papel_prevencao boolean not null default false;
update public.agentes_estado set papel_prevencao = true
 where agente in ('muse', 'fiscal', 'seguranca', 'cron-saude-chaves', 'cron-vigia-dinheiro', 'cron-vigia-servidor', 'guardiao-ram', 'faxineiro-vps',
                  'vigia-cliente', 'vigia-estafeta', 'vigia-loja', 'vigia-casa', 'vigia-painel', 'fiscal-erros', 'cron-payments-reconciler', 'cron-robos-precos')
    or departamento = 'vigias';

-- 3. O Fiscal dos Erros: lugar no prédio.
insert into public.agentes_estado (agente, ligado, papel, departamento, computador, teto_dia_eur, arquivado, fonte_sinal, sinal_chave, fase, nome_visivel, nota_sinal, andar, chefe, papel_prevencao)
values ('fiscal-erros', true, 'Fiscal dos Erros: casos abertos, prazos e segurança; ronda diária', 'vigias', null, 0, false, 'corridas', null, 'contratado', 'Fiscal dos Erros', 'Ronda diária às 08:20 (Lisboa)', 9, 'claude-ai', true)
on conflict (agente) do update set papel = excluded.papel, nome_visivel = excluded.nome_visivel, andar = excluded.andar, chefe = excluded.chefe, papel_prevencao = true, arquivado = false;

-- 4. admin_predio_estado v3: os mesmos campos de antes + estado_cena, motivo_dormir, dias_dormir, em_revisao, a_estudar.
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
    select pl.*, coalesce(ae.papel_prevencao, false) as papel_prevencao, ae.nota,
           (concat_ws(' ', ae.nota, ae.papel) ~* '(parad[oa]|silenciad[oa]) por ordem') as parado_por_ordem
      from public.predio_lugares pl join public.agentes_estado ae on ae.agente = pl.agente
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
  e2e_fluxo as materialized (
    select e.fluxo, max(e.created_at) as ultimo, count(*) filter (where e.created_at > v_agora - interval '24 hours') as s24,
           count(*) filter (where e.estado in ('erro', 'falhou', 'bloqueado') and e.created_at > v_agora - interval '7 days') as er7
    from public.e2e_log e where e.created_at > v_agora - interval '8 days' group by e.fluxo
  ),
  s_e2e as (
    select l.agente, max(e.ultimo) as ultimo, sum(e.s24) as sinais_24h, sum(e.er7) as erros_7d,
           (array_agg(e.fluxo order by e.ultimo desc))[1] as ultimo_fluxo
    from lug l join e2e_fluxo e on e.fluxo ~* l.sinal_chave
    where l.fonte_sinal = 'e2e_log' group by l.agente
  ),
  s_gastos as (
    select l.agente, max(g.quando) as ultimo, count(*) filter (where g.quando > v_agora - interval '24 hours') as sinais_24h,
           coalesce(sum(g.custo_usd) filter (where g.quando > v_agora - interval '7 days'), 0) as custo_7d_usd,
           count(*) filter (where g.ok is false and g.quando > v_agora - interval '7 days') as erros_7d
    from lug l join public.ia_gastos g on g.robo = l.sinal_chave and g.quando > v_agora - interval '30 days'
    where l.fonte_sinal = 'ia_gastos' group by l.agente
  ),
  cron_job as materialized (
    select r.jobid, max(r.start_time) as ultimo, count(*) filter (where r.start_time > v_agora - interval '24 hours') as s24,
           count(*) filter (where r.status = 'failed' and r.start_time > v_agora - interval '24 hours') as er
    from cron.job_run_details r where r.runid > (select max(runid) - 25000 from cron.job_run_details) group by r.jobid
  ),
  s_cron as (
    select l.agente, max(r.ultimo) as ultimo, sum(r.s24) as sinais_24h, sum(r.er) as erros_7d
    from lug l join cron.job j on j.jobname like l.sinal_chave || '%' join cron_job r on r.jobid = j.jobid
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
  s_estudo as (
    select e.robo as agente, e.video_titulo, e.motivo_medido, e.aberto_em from public.robo_estudos e where e.fechado_em is null
  ),
  s_casos as (
    select chefe as agente, count(*) as casos_abertos from public.sentinela_casos where estado not in ('fechado', 'ignorado') group by chefe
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
           ut.auditada as tarefa_auditada, ut.auditoria_nota as tarefa_auditoria,
           es.video_titulo as estudo_video, es.motivo_medido as estudo_motivo, es.aberto_em as estudo_desde,
           coalesce(ca.casos_abertos, 0) as casos_abertos
    from lug l
    left join s_corridas sc on sc.agente = l.agente
    left join s_despacho sd on sd.agente = l.agente
    left join ultima_tarefa ut on ut.agente = l.agente
    left join s_e2e se on se.agente = l.agente
    left join s_gastos sg on sg.agente = l.agente
    left join s_cron scr on scr.agente = l.agente
    left join s_radar sr on sr.agente = l.agente
    left join s_maq sm on sm.agente = l.agente
    left join s_estudo es on es.agente = l.agente
    left join s_casos ca on ca.agente = l.agente
  ),
  com_estado as (
    select t.*,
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
           (t.tarefa_a_correr or t.ultimo_sinal > v_agora - interval '24 hours') as sala_acesa,
           case when t.ultimo_sinal is null then null else floor(extract(epoch from v_agora - t.ultimo_sinal) / 86400)::int end as dias_sem_sinal
    from tudo t
  ),
  com_cena as (
    select c.*,
           case
             when c.fase in ('vaga', 'entrevista', 'estagio') then 'a-chegar'
             when c.estado = 'a-trabalhar' then 'a-trabalhar'
             when c.estudo_desde is not null and c.estado <> 'desligado' then 'a-estudar'
             when c.estado = 'livre' then 'no-sofa'
             when c.estado = 'desligado' and c.fase in ('saiu', 'suspenso') then 'a-dormir'
             when c.estado in ('parado', 'sem-trabalho', 'sem-sinal', 'desligado')
                  and coalesce(c.dias_sem_sinal, 999) >= 14 and not c.papel_prevencao and not c.parado_por_ordem then 'em-revisao'
             else 'a-dormir'
           end as estado_cena,
           case
             when c.fase = 'saiu' then 'saiu da empresa'
             when c.fase = 'suspenso' then 'suspenso' || coalesce(': ' || c.nota, '')
             when c.parado_por_ordem then 'parado por ordem do Danilo'
             when c.estado = 'desligado' then 'desligado' || coalesce(' (' || c.nota || ')', '')
             when c.estado = 'sem-sinal' then 'nunca deu sinal' || coalesce(': ' || c.nota_sinal, '')
             when c.estado in ('parado', 'sem-trabalho') then 'sem trabalho há ' || coalesce(c.dias_sem_sinal::text, '?') || ' dias'
             else null
           end as motivo_dormir
    from com_estado c
  )
  select jsonb_build_object(
           'lido_em', v_agora,
           'modo_reserva', false,
           'versao', 3,
           'andares', (
             select jsonb_agg(jsonb_build_object('andar', x.andar, 'nome', x.andar_nome, 'acesa', x.acesa, 'a_trabalhar', x.a_trabalhar,
                                                 'lugares', x.lugares) order by x.andar desc)
             from (
               select andar, max(andar_nome) as andar_nome, bool_or(sala_acesa) as acesa, bool_or(estado = 'a-trabalhar') as a_trabalhar,
                      jsonb_agg(jsonb_build_object(
                        'agente', agente, 'nome', nome, 'chefe', chefe, 'papel', papel, 'fase', fase, 'estado', estado,
                        'estado_cena', estado_cena, 'motivo_dormir', motivo_dormir, 'dias_dormir', dias_sem_sinal,
                        'em_revisao', estado_cena = 'em-revisao', 'papel_prevencao', papel_prevencao,
                        'estudo', case when estudo_desde is null then null else jsonb_build_object('video', estudo_video, 'motivo', estudo_motivo, 'desde', estudo_desde) end,
                        'casos_abertos', casos_abertos,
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
                      ) order by (chefe in (select l2.agente from lug l2 where l2.andar = com_cena.andar)) nulls first, (fase = 'saiu'), agente) as lugares
               from com_cena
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
               'em_estagio', count(*) filter (where fase = 'estagio'),
               'no_sofa', count(*) filter (where estado_cena = 'no-sofa'),
               'a_estudar', count(*) filter (where estado_cena = 'a-estudar'),
               'a_dormir', count(*) filter (where estado_cena = 'a-dormir' and fase <> 'saiu'),
               'em_revisao', count(*) filter (where estado_cena = 'em-revisao'),
               'a_chegar', count(*) filter (where estado_cena = 'a-chegar')) from com_cena),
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
comment on function public.admin_predio_estado() is 'Prédio da Bora v3 (vigias-painel B5): estado + estado_cena (a-trabalhar, no-sofa, a-estudar, a-dormir com motivo e dias, em-revisao aos 14 dias, a-chegar). Só admin.';

-- 5. Fiscal dos Erros: ronda diária dos casos fora do prazo (P0 > 2 h, P1 > 24 h, P2 > 7 dias abertos; com-a-claude > 48 h).
create or replace function public.fiscal_erros_ronda()
returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare v_ini timestamptz := clock_timestamp(); r record; v_lista text := ''; v_n integer := 0; v_desp bigint; v_rev integer;
begin
  for r in
    select c.id, c.area, c.prioridade, c.estado, c.titulo, c.chefe, c.espera_danilo,
           extract(epoch from now() - coalesce(c.primeira_vez, c.criado_em)) / 3600 as horas
      from public.sentinela_casos c
     where c.estado not in ('fechado', 'ignorado')
       and ((c.prioridade = 'P0' and c.primeira_vez < now() - interval '2 hours')
         or (c.prioridade = 'P1' and c.primeira_vez < now() - interval '24 hours')
         or (c.prioridade = 'P2' and c.primeira_vez < now() - interval '7 days')
         or (c.estado = 'com-a-claude' and c.atualizado_em < now() - interval '48 hours'))
     order by c.prioridade, c.primeira_vez limit 40
  loop
    v_n := v_n + 1;
    v_lista := v_lista || E'\n• #' || r.id || ' ' || r.prioridade || ' ' || r.area || ' (' || r.estado || ', ' || round(r.horas) || ' h, chefe ' || coalesce(r.chefe, '?') || case when r.espera_danilo then ', espera o Danilo' else '' end || '): ' || left(r.titulo, 90);
  end loop;
  begin
    -- precisa de sessão de admin; do relógio (sem sessão) fica -1 e a tarefa diz "não contado"
    select count(*) into v_rev from jsonb_array_elements(public.admin_predio_estado()->'andares') a, jsonb_array_elements(a->'lugares') l where l->>'estado_cena' = 'em-revisao';
  exception when others then
    v_rev := -1;
  end;
  if v_n > 0 then
    insert into public.despacho (origem, para, tipo, prioridade, titulo, tarefa)
    values ('relogio', 'claude-ai', 'pergunta', 70, 'Fiscal dos Erros: ' || v_n || ' caso(s) fora do prazo',
            'Ronda do Fiscal dos Erros. Casos fora do prazo (P0 > 2 h, P1 > 24 h, P2 > 7 dias, com a Claude > 48 h):' || v_lista ||
            E'\nRobôs em revisão (14 dias a dormir): ' || v_rev || '. Decide por caso: consertar, ignorar com motivo, ou esperar o Danilo (dinheiro).')
    returning id into v_desp;
  end if;
  insert into public.agentes_corridas (agente, origem, quando, ok, ms, resultado, pedido, despacho_id)
  values ('fiscal-erros', 'relogio', now(), true, (extract(epoch from clock_timestamp() - v_ini) * 1000)::int,
          v_n || ' caso(s) fora do prazo; ' || v_rev || ' robô(s) em revisão', 'ronda diária', v_desp);
  return jsonb_build_object('fora_do_prazo', v_n, 'em_revisao', v_rev, 'despacho_id', v_desp, 'lista', v_lista);
end $$;
revoke all on function public.fiscal_erros_ronda() from public, anon, authenticated;
select cron.schedule('fiscal-erros-ronda', '20 7 * * *', $$select public.fiscal_erros_ronda();$$)
 where not exists (select 1 from cron.job where jobname = 'fiscal-erros-ronda');

-- PRONTO QUANDO: SELECT com o estado de todos os lugares e o motivo de cada um que dorme (prova em rollback no e2e_log).
