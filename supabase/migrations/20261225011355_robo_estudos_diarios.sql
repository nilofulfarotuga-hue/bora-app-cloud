-- Estudos todos os dias (ordem do Danilo, 25/12/2026 01:11: "tem que ser todo dia, mais que um, uns 15 a 40"), até 40 vídeos por dia,
-- com motor grátis na Edge Function estudos-agentes em vez de tarefas ao Emerson (que gastavam motor pago).
set local lock_timeout = '2s';
set local statement_timeout = '30s';

alter table public.robo_estudos add column if not exists dia_lisboa date;
update public.robo_estudos set dia_lisboa = (aberto_em at time zone 'Europe/Lisbon')::date where dia_lisboa is null;
alter table public.robo_estudos alter column dia_lisboa set default (now() at time zone 'Europe/Lisbon')::date, alter column dia_lisboa set not null;
drop index if exists public.robo_estudos_um_por_semana;
create unique index if not exists robo_estudos_robo_video on public.robo_estudos (robo, youtube_id);
create index if not exists robo_estudos_dia_idx on public.robo_estudos (dia_lisboa);

-- Abre os vídeos do dia até p_max: 1 por agente em cada volta (até 3 voltas), primeiro quem tem menos estudos.
create or replace function public.robo_estudos_abrir(p_max integer default 40) returns integer
language plpgsql security definer set search_path = public, pg_temp as $$
declare t record; v record; n int; v_novos int := 0; v_dia date := (now() at time zone 'Europe/Lisbon')::date; i int;
begin
  -- fecha os de dias anteriores já estudados, esgotados ou com mais de 3 dias
  update robo_estudos set fechado_em = now()
   where fechado_em is null and dia_lisboa < v_dia and (aprendeu is not null or tentativas >= 3 or dia_lisboa < v_dia - 3);
  select count(*) into n from robo_estudos where fechado_em is null and aprendeu is null;
  n := least(greatest(p_max, 0), 60) - n;
  for i in 1..3 loop
    for t in select et.robo, et.tema_re from robo_estudo_temas et join agentes_estado a on a.agente = et.robo
              where et.ativo and a.fase = 'contratado' and not coalesce(a.arquivado, false)
                and (select count(*) from robo_estudos e where e.robo = et.robo and e.fechado_em is null) < i
              order by (select count(*) from robo_estudos e where e.robo = et.robo), et.robo loop
      exit when v_novos >= n;
      select r.youtube_id, r.titulo into v from radar_videos r
       where r.titulo ~* t.tema_re and r.nota_utilidade >= 6 and coalesce(r.veredito, '') <> 'rejeitado'
         and (length(r.transcricao) > 1500 or length(r.transcricao_resumida) > 250)
         and not exists (select 1 from robo_estudos e where e.youtube_id = r.youtube_id)
       order by (r.recolhido_em > now() - interval '14 days') desc, (length(r.transcricao) > 1500) desc nulls last,
                (coalesce(r.veredito, 'novo') in ('novo', 'pendente')) desc, r.nota_utilidade desc, r.recolhido_em desc limit 1;
      if not found then continue; end if;
      insert into robo_estudos (robo, youtube_id, video_titulo, motivo_medido) values (t.robo, v.youtube_id, v.titulo, 'Vídeo do dia, tema do cargo') on conflict do nothing;
      v_novos := v_novos + 1;
    end loop;
  end loop;
  return v_novos;
end $$;
drop function if exists public.robo_estudos_abrir();

create or replace function public.robo_estudos_proximos(p_n integer default 4) returns jsonb
language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce(jsonb_agg(x), '[]'::jsonb) from (
    select s.id, s.robo, coalesce(a.nome_visivel, s.robo) nome, left(coalesce(a.papel, ''), 160) papel, r.titulo,
           left(case when length(r.transcricao) > 1500 then r.transcricao else r.transcricao_resumida end, 24000) texto
      from robo_estudos s join agentes_estado a on a.agente = s.robo join radar_videos r using (youtube_id)
     where s.aprendeu is null and s.fechado_em is null and s.tentativas < 3 and a.fase = 'contratado'
     order by s.tentativas, s.id limit least(greatest(coalesce(p_n, 4), 1), 8)) x
$$;

-- Guarda a lição só se a frase citada existir no vídeo. Conta sempre a tentativa.
create or replace function public.robo_estudo_guardar(p_id bigint, p_aprendeu text, p_antes text, p_depois text, p_frase text) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare v_txt text; v_f text := regexp_replace(lower(btrim(coalesce(p_frase, ''))), '\s+', ' ', 'g'); v_ok boolean;
begin
  select regexp_replace(lower(coalesce(r.transcricao, '') || ' ' || coalesce(r.transcricao_resumida, '')), '\s+', ' ', 'g') into v_txt
    from robo_estudos s join radar_videos r using (youtube_id) where s.id = p_id and s.aprendeu is null and s.fechado_em is null for update of s;
  if not found then return jsonb_build_object('ok', false, 'erro', 'nao existe ou ja feito'); end if;
  v_ok := length(v_f) >= 12 and length(btrim(coalesce(p_aprendeu, ''))) >= 20 and position(v_f in v_txt) > 0;
  update robo_estudos set tentativas = tentativas + 1, despacho_id = null,
         aprendeu = case when v_ok then left(btrim(p_aprendeu), 500) end, teste_antes = case when v_ok then left(p_antes, 300) end,
         teste_depois = case when v_ok then left(p_depois, 300) end, frase = case when v_ok then left(p_frase, 300) end
   where id = p_id;
  return jsonb_build_object('ok', v_ok, 'erro', case when not v_ok then 'a frase nao esta no video' end);
end $$;

create or replace function public.robo_estudos_tick() returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare v_h time := (now() at time zone 'Europe/Lisbon')::time; v_dia date := (now() at time zone 'Europe/Lisbon')::date; v_abertos int := 0; v_falta int; v_req bigint;
begin
  if v_h between '11:20' and '14:30' or v_h between '18:20' and '22:30' then return jsonb_build_object('ok', true, 'pausa', 'horas dos pedidos'); end if;
  if v_h >= '05:00' and not exists (select 1 from robo_estudos where dia_lisboa = v_dia) then v_abertos := robo_estudos_abrir(40); end if;
  select count(*) into v_falta from robo_estudos s join agentes_estado a on a.agente = s.robo
   where s.aprendeu is null and s.fechado_em is null and s.tentativas < 3 and a.fase = 'contratado';
  if v_falta > 0 then
    select net.http_post(url := (select decrypted_secret from vault.decrypted_secrets where name = 'project_url') || '/functions/v1/estudos-agentes',
      headers := jsonb_build_object('Content-Type', 'application/json', 'Authorization', 'Bearer ' || (select decrypted_secret from vault.decrypted_secrets where name = 'service_role_key')),
      body := '{"n":4}'::jsonb, timeout_milliseconds := 100000) into v_req;
  end if;
  return jsonb_build_object('ok', true, 'abertos', v_abertos, 'falta', v_falta, 'pedido', v_req);
end $$;
revoke all on function public.robo_estudos_abrir(integer), public.robo_estudos_proximos(integer), public.robo_estudo_guardar(bigint, text, text, text, text), public.robo_estudos_tick() from public, anon, authenticated;
grant execute on function public.robo_estudos_proximos(integer), public.robo_estudo_guardar(bigint, text, text, text, text) to service_role;
update public.robo_estudos set despacho_id = null where aprendeu is null;