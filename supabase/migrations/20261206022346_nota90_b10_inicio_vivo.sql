-- APLICADA em produção a 06/12/2026 pela ronda-2h, por MCP, em partes (versões 20261206022346, 20261206022440).
-- É o SQL do PROPOSTA_20261205_nota90_b10_inicio_vivo.sql (que fica, porque os testes o leem);
-- os 'drop policy if exists' foram omitidos por as tabelas serem novas. Interruptores como no ficheiro.

-- =====================================================================================
-- PROPOSTA (por aplicar) — nota-90-2026-12-05 · B10 Página inicial viva e pessoal
-- =====================================================================================
-- O QUE FAZ
--   1. Cria 6 definições em public.platform_settings (interruptores e limites):
--        feature_inicio_vivo            false  liga a página inicial viva (a chave-mestra; nasce DESLIGADA, liga-se no painel)
--        inicio_vivo_tempo              true   a parte do tempo na Guarda
--        inicio_vivo_eventos            true   a faixa de eventos e feriados
--        inicio_vivo_para_ti            true   o "Para ti"
--        inicio_vivo_frio_ate_graus     10     até quantos graus conta como frio
--        inicio_vivo_calor_desde_graus  25     a partir de quantos graus conta como calor
--   2. Cria a tabela public.inicio_vivo_tempo (UMA linha): o último tempo lido na Guarda.
--      Só a Edge Function tempo-guarda escreve nela (service_role). A app nunca fala com
--      um serviço de meteorologia: lê este valor pela função inicio_vivo_estado.
--   3. Cria a tabela public.inicio_vivo_eventos (feriados e outros dias especiais),
--      editável no painel admin, com os feriados nacionais de 2026 e 2027 e o feriado
--      municipal da Guarda (27 de novembro) já semeados.
--   4. Cria as funções da app:
--        inicio_vivo_estado()            tempo + eventos de hoje. Aberta a anon (ver abaixo).
--        inicio_vivo_para_ti(p_limit)    pratos e lojas pelos pedidos DA PRÓPRIA pessoa
--                                        (auth.uid()); fechada a anon.
--   5. Cria as funções do painel admin (todas com _admin_op_guard):
--        admin_inicio_vivo_resumo()
--        admin_inicio_vivo_configurar(p_chave, p_valor)
--        admin_inicio_vivo_evento_guardar(...)
--   6. Cria inicio_vivo_tempo_pedir() (pede à Edge tempo-guarda uma leitura nova) e o cron
--      'inicio-vivo-tempo-guarda' de 30 em 30 minutos.
--
-- PORQUÊ
--   A página inicial do cliente era igual a qualquer hora e para toda a gente. Passa a mudar
--   com a hora (pequeno-almoço, almoço, lanche, jantar, noite), com o tempo na Guarda (chuva
--   e frio puxam sopas e pratos quentes; calor puxa gelados e bebidas), com os eventos do
--   dia, e a mostrar a cada pessoa os pratos e as lojas dela ("Para ti").
--
-- PORQUE inicio_vivo_estado FICA ABERTA A anon
--   A página inicial vê-se antes do login (visitante). A função só devolve informação
--   pública: a temperatura na Guarda, se chove, e os eventos de hoje (feriados e outros dias especiais).
--   Não lê pedidos, pessoas nem dinheiro.
--
-- ORDEM PARA APLICAR
--   1.º este ficheiro, tal como está (é idempotente: pode correr duas vezes).
--   2.º publicar a Edge Function supabase/functions/tempo-guarda (sem ela não há tempo: a
--       página funciona na mesma, só sem essa parte; o cron recebe 404 e não faz mais nada).
--   Com a app antiga nada muda: só a versão nova lê feature_inicio_vivo.
--
-- NÃO MEXE EM DINHEIRO. Não toca em orders, drivers, carteiras, ledger nem tokens: de
-- public.orders só LÊ (em inicio_vivo_para_ti, os pedidos entregues da própria pessoa).
--
-- -------------------------------------------------------------------------------------
-- COMO SE REVERTE (correr tal como está)
-- -------------------------------------------------------------------------------------
--   (Para só desligar sem reverter: feature_inicio_vivo = false no painel admin,
--    Clientes > Página inicial viva. A página volta a ser exatamente a de antes.)
--
--   select cron.unschedule('inicio-vivo-tempo-guarda');
--   drop function if exists public.admin_inicio_vivo_evento_guardar(uuid, date, text, text, text, text, text, boolean, text, text);
--   drop function if exists public.admin_inicio_vivo_configurar(text, jsonb);
--   drop function if exists public.admin_inicio_vivo_resumo();
--   drop function if exists public.inicio_vivo_tempo_pedir();
--   drop function if exists public.inicio_vivo_para_ti(integer);
--   drop function if exists public.inicio_vivo_estado();
--   drop function if exists public._inicio_vivo_numero(text, numeric);
--   drop function if exists public._inicio_vivo_ligado(text);
--   delete from public.platform_settings
--    where key in ('feature_inicio_vivo', 'inicio_vivo_tempo', 'inicio_vivo_eventos',
--                  'inicio_vivo_para_ti', 'inicio_vivo_frio_ate_graus', 'inicio_vivo_calor_desde_graus');
--   drop table if exists public.inicio_vivo_tempo;
--   -- a tabela de eventos pode ter eventos escritos à mão no painel: antes de a apagar, cópia
--   -- create table public.bkp_inicio_vivo_eventos_AAAAMMDD as table public.inicio_vivo_eventos;
--   -- drop table public.inicio_vivo_eventos;
--
-- PROVA LOCAL (Postgres 16 descartável, nunca produção):
--   bash docs/propostas/nota-90-2026-12-05/b10/correr_prova.sh
--   saída guardada em docs/propostas/nota-90-2026-12-05/b10/saida_prova.txt
-- =====================================================================================


-- 1. Interruptores e limites ------------------------------------------------------------
insert into public.platform_settings (key, value, description, category) values
  ('feature_inicio_vivo', 'false'::jsonb,
   'Página inicial viva: a página inicial do cliente muda com a hora, o tempo na Guarda e os eventos do dia, e cumprimenta pelo nome. Desligado, a página fica como era.',
   'cliente'),
  ('inicio_vivo_tempo', 'true'::jsonb,
   'Página inicial viva: mostrar a sugestão puxada pelo tempo na Guarda (chuva e frio: sopas e pratos quentes; calor: gelados e bebidas).',
   'cliente'),
  ('inicio_vivo_eventos', 'true'::jsonb,
   'Página inicial viva: mostrar a faixa do evento do dia (feriados e outros dias especiais).',
   'cliente'),
  ('inicio_vivo_para_ti', 'true'::jsonb,
   'Página inicial viva: mostrar o "Para ti" (pratos e lojas pelos pedidos da própria pessoa).',
   'cliente'),
  ('inicio_vivo_frio_ate_graus', '10'::jsonb,
   'Página inicial viva: até quantos graus (°C) o tempo na Guarda conta como frio.',
   'cliente'),
  ('inicio_vivo_calor_desde_graus', '25'::jsonb,
   'Página inicial viva: a partir de quantos graus (°C) o tempo na Guarda conta como calor.',
   'cliente')
on conflict (key) do nothing;


-- 2. O tempo na Guarda (uma linha) ------------------------------------------------------
create table if not exists public.inicio_vivo_tempo (
  id          smallint primary key default 1,
  temperatura numeric(4,1) not null,
  chuva       boolean not null,
  codigo      integer,
  fonte       text not null default 'open-meteo',
  lido_em     timestamptz not null default now(),
  constraint inicio_vivo_tempo_uma_linha check (id = 1),
  constraint inicio_vivo_tempo_temperatura_check check (temperatura between -40 and 60)
);

comment on table public.inicio_vivo_tempo is
  'Página inicial viva (nota-90 B10): último tempo lido na Guarda. Uma linha só, escrita pela Edge Function tempo-guarda (service_role). A app lê-a por public.inicio_vivo_estado().';

alter table public.inicio_vivo_tempo enable row level security;

revoke all on table public.inicio_vivo_tempo from public, anon, authenticated;
grant select on table public.inicio_vivo_tempo to authenticated;
grant all on table public.inicio_vivo_tempo to service_role;

drop policy if exists inicio_vivo_tempo_admin_le on public.inicio_vivo_tempo;
create policy inicio_vivo_tempo_admin_le on public.inicio_vivo_tempo
  for select to authenticated
  using ((select public.is_admin()));


-- 3. Os eventos (feriados e outros dias especiais) --------------------------------------
create table if not exists public.inicio_vivo_eventos (
  id             uuid primary key default gen_random_uuid(),
  dia            date not null,
  tipo           text not null default 'outro',
  titulo         text not null,
  subtitulo      text,
  titulo_en      text,
  subtitulo_en   text,
  tipo_destino   text not null default 'categoria',
  destino        text not null default 'restaurantes',
  ativo          boolean not null default true,
  criado_em      timestamptz not null default now(),
  atualizado_em  timestamptz not null default now(),
  atualizado_por uuid,
  constraint inicio_vivo_eventos_dia_titulo_key unique (dia, titulo),
  constraint inicio_vivo_eventos_tipo_check
    check (tipo in ('feriado_nacional', 'feriado_municipal', 'outro')),
  constraint inicio_vivo_eventos_titulo_check
    check (char_length(btrim(titulo)) between 1 and 60),
  constraint inicio_vivo_eventos_subtitulo_check
    check (subtitulo is null or char_length(subtitulo) <= 90),
  constraint inicio_vivo_eventos_titulo_en_check
    check (titulo_en is null or char_length(titulo_en) <= 60),
  constraint inicio_vivo_eventos_subtitulo_en_check
    check (subtitulo_en is null or char_length(subtitulo_en) <= 90),
  -- toda a faixa leva a uma página de venda: não existe evento sem destino
  constraint inicio_vivo_eventos_tipo_destino_check
    check (tipo_destino in ('loja', 'categoria', 'cozinha', 'produto', 'pesquisa')),
  constraint inicio_vivo_eventos_destino_check
    check (char_length(btrim(destino)) >= 2)
);

comment on table public.inicio_vivo_eventos is
  'Página inicial viva (nota-90 B10): eventos do dia (feriados e outros dias especiais) mostrados numa faixa discreta da página inicial. Editada no painel admin por public.admin_inicio_vivo_evento_guardar.';

create index if not exists inicio_vivo_eventos_dia_idx on public.inicio_vivo_eventos (dia);

alter table public.inicio_vivo_eventos enable row level security;

revoke all on table public.inicio_vivo_eventos from public, anon, authenticated;
grant select on table public.inicio_vivo_eventos to authenticated;
grant all on table public.inicio_vivo_eventos to service_role;

drop policy if exists inicio_vivo_eventos_admin_le on public.inicio_vivo_eventos;
create policy inicio_vivo_eventos_admin_le on public.inicio_vivo_eventos
  for select to authenticated
  using ((select public.is_admin()));

-- Sementes: feriados nacionais obrigatórios de 2026 e 2027 e o feriado municipal da Guarda.
-- Móveis: Páscoa 05/04/2026 e 28/03/2027; Sexta-feira Santa dois dias antes; Corpo de Deus
-- 60 dias depois da Páscoa (04/06/2026 e 27/05/2027). Outros dias especiais não se semeiam:
-- escrevem-se no painel (tipo "outro").
insert into public.inicio_vivo_eventos (dia, tipo, titulo, subtitulo, titulo_en, subtitulo_en) values
  ('2026-01-01', 'feriado_nacional', 'Ano Novo', 'Hoje é feriado: pede sem saíres de casa.', 'New Year''s Day', 'It''s a public holiday: order without leaving home.'),
  ('2026-04-03', 'feriado_nacional', 'Sexta-feira Santa', 'Hoje é feriado: pede sem saíres de casa.', 'Good Friday', 'It''s a public holiday: order without leaving home.'),
  ('2026-04-05', 'feriado_nacional', 'Páscoa', 'Hoje é feriado: pede sem saíres de casa.', 'Easter Sunday', 'It''s a public holiday: order without leaving home.'),
  ('2026-04-25', 'feriado_nacional', 'Dia da Liberdade', 'Hoje é feriado: pede sem saíres de casa.', 'Freedom Day', 'It''s a public holiday: order without leaving home.'),
  ('2026-05-01', 'feriado_nacional', 'Dia do Trabalhador', 'Hoje é feriado: pede sem saíres de casa.', 'Labour Day', 'It''s a public holiday: order without leaving home.'),
  ('2026-06-04', 'feriado_nacional', 'Corpo de Deus', 'Hoje é feriado: pede sem saíres de casa.', 'Corpus Christi', 'It''s a public holiday: order without leaving home.'),
  ('2026-06-10', 'feriado_nacional', 'Dia de Portugal', 'Hoje é feriado: pede sem saíres de casa.', 'Portugal Day', 'It''s a public holiday: order without leaving home.'),
  ('2026-08-15', 'feriado_nacional', 'Assunção de Nossa Senhora', 'Hoje é feriado: pede sem saíres de casa.', 'Assumption Day', 'It''s a public holiday: order without leaving home.'),
  ('2026-10-05', 'feriado_nacional', 'Implantação da República', 'Hoje é feriado: pede sem saíres de casa.', 'Republic Day', 'It''s a public holiday: order without leaving home.'),
  ('2026-11-01', 'feriado_nacional', 'Todos os Santos', 'Hoje é feriado: pede sem saíres de casa.', 'All Saints'' Day', 'It''s a public holiday: order without leaving home.'),
  ('2026-11-27', 'feriado_municipal', 'Feriado municipal da Guarda', 'Hoje é feriado na Guarda: pede sem saíres de casa.', 'Guarda municipal holiday', 'It''s a holiday in Guarda: order without leaving home.'),
  ('2026-12-01', 'feriado_nacional', 'Restauração da Independência', 'Hoje é feriado: pede sem saíres de casa.', 'Restoration of Independence', 'It''s a public holiday: order without leaving home.'),
  ('2026-12-08', 'feriado_nacional', 'Imaculada Conceição', 'Hoje é feriado: pede sem saíres de casa.', 'Immaculate Conception', 'It''s a public holiday: order without leaving home.'),
  ('2026-12-25', 'feriado_nacional', 'Natal', 'Hoje é feriado: pede sem saíres de casa.', 'Christmas Day', 'It''s a public holiday: order without leaving home.'),
  ('2027-01-01', 'feriado_nacional', 'Ano Novo', 'Hoje é feriado: pede sem saíres de casa.', 'New Year''s Day', 'It''s a public holiday: order without leaving home.'),
  ('2027-03-26', 'feriado_nacional', 'Sexta-feira Santa', 'Hoje é feriado: pede sem saíres de casa.', 'Good Friday', 'It''s a public holiday: order without leaving home.'),
  ('2027-03-28', 'feriado_nacional', 'Páscoa', 'Hoje é feriado: pede sem saíres de casa.', 'Easter Sunday', 'It''s a public holiday: order without leaving home.'),
  ('2027-04-25', 'feriado_nacional', 'Dia da Liberdade', 'Hoje é feriado: pede sem saíres de casa.', 'Freedom Day', 'It''s a public holiday: order without leaving home.'),
  ('2027-05-01', 'feriado_nacional', 'Dia do Trabalhador', 'Hoje é feriado: pede sem saíres de casa.', 'Labour Day', 'It''s a public holiday: order without leaving home.'),
  ('2027-05-27', 'feriado_nacional', 'Corpo de Deus', 'Hoje é feriado: pede sem saíres de casa.', 'Corpus Christi', 'It''s a public holiday: order without leaving home.'),
  ('2027-06-10', 'feriado_nacional', 'Dia de Portugal', 'Hoje é feriado: pede sem saíres de casa.', 'Portugal Day', 'It''s a public holiday: order without leaving home.'),
  ('2027-08-15', 'feriado_nacional', 'Assunção de Nossa Senhora', 'Hoje é feriado: pede sem saíres de casa.', 'Assumption Day', 'It''s a public holiday: order without leaving home.'),
  ('2027-10-05', 'feriado_nacional', 'Implantação da República', 'Hoje é feriado: pede sem saíres de casa.', 'Republic Day', 'It''s a public holiday: order without leaving home.'),
  ('2027-11-01', 'feriado_nacional', 'Todos os Santos', 'Hoje é feriado: pede sem saíres de casa.', 'All Saints'' Day', 'It''s a public holiday: order without leaving home.'),
  ('2027-11-27', 'feriado_municipal', 'Feriado municipal da Guarda', 'Hoje é feriado na Guarda: pede sem saíres de casa.', 'Guarda municipal holiday', 'It''s a holiday in Guarda: order without leaving home.'),
  ('2027-12-01', 'feriado_nacional', 'Restauração da Independência', 'Hoje é feriado: pede sem saíres de casa.', 'Restoration of Independence', 'It''s a public holiday: order without leaving home.'),
  ('2027-12-08', 'feriado_nacional', 'Imaculada Conceição', 'Hoje é feriado: pede sem saíres de casa.', 'Immaculate Conception', 'It''s a public holiday: order without leaving home.'),
  ('2027-12-25', 'feriado_nacional', 'Natal', 'Hoje é feriado: pede sem saíres de casa.', 'Christmas Day', 'It''s a public holiday: order without leaving home.')
on conflict (dia, titulo) do nothing;


-- 4. Leitura das definições (só para as funções deste bloco) ------------------------------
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


-- 5. O que a app lê: tempo e eventos de hoje ---------------------------------------------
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

  -- Tempo com mais de 3 horas já não vale: a página segue sem essa parte.
  if public._inicio_vivo_ligado('inicio_vivo_tempo') then
    select jsonb_build_object('temperatura', t.temperatura, 'chuva', t.chuva, 'lido_em', t.lido_em)
      into v_tempo
      from public.inicio_vivo_tempo t
     where t.id = 1 and t.lido_em > now() - interval '3 hours';
  end if;

  -- Os eventos de hoje (dia de Lisboa): o feriado municipal primeiro, depois o nacional, depois os outros.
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
-- Aberta a anon com motivo: a página inicial vê-se antes do login (visitante) e a função
-- só devolve o tempo na Guarda e os eventos do dia.
grant execute on function public.inicio_vivo_estado() to anon, authenticated, service_role;


-- 6. "Para ti": só dados da própria pessoa ----------------------------------------------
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
    -- os pedidos entregues DESTA pessoa nos últimos 180 dias
    select o.id, o.restaurant_id, o.items, o.created_at
      from public.orders o
     where o.user_id = v_uid
       and o.status in ('delivered', 'completed')
       and o.created_at > now() - interval '180 days'
       and o.restaurant_id is not null
  ), lojas_ok as (
    -- as lojas que hoje estão à venda para esta pessoa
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
    -- os pratos que mais vezes entraram nos pedidos dela e que ainda se vendem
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
    -- a categoria e a cozinha principal da loja onde mais pede
    select r.category, lower(btrim(split_part(coalesce(r.cuisine_type, ''), '·', 1))) as cozinha
      from habituais h
      join lojas_ok r on r.id = h.id
     order by h.vezes desc, h.ultimo desc
     limit 1
  ), parecidas as (
    -- lojas da mesma categoria e cozinha onde ainda não pediu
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


-- 7. Pedir uma leitura nova do tempo à Edge Function -----------------------------------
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
  -- Só o servidor (cron e ligação direta) ou um admin (botão "Atualizar agora" do painel).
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


-- 8. Painel admin ------------------------------------------------------------------------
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


-- Cria (p_id nulo) ou muda (p_id preenchido) um evento. Para tirar um evento da página
-- desliga-se (p_ativo = false): fica guardado e pode voltar a ligar-se.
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

  -- Toda a faixa leva a uma página de venda que existe.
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


-- 9. Cron: uma leitura do tempo de 30 em 30 minutos --------------------------------------
select cron.schedule('inicio-vivo-tempo-guarda', '7,37 * * * *',
                     'select public.inicio_vivo_tempo_pedir();');
