-- Aplicada em produção a 2026-12-06; ficheiro recuperado de supabase_migrations.schema_migrations pela missão fecho-tudo-2026-12-07
-- nota-90 B10 Página inicial viva, parte 2 de 2 (ronda-2h 06/12): funções e cron (o cron não faz nada com a chave-mestra desligada).
create or replace function public._inicio_vivo_ligado(p_chave text)
returns boolean
language sql
stable
security definer
set search_path to 'public'
as $fn$
  select coalesce(
    (select lower(btrim(coalesce(s.value #>> '{}', ''))) = 'true'
       from public.platform_settings s where s.key = p_chave),
    false)
$fn$;

revoke all on function public._inicio_vivo_ligado(text) from public, anon, authenticated;
grant execute on function public._inicio_vivo_ligado(text) to service_role;

create or replace function public._inicio_vivo_numero(p_chave text, p_recurso numeric)
returns numeric
language sql
stable
security definer
set search_path to 'public'
as $fn$
  select coalesce(
    (select case when btrim(coalesce(s.value #>> '{}', '')) ~ '^-?[0-9]{1,3}(\.[0-9]+)?$'
                 then btrim(s.value #>> '{}')::numeric end
       from public.platform_settings s where s.key = p_chave),
    p_recurso)
$fn$;

revoke all on function public._inicio_vivo_numero(text, numeric) from public, anon, authenticated;
grant execute on function public._inicio_vivo_numero(text, numeric) to service_role;

create or replace function public.inicio_vivo_estado()
returns jsonb
language plpgsql
stable
security definer
set search_path to 'public'
as $fn$
declare
  v_hoje    date := (now() at time zone 'Europe/Lisbon')::date;
  v_tempo   jsonb;
  v_eventos jsonb := '[]'::jsonb;
begin
  if not public._inicio_vivo_ligado('feature_inicio_vivo') then
    return jsonb_build_object('ok', true, 'ligado', false, 'tempo', null, 'eventos', '[]'::jsonb);
  end if;

  if public._inicio_vivo_ligado('inicio_vivo_tempo') then
    select jsonb_build_object('temperatura', t.temperatura, 'chuva', t.chuva, 'lido_em', t.lido_em)
      into v_tempo
      from public.inicio_vivo_tempo t
     where t.id = 1 and t.lido_em > now() - interval '3 hours';
  end if;

  if public._inicio_vivo_ligado('inicio_vivo_eventos') then
    select coalesce(jsonb_agg(jsonb_build_object(
             'id', x.id, 'tipo', x.tipo, 'titulo', x.titulo, 'subtitulo', x.subtitulo,
             'titulo_en', x.titulo_en, 'subtitulo_en', x.subtitulo_en,
             'tipo_destino', x.tipo_destino, 'destino', x.destino) order by x.ordem, x.criado_em), '[]'::jsonb)
      into v_eventos
      from (select y.*
              from (select e.*,
                           case e.tipo when 'feriado_municipal' then 1
                                       when 'feriado_nacional' then 2 else 3 end as ordem
                      from public.inicio_vivo_eventos e
                     where e.dia = v_hoje and e.ativo) y
             order by y.ordem, y.criado_em
             limit 3) x;
  end if;

  return jsonb_build_object(
    'ok', true,
    'ligado', true,
    'hoje', v_hoje,
    'tempo', v_tempo,
    'frio_ate', public._inicio_vivo_numero('inicio_vivo_frio_ate_graus', 10),
    'calor_desde', public._inicio_vivo_numero('inicio_vivo_calor_desde_graus', 25),
    'eventos', v_eventos);
end;
$fn$;

comment on function public.inicio_vivo_estado() is
  'Página inicial viva (nota-90 B10): tempo na Guarda e eventos de hoje. Aberta a anon de propósito: a página inicial vê-se antes do login e isto é só informação pública.';

revoke all on function public.inicio_vivo_estado() from public, anon;
grant execute on function public.inicio_vivo_estado() to anon, authenticated, service_role;

create or replace function public.inicio_vivo_para_ti(p_limit integer default 6)
returns jsonb
language plpgsql
stable
security definer
set search_path to 'public'
as $fn$
declare
  v_uid    uuid := auth.uid();
  v_lim    integer := greatest(1, least(coalesce(p_limit, 6), 12));
  v_pratos jsonb;
  v_lojas  jsonb;
begin
  if v_uid is null then
    return jsonb_build_object('ok', false, 'reason', 'sem_sessao');
  end if;
  if not (public._inicio_vivo_ligado('feature_inicio_vivo')
          and public._inicio_vivo_ligado('inicio_vivo_para_ti')) then
    return jsonb_build_object('ok', true, 'pratos', '[]'::jsonb, 'lojas', '[]'::jsonb);
  end if;

  with meus as (
    select o.id, o.restaurant_id, o.items, o.created_at
      from public.orders o
     where o.user_id = v_uid
       and o.status in ('delivered', 'completed')
       and o.created_at > now() - interval '180 days'
       and o.restaurant_id is not null
  ), lojas_ok as (
    select r.id, r.category, r.cuisine_type, r.avg_rating
      from public.restaurants r
     where r.approval_status = 'approved'
       and coalesce(r.is_online, true)
       and coalesce(r.is_active_admin, true)
       and coalesce(r.coming_soon, false) = false
       and not (r.id = any (public.lojas_escondidas_para_mim()))
  ), linhas as (
    select m.id as order_id, m.restaurant_id, m.created_at, e.item ->> 'productId' as product_id
      from meus m
     cross join lateral jsonb_array_elements(
             case when jsonb_typeof(m.items) = 'array' then m.items else '[]'::jsonb end) as e(item)
  ), pratos as (
    select p.id as product_id, p.restaurant_id, p.name as nome,
           count(distinct l.order_id) as vezes, max(l.created_at) as ultimo
      from linhas l
      join public.products p on p.id = l.product_id and p.restaurant_id = l.restaurant_id
      join lojas_ok r on r.id = p.restaurant_id
     where coalesce(p.is_available, true)
     group by p.id, p.restaurant_id, p.name
     order by count(distinct l.order_id) desc, max(l.created_at) desc
     limit v_lim
  ), habituais as (
    select m.restaurant_id as id, count(*) as vezes, max(m.created_at) as ultimo
      from meus m
      join lojas_ok r on r.id = m.restaurant_id
     group by m.restaurant_id
  ), gosto as (
    select r.category, lower(btrim(split_part(coalesce(r.cuisine_type, ''), '·', 1))) as cozinha
      from habituais h
      join lojas_ok r on r.id = h.id
     order by h.vezes desc, h.ultimo desc
     limit 1
  ), parecidas as (
    select r.id, r.avg_rating
      from lojas_ok r
     cross join gosto g
     where r.category = g.category
       and g.cozinha <> ''
       and position(g.cozinha in lower(coalesce(r.cuisine_type, ''))) > 0
       and not exists (select 1 from habituais h where h.id = r.id)
     order by r.avg_rating desc nulls last, r.id
     limit 3
  ), lojas as (
    (select h.id, h.vezes, 'habitual'::text as motivo, 0 as grupo, h.vezes::numeric as peso, h.ultimo
       from habituais h
      order by h.vezes desc, h.ultimo desc
      limit v_lim)
    union all
    (select q.id, 0::bigint, 'parecida'::text, 1, coalesce(q.avg_rating, 0)::numeric, null::timestamptz
       from parecidas q)
  )
  select
    (select coalesce(jsonb_agg(jsonb_build_object(
              'product_id', pr.product_id, 'restaurant_id', pr.restaurant_id,
              'nome', pr.nome, 'vezes', pr.vezes) order by pr.vezes desc, pr.ultimo desc), '[]'::jsonb)
       from pratos pr),
    (select coalesce(jsonb_agg(jsonb_build_object(
              'id', lj.id, 'vezes', lj.vezes, 'motivo', lj.motivo)
              order by lj.grupo, lj.peso desc, lj.ultimo desc nulls last, lj.id), '[]'::jsonb)
       from lojas lj)
    into v_pratos, v_lojas;

  return jsonb_build_object('ok', true, 'pratos', v_pratos, 'lojas', v_lojas);
end;
$fn$;

comment on function public.inicio_vivo_para_ti(integer) is
  'Página inicial viva (nota-90 B10): pratos e lojas pelos pedidos entregues da PRÓPRIA pessoa (auth.uid()). Nunca devolve dados de outra pessoa.';

revoke all on function public.inicio_vivo_para_ti(integer) from public, anon;
grant execute on function public.inicio_vivo_para_ti(integer) to authenticated, service_role;

create or replace function public.inicio_vivo_tempo_pedir()
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $fn$
declare
  v_url text;
  v_key text;
  v_req bigint;
begin
  if not (session_user = 'postgres' or public.is_admin()) then
    raise exception 'so_servidor_ou_admin' using errcode = '42501';
  end if;
  if not (public._inicio_vivo_ligado('feature_inicio_vivo')
          and public._inicio_vivo_ligado('inicio_vivo_tempo')) then
    return jsonb_build_object('ok', true, 'pedido', false, 'motivo', 'desligado');
  end if;

  select decrypted_secret into v_url from vault.decrypted_secrets where name = 'project_url' limit 1;
  select decrypted_secret into v_key from vault.decrypted_secrets where name = 'service_role_key' limit 1;
  if v_url is null or v_key is null then
    return jsonb_build_object('ok', false, 'erro', 'segredos_em_falta');
  end if;

  select net.http_post(
    url := v_url || '/functions/v1/tempo-guarda',
    headers := jsonb_build_object('Authorization', 'Bearer ' || v_key, 'Content-Type', 'application/json'),
    body := '{}'::jsonb,
    timeout_milliseconds := 20000
  ) into v_req;

  return jsonb_build_object('ok', true, 'pedido', true, 'pedido_http', v_req);
end;
$fn$;

revoke all on function public.inicio_vivo_tempo_pedir() from public, anon;
grant execute on function public.inicio_vivo_tempo_pedir() to authenticated, service_role;

create or replace function public.admin_inicio_vivo_resumo()
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $fn$
declare
  v_hoje    date := (now() at time zone 'Europe/Lisbon')::date;
  v_tempo   jsonb;
  v_eventos jsonb;
begin
  perform 1 from public._admin_op_guard();

  select jsonb_build_object(
           'temperatura', t.temperatura, 'chuva', t.chuva, 'codigo', t.codigo, 'fonte', t.fonte,
           'lido_em', t.lido_em, 'fresco', t.lido_em > now() - interval '3 hours')
    into v_tempo
    from public.inicio_vivo_tempo t
   where t.id = 1;

  select coalesce(jsonb_agg(jsonb_build_object(
           'id', e.id, 'dia', e.dia, 'tipo', e.tipo, 'titulo', e.titulo, 'subtitulo', e.subtitulo,
           'titulo_en', e.titulo_en, 'subtitulo_en', e.subtitulo_en,
           'tipo_destino', e.tipo_destino, 'destino', e.destino, 'ativo', e.ativo)
           order by e.dia, e.criado_em), '[]'::jsonb)
    into v_eventos
    from public.inicio_vivo_eventos e
   where e.dia >= v_hoje - 7;

  return jsonb_build_object(
    'ok', true,
    'hoje', v_hoje,
    'interruptores', jsonb_build_object(
      'feature_inicio_vivo', public._inicio_vivo_ligado('feature_inicio_vivo'),
      'inicio_vivo_tempo', public._inicio_vivo_ligado('inicio_vivo_tempo'),
      'inicio_vivo_eventos', public._inicio_vivo_ligado('inicio_vivo_eventos'),
      'inicio_vivo_para_ti', public._inicio_vivo_ligado('inicio_vivo_para_ti')),
    'frio_ate', public._inicio_vivo_numero('inicio_vivo_frio_ate_graus', 10),
    'calor_desde', public._inicio_vivo_numero('inicio_vivo_calor_desde_graus', 25),
    'tempo', v_tempo,
    'eventos', v_eventos);
end;
$fn$;

revoke all on function public.admin_inicio_vivo_resumo() from public, anon;
grant execute on function public.admin_inicio_vivo_resumo() to authenticated, service_role;

create or replace function public.admin_inicio_vivo_configurar(p_chave text, p_valor jsonb)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $fn$
declare
  v_admin record;
  v_num   numeric;
  v_frio  numeric;
  v_calor numeric;
begin
  select g.admin_id, g.admin_email into v_admin from public._admin_op_guard() g;

  if p_chave in ('feature_inicio_vivo', 'inicio_vivo_tempo', 'inicio_vivo_eventos', 'inicio_vivo_para_ti') then
    if p_valor is null or jsonb_typeof(p_valor) <> 'boolean' then
      raise exception 'valor_invalido: esta definição só aceita ligado ou desligado';
    end if;
  elsif p_chave in ('inicio_vivo_frio_ate_graus', 'inicio_vivo_calor_desde_graus') then
    if p_valor is null or jsonb_typeof(p_valor) <> 'number' then
      raise exception 'valor_invalido: escreva os graus em número';
    end if;
    v_num := (p_valor #>> '{}')::numeric;
    if v_num < -20 or v_num > 45 then
      raise exception 'valor_invalido: os graus têm de ficar entre -20 e 45';
    end if;
    v_frio  := case when p_chave = 'inicio_vivo_frio_ate_graus' then v_num
                    else public._inicio_vivo_numero('inicio_vivo_frio_ate_graus', 10) end;
    v_calor := case when p_chave = 'inicio_vivo_calor_desde_graus' then v_num
                    else public._inicio_vivo_numero('inicio_vivo_calor_desde_graus', 25) end;
    if v_frio >= v_calor then
      raise exception 'valor_invalido: o frio (até % °C) tem de ficar abaixo do calor (a partir de % °C)', v_frio, v_calor;
    end if;
  else
    raise exception 'chave_desconhecida: %', coalesce(p_chave, 'NULL');
  end if;

  update public.platform_settings
     set value = p_valor, updated_at = now(), updated_by = auth.uid()
   where key = p_chave;
  if not found then
    raise exception 'definicao_em_falta: % não existe em platform_settings', p_chave;
  end if;

  insert into public.admin_audit_log (admin_id, admin_email, action, entity_type, entity_id_text, details)
  values (v_admin.admin_id, v_admin.admin_email, 'inicio_vivo_configurar', 'platform_setting',
          p_chave, jsonb_build_object('valor', p_valor));

  return public.admin_inicio_vivo_resumo();
end;
$fn$;

revoke all on function public.admin_inicio_vivo_configurar(text, jsonb) from public, anon;
grant execute on function public.admin_inicio_vivo_configurar(text, jsonb) to authenticated, service_role;

create or replace function public.admin_inicio_vivo_evento_guardar(
  p_id           uuid,
  p_dia          date,
  p_tipo         text,
  p_titulo       text,
  p_subtitulo    text,
  p_tipo_destino text,
  p_destino      text,
  p_ativo        boolean,
  p_titulo_en    text default null,
  p_subtitulo_en text default null)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $fn$
declare
  v_admin   record;
  v_titulo  text := btrim(coalesce(p_titulo, ''));
  v_destino text := btrim(coalesce(p_destino, ''));
  v_id      uuid;
begin
  select g.admin_id, g.admin_email into v_admin from public._admin_op_guard() g;

  if p_dia is null then
    raise exception 'dia_em_falta: escolha o dia do evento';
  end if;
  if p_tipo is null or p_tipo not in ('feriado_nacional', 'feriado_municipal', 'outro') then
    raise exception 'tipo_invalido: use feriado_nacional, feriado_municipal ou outro';
  end if;
  if char_length(v_titulo) < 1 or char_length(v_titulo) > 60 then
    raise exception 'titulo_invalido: o título tem de ter entre 1 e 60 letras';
  end if;
  if char_length(coalesce(p_subtitulo, '')) > 90 or char_length(coalesce(p_subtitulo_en, '')) > 90 then
    raise exception 'subtitulo_invalido: a segunda linha tem no máximo 90 letras';
  end if;
  if char_length(coalesce(p_titulo_en, '')) > 60 then
    raise exception 'titulo_invalido: o título em inglês tem no máximo 60 letras';
  end if;

  if p_tipo_destino = 'categoria' then
    v_destino := lower(v_destino);
    if v_destino not in ('restaurantes', 'supermercados', 'farmacia', 'lojas', 'festas',
                         'sobremesas', 'servicos', 'limpeza', 'casa') then
      raise exception 'destino_invalido: categoria desconhecida (use restaurantes, supermercados, farmacia, lojas, festas, sobremesas, servicos, limpeza ou casa)';
    end if;
  elsif p_tipo_destino = 'loja' then
    if not exists (select 1 from public.restaurants r where r.id = v_destino) then
      raise exception 'destino_invalido: não existe loja com esse código';
    end if;
  elsif p_tipo_destino = 'produto' then
    if not exists (select 1 from public.products p where p.id = v_destino) then
      raise exception 'destino_invalido: não existe produto com esse código';
    end if;
  elsif p_tipo_destino = 'cozinha' then
    if char_length(v_destino) < 2 then
      raise exception 'destino_invalido: escreva o tipo de comida (ex.: pizza)';
    end if;
  elsif p_tipo_destino = 'pesquisa' then
    if char_length(v_destino) < 3 then
      raise exception 'destino_invalido: a pesquisa precisa de pelo menos 3 letras';
    end if;
  else
    raise exception 'destino_invalido: o destino tem de ser loja, categoria, cozinha, produto ou pesquisa';
  end if;

  if p_id is null then
    insert into public.inicio_vivo_eventos
      (dia, tipo, titulo, subtitulo, titulo_en, subtitulo_en, tipo_destino, destino, ativo, atualizado_por)
    values
      (p_dia, p_tipo, v_titulo, nullif(btrim(coalesce(p_subtitulo, '')), ''),
       nullif(btrim(coalesce(p_titulo_en, '')), ''), nullif(btrim(coalesce(p_subtitulo_en, '')), ''),
       p_tipo_destino, v_destino, coalesce(p_ativo, true), auth.uid())
    returning id into v_id;
  else
    update public.inicio_vivo_eventos
       set dia = p_dia, tipo = p_tipo, titulo = v_titulo,
           subtitulo = nullif(btrim(coalesce(p_subtitulo, '')), ''),
           titulo_en = nullif(btrim(coalesce(p_titulo_en, '')), ''),
           subtitulo_en = nullif(btrim(coalesce(p_subtitulo_en, '')), ''),
           tipo_destino = p_tipo_destino, destino = v_destino,
           ativo = coalesce(p_ativo, true),
           atualizado_em = now(), atualizado_por = auth.uid()
     where id = p_id
    returning id into v_id;
    if v_id is null then
      raise exception 'evento_inexistente: esse evento já não existe';
    end if;
  end if;

  insert into public.admin_audit_log (admin_id, admin_email, action, entity_type, entity_id, details)
  values (v_admin.admin_id, v_admin.admin_email,
          case when p_id is null then 'inicio_vivo_evento_criar' else 'inicio_vivo_evento_mudar' end,
          'inicio_vivo_evento', v_id,
          jsonb_build_object('dia', p_dia, 'tipo', p_tipo, 'titulo', v_titulo,
                             'tipo_destino', p_tipo_destino, 'destino', v_destino,
                             'ativo', coalesce(p_ativo, true)));

  return public.admin_inicio_vivo_resumo();
exception
  when unique_violation then
    raise exception 'evento_repetido: já existe um evento com esse título nesse dia';
end;
$fn$;

revoke all on function public.admin_inicio_vivo_evento_guardar(uuid, date, text, text, text, text, text, boolean, text, text) from public, anon;
grant execute on function public.admin_inicio_vivo_evento_guardar(uuid, date, text, text, text, text, text, boolean, text, text) to authenticated, service_role;

select cron.schedule('inicio-vivo-tempo-guarda', '7,37 * * * *',
                     'select public.inicio_vivo_tempo_pedir();');
