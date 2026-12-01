-- Robô Glovo dos restaurantes — missão robo-glovo-mcdonalds-2026-12-01.
-- Mantém o catálogo do McDonald's da Guarda igual ao do Glovo, só com produtos que existem no balcão.
-- O trabalho é da Edge robo-glovo-restaurantes; aqui ficam a configuração por loja (serve mais tarde
-- para Burger King e KFC), a lista "por confirmar", a lista oficial do balcão, a agenda semanal
-- (segunda 06:30 de Lisboa) e as funções do painel (PT-BR: Parceiros › Robô Glovo — Restaurantes).
--
-- O robô das farmácias NÃO muda: as corridas dos restaurantes ficam em robo_glovo_corridas com o estado
-- 'em_curso' enquanto correm (a Edge e o tick das farmácias só procuram 'a_correr'), e o painel das
-- farmácias passa a mostrar só as lojas dele (era o que mostrava até hoje).

-- 1) estado novo nas corridas (só para os restaurantes)
alter table public.robo_glovo_corridas drop constraint if exists robo_glovo_corridas_estado_check;
alter table public.robo_glovo_corridas add constraint robo_glovo_corridas_estado_check
  check (estado in ('a_correr', 'em_curso', 'ok', 'abortada', 'erro'));

-- 2) configuração por loja
create table if not exists public.robo_glovo_rest_config (
  loja text primary key,
  nome text not null,
  ligado boolean not null default true,
  glovo_store_id text not null,
  glovo_address_id text not null,
  glovo_slug text not null,
  glovo_cidade text not null default 'GRD',
  glovo_lat text not null default '40.5373',
  glovo_lng text not null default '-7.2674',
  site_base text,
  site_paginas text[] not null default '{}',
  site_campanhas boolean not null default true,
  site_excluir text[] not null default '{}',
  divisor numeric not null check (divisor > 0),
  so_sobe boolean not null default true,
  salto_max numeric not null default 0.5,
  prefixo_id text not null,
  pasta_fotos text not null,
  mapa_seccoes jsonb not null,
  seccoes_meta text[] not null default '{}',
  seccoes_excluir text[] not null default '{}',
  agenda_dia int not null default 1 check (agenda_dia between 0 and 6), -- 1 = segunda
  agenda_hora int not null default 6 check (agenda_hora between 0 and 23),
  atualizado_em timestamptz not null default now(),
  atualizado_por uuid
);

insert into public.robo_glovo_rest_config (
  loja, nome, glovo_store_id, glovo_address_id, glovo_slug, site_base, site_paginas, site_excluir,
  divisor, so_sobe, prefixo_id, pasta_fotos, mapa_seccoes, seccoes_meta, seccoes_excluir)
values (
  'mcdonalds-guarda', 'McDonald''s', '215649', '346436', 'mcdonalds-grd', 'https://www.mcdonalds.pt',
  array['/produtos/mcmenu', '/produtos/sobremesas', '/produtos/saladas', '/produtos/sopas', '/produtos/bebidas',
        '/produtos/europoupanca', '/produtos/happy-meal', '/produtos/sharebox-chicken'],
  array['/restaurantes', '/app-mcdonalds', '/recrutamento', '/mcdrive', '/produtos', '/em-familia',
        '/responsabilidade-social', '/franchising', '/contactos', '/gabinete-de-imprensa', '/politica-de-cookies',
        '/politica-de-privacidade', '/politica-de-whistleblowing', '/termos-e-condicoes',
        '/declaracao-de-acessibilidade', '/sobre-a-mcdonalds-portugal',
        '/aniversario-35-anos'], -- história da marca, cita produtos antigos/regionais (McBifana, Sundae Ananás)
  1.15, true, 'mcd-', 'mcdonalds-guarda',
  jsonb_build_object(
    'Sanduíches e McMenu', 'Sanduíches e McMenus',
    'Sanduiche individual', 'Sanduíches e McMenus',
    'Items Individuais', 'Sanduíches e McMenus',
    'Happy Meal', 'Happy Meal',
    'Sobremesas', 'Sobremesas',
    'Saladas, Veggies & outros mais', 'Saladas, Veggies & outros mais',
    'Europoupança', 'Europoupança',
    'Acompanhamentos e molhos', 'Acompanhamentos e Molhos',
    'Bebidas', 'Bebidas'),
  array['Promoções', 'Mais vendidos', 'Novidades'],
  array['Saco de Transporte'])
on conflict (loja) do nothing;

-- 3) produtos novos do Glovo que não entraram sozinhos (sem prova no balcão, secção desconhecida…)
create table if not exists public.robo_glovo_por_confirmar (
  id bigserial primary key,
  loja text not null,
  chave text not null,
  nome text not null,
  glovo_ids text[] not null default '{}',
  preco_glovo numeric,
  preco_bora numeric,
  seccao text,
  categoria text,
  img text,
  motivo text not null,
  estado text not null default 'pendente'
    check (estado in ('pendente', 'aprovado', 'ignorado', 'inserido', 'falhou', 'ja_existe')),
  criado_em timestamptz not null default now(),
  visto_em timestamptz not null default now(),
  decidido_por uuid,
  decidido_em timestamptz,
  product_id text,
  nota text,
  unique (loja, chave)
);
create index if not exists robo_glovo_por_confirmar_estado_idx on public.robo_glovo_por_confirmar (loja, estado);

-- 4) nomes oficiais do balcão (site da marca). O site recusa o servidor (403): a lista guarda a última
--    leitura boa e o robô usa-a quando o site não responde.
create table if not exists public.robo_glovo_balcao (
  loja text not null,
  titulo text not null,
  pagina text not null,
  fonte text not null default 'site',
  visto_em timestamptz not null default now(),
  primary key (loja, titulo)
);

alter table public.robo_glovo_rest_config enable row level security;
alter table public.robo_glovo_por_confirmar enable row level security;
alter table public.robo_glovo_balcao enable row level security;
revoke all on public.robo_glovo_rest_config, public.robo_glovo_por_confirmar, public.robo_glovo_balcao
  from public, anon, authenticated;
grant select, insert, update, delete on public.robo_glovo_rest_config, public.robo_glovo_por_confirmar,
  public.robo_glovo_balcao to service_role;
grant usage, select on sequence public.robo_glovo_por_confirmar_id_seq to service_role;

-- 5) chamar a Edge (sem esperar a resposta). Usa o _order_edit_http que já existe (chama uma Edge
--    pelo nome com a chave do servidor); a Edge responde logo e trabalha em segundo plano.
create or replace function public._robo_glovo_rest_chamar(p_corpo jsonb default '{}'::jsonb)
returns void language plpgsql security definer set search_path = public as $$
begin
  perform public._order_edit_http('robo-glovo-restaurantes', coalesce(p_corpo, '{}'::jsonb));
end $$;
revoke all on function public._robo_glovo_rest_chamar(jsonb) from public, anon, authenticated;

-- começa uma corrida numa loja (se não houver já uma a correr)
create or replace function public.robo_glovo_rest_iniciar(p_loja text, p_origem text default 'agendado', p_por uuid default null)
returns bigint language plpgsql security definer set search_path = public as $$
declare v_id bigint;
begin
  if not exists (select 1 from public.robo_glovo_rest_config where loja = p_loja and ligado) then return null; end if;
  if exists (select 1 from public.robo_glovo_corridas where loja = p_loja and estado = 'em_curso') then return null; end if;
  insert into public.robo_glovo_corridas (loja, origem, pedido_por, estado)
  values (p_loja, p_origem, p_por, 'em_curso') returning id into v_id;
  perform public._robo_glovo_rest_chamar(jsonb_build_object('corrida_id', v_id));
  return v_id;
end $$;
revoke all on function public.robo_glovo_rest_iniciar(text, text, uuid) from public, anon, authenticated;

-- agenda: o pg_cron corre em UTC; a função só arranca no dia e hora de Lisboa da configuração
create or replace function public._cron_robo_glovo_rest_agendado()
returns void language plpgsql security definer set search_path = public as $$
declare v record; v_agora timestamp := now() at time zone 'Europe/Lisbon';
begin
  for v in select loja from public.robo_glovo_rest_config
            where ligado and agenda_dia = extract(dow from v_agora)::int and agenda_hora = extract(hour from v_agora)::int loop
    perform public.robo_glovo_rest_iniciar(v.loja, 'agendado', null);
  end loop;
end $$;
revoke all on function public._cron_robo_glovo_rest_agendado() from public, anon, authenticated;

-- de minuto a minuto, só quando há corrida dos restaurantes a meio: continua-a; fecha as paradas há 90 min
create or replace function public._cron_robo_glovo_rest_tick()
returns void language plpgsql security definer set search_path = public as $$
declare v_paradas int; v record;
begin
  if not exists (select 1 from public.robo_glovo_corridas where estado = 'em_curso') then return; end if;
  update public.robo_glovo_corridas
     set estado = 'erro', erro = 'parada há mais de 90 minutos', terminada_em = now(), lock_ate = null
   where estado = 'em_curso' and iniciada_em < now() - interval '90 minutes';
  get diagnostics v_paradas = row_count;
  if v_paradas > 0 then
    perform public._telegram_admin('⚠️ Robô Glovo dos restaurantes: ' || v_paradas || ' corrida(s) paradas há mais de 90 minutos. Ver no painel (Parceiros › Robô Glovo — Restaurantes).');
  end if;
  for v in select id from public.robo_glovo_corridas
            where estado = 'em_curso' and (lock_ate is null or lock_ate < now()) order by id loop
    perform public._robo_glovo_rest_chamar(jsonb_build_object('corrida_id', v.id));
  end loop;
end $$;
revoke all on function public._cron_robo_glovo_rest_tick() from public, anon, authenticated;

-- 6) painel (só admin)
create or replace function public.admin_robo_glovo_rest_estado(p_loja text default null, p_limite int default 20)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v jsonb;
begin
  if not public.is_admin() then raise exception 'Somente admin.' using errcode = '42501'; end if;
  select jsonb_build_object(
    'lojas', coalesce((select jsonb_agg(jsonb_build_object(
        'loja', c.loja, 'nome', c.nome, 'ligado', c.ligado, 'glovo_slug', c.glovo_slug, 'site_base', c.site_base,
        'divisor', c.divisor, 'so_sobe', c.so_sobe, 'agenda_dia', c.agenda_dia, 'agenda_hora', c.agenda_hora,
        'atualizado_em', c.atualizado_em,
        'categorias', (select jsonb_agg(distinct x.value) from jsonb_each_text(c.mapa_seccoes) x),
        'balcao_nomes', (select count(*) from public.robo_glovo_balcao b where b.loja = c.loja),
        'balcao_visto_em', (select max(visto_em) from public.robo_glovo_balcao b where b.loja = c.loja))
        order by c.nome) from public.robo_glovo_rest_config c where p_loja is null or c.loja = p_loja), '[]'::jsonb),
    'corridas', coalesce((
      select jsonb_agg(to_jsonb(x) order by x.id desc) from (
        select r.id, r.loja, r.origem, r.estado, r.iniciada_em, r.terminada_em, r.lidos, r.conhecidos, r.cobertura,
               r.pedidos_glovo, r.falhas, r.mudou_preco, r.esgotou, r.voltou, r.novos, r.mao, r.suspeitos, r.exemplos, r.erro,
               r.progresso->>'fase' as fase
          from public.robo_glovo_corridas r
         where r.loja in (select loja from public.robo_glovo_rest_config where p_loja is null or loja = p_loja)
         order by r.id desc limit greatest(1, least(p_limite, 100))) x), '[]'::jsonb),
    'por_confirmar', coalesce((
      select jsonb_agg(to_jsonb(y) order by y.visto_em desc) from (
        select id, loja, nome, preco_glovo, preco_bora, seccao, categoria, img, motivo, estado, criado_em, visto_em, nota
          from public.robo_glovo_por_confirmar
         where (p_loja is null or loja = p_loja) and estado in ('pendente', 'aprovado', 'falhou')
         order by visto_em desc limit 100) y), '[]'::jsonb))
  into v;
  return v;
end $$;
revoke all on function public.admin_robo_glovo_rest_estado(text, int) from public, anon;
grant execute on function public.admin_robo_glovo_rest_estado(text, int) to authenticated;

create or replace function public.admin_robo_glovo_rest_ligar(p_loja text, p_ligado boolean)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not public.is_admin() then raise exception 'Somente admin.' using errcode = '42501'; end if;
  update public.robo_glovo_rest_config set ligado = p_ligado, atualizado_em = now(), atualizado_por = auth.uid() where loja = p_loja;
  if not found then raise exception 'Loja sem robô: %', p_loja using errcode = 'P0002'; end if;
  begin
    insert into public.admin_audit_log (admin_id, action, entity_type, entity_id_text, details)
    values (auth.uid(), 'robo_glovo_rest_ligar', 'robo', p_loja, jsonb_build_object('ligado', p_ligado));
  exception when others then raise notice 'admin_audit_log: %', sqlerrm;
  end;
end $$;
revoke all on function public.admin_robo_glovo_rest_ligar(text, boolean) from public, anon;
grant execute on function public.admin_robo_glovo_rest_ligar(text, boolean) to authenticated;

create or replace function public.admin_robo_glovo_rest_agora(p_loja text)
returns bigint language plpgsql security definer set search_path = public as $$
begin
  if not public.is_admin() then raise exception 'Somente admin.' using errcode = '42501'; end if;
  if not exists (select 1 from public.robo_glovo_rest_config where loja = p_loja and ligado) then
    raise exception 'O robô desta loja está desligado. Ligue primeiro.' using errcode = 'P0001';
  end if;
  return public.robo_glovo_rest_iniciar(p_loja, 'manual', auth.uid());
end $$;
revoke all on function public.admin_robo_glovo_rest_agora(text) from public, anon;
grant execute on function public.admin_robo_glovo_rest_agora(text) to authenticated;

-- Aprovar (entra no catálogo com a foto do Glovo copiada) ou Ignorar (o robô não volta a propor)
create or replace function public.admin_robo_glovo_rest_decidir(p_id bigint, p_aprovar boolean, p_categoria text default null)
returns text language plpgsql security definer set search_path = public as $$
declare v public.robo_glovo_por_confirmar; v_cat text; v_cats jsonb;
begin
  if not public.is_admin() then raise exception 'Somente admin.' using errcode = '42501'; end if;
  select * into v from public.robo_glovo_por_confirmar where id = p_id for update;
  if v.id is null then raise exception 'Não encontrado.' using errcode = 'P0002'; end if;
  if v.estado not in ('pendente', 'falhou') then raise exception 'Já foi decidido (%).', v.estado using errcode = 'P0001'; end if;
  if not p_aprovar then
    update public.robo_glovo_por_confirmar set estado = 'ignorado', decidido_por = auth.uid(), decidido_em = now() where id = p_id;
    return 'ignorado';
  end if;
  select mapa_seccoes into v_cats from public.robo_glovo_rest_config where loja = v.loja;
  v_cat := coalesce(nullif(trim(p_categoria), ''), v.categoria);
  if v_cat is null or not exists (select 1 from jsonb_each_text(v_cats) x where x.value = v_cat) then
    raise exception 'Escolha uma categoria da loja.' using errcode = 'P0001';
  end if;
  update public.robo_glovo_por_confirmar
     set estado = 'aprovado', categoria = v_cat, decidido_por = auth.uid(), decidido_em = now(), nota = null
   where id = p_id;
  -- quem aprova confirma que existe no balcão: o nome entra na lista oficial
  insert into public.robo_glovo_balcao (loja, titulo, pagina, fonte)
  values (v.loja, v.nome, 'painel', 'aprovado no painel') on conflict (loja, titulo) do update set visto_em = now();
  begin
    insert into public.admin_audit_log (admin_id, action, entity_type, entity_id_text, details)
    values (auth.uid(), 'robo_glovo_rest_aprovar', 'robo', v.loja, jsonb_build_object('nome', v.nome, 'categoria', v_cat));
  exception when others then raise notice 'admin_audit_log: %', sqlerrm;
  end;
  perform public._robo_glovo_rest_chamar(jsonb_build_object('modo', 'aprovados', 'loja', v.loja));
  return 'aprovado';
end $$;
revoke all on function public.admin_robo_glovo_rest_decidir(bigint, boolean, text) from public, anon;
grant execute on function public.admin_robo_glovo_rest_decidir(bigint, boolean, text) to authenticated;

-- 7) o painel das farmácias mostra só as lojas das farmácias (igual ao que mostrava até hoje)
create or replace function public.admin_robo_glovo_estado(p_limite int default 20)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v jsonb;
begin
  if not public.is_admin() then raise exception 'Somente admin.' using errcode = '42501'; end if;
  select jsonb_build_object(
    'ligado', c.ligado,
    'lojas', c.lojas,
    'atualizado_em', c.atualizado_em,
    'corridas', coalesce((
      select jsonb_agg(to_jsonb(x) order by x.id desc) from (
        select id, loja, origem, estado, iniciada_em, terminada_em, lidos, conhecidos, cobertura,
               pedidos_glovo, falhas, mudou_preco, esgotou, voltou, novos, mao, suspeitos, exemplos, erro,
               case when estado = 'a_correr' then progresso->'i' end as categoria_atual,
               case when estado = 'a_correr' then jsonb_array_length(coalesce(progresso->'fila', '[]'::jsonb)) end as categorias
          from public.robo_glovo_corridas where loja = any(c.lojas)
         order by id desc limit greatest(1, least(p_limite, 100))) x), '[]'::jsonb),
    'ignorados', (select count(*) from public.robo_glovo_estado where ignorar and loja = any(c.lojas)))
  into v from public.robo_glovo_config c where c.id = 1;
  return v;
end $$;
revoke all on function public.admin_robo_glovo_estado(int) from public, anon;
grant execute on function public.admin_robo_glovo_estado(int) to authenticated;

-- 8) agenda: segunda-feira 06:30 de Lisboa (o cron é UTC: corre às 05:30 e 06:30, a função escolhe)
select cron.schedule('robo-glovo-restaurantes-semanal', '30 5,6 * * 1', 'select public._cron_robo_glovo_rest_agendado();');
select cron.schedule('robo-glovo-restaurantes-tick', '* * * * *', 'select public._cron_robo_glovo_rest_tick();');

-- Dados (fora desta migração, gravados a 01/12 por SQL): 246 nomes oficiais em robo_glovo_balcao, lidos
-- no PC de 12 páginas do mcdonalds.pt (o site recusa o servidor com 403; ver docs/TRANCAS.md).
-- Backup antes da primeira corrida: bkp_products_mcd_robo_20261201 (141 produtos).
