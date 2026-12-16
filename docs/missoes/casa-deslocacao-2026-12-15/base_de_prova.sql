-- Base de prova (PGlite, Postgres em memória) para a PROPOSTA-casa-deslocacao.sql.
-- Tabelas mínimas com as colunas que as funções usam, auxiliares em versão "de brincar"
-- (avisos e eventos vão para tabelas em vez de push), e as definições de PRODUÇÃO
-- (copiadas por pg_get_functiondef a 15/12/2026 ~21:30 UTC) das funções que a proposta
-- troca por replace(): _casa_pedido_json, _casa_confirmar, _casa_proxima_oferta,
-- casa_minhas_ofertas, casa_pagamento_confirmado, casa_desistir, admin_casa_exportar,
-- e casa_enviar_orcamento (para a prova criar orçamentos). Em produção cada troca confere
-- o texto e aborta se não o achar.

create schema auth;
create function auth.uid() returns uuid language sql stable as $$ select nullif(current_setting('t.uid', true), '')::uuid $$;

create table platform_settings (key text primary key, value jsonb, description text, category text, is_secret boolean default false, updated_at timestamptz default now(), updated_by uuid);
create table users (id uuid primary key, name text, email text, phone text);
create table casa_oficios (codigo text primary key, nome text, ativo boolean default true, ordem int default 1);
create table casa_servicos (id uuid primary key default gen_random_uuid(), oficio text, nome text, descricao text default '', modo text, preco_cents int, unidade text, min_quantidade numeric default 1, max_quantidade numeric default 1, duracao_min int default 60, perguntas jsonb default '[]', ativo boolean default true, ordem int default 1);
create table casa_profissionais (id uuid primary key, user_id uuid, name text, phone text, email text, nif text, sem_comissao_ate date, approval_status text default 'approved', is_active boolean default true, jobs_done int default 0, base_lat double precision, base_lng double precision, docs jsonb, iban text, created_at timestamptz default now());
create table casa_profissional_oficios (profissional_id uuid, oficio text, estado text);
create table casa_pedidos (
  id uuid primary key default gen_random_uuid(), client_user_id uuid, servico_id uuid, oficio text, modo text,
  quantidade numeric default 1, descricao text default '', respostas jsonb default '{}',
  address_street text default '', address_city text default '', address_postal text default '',
  lat double precision, lng double precision, scheduled_at timestamptz, duracao_min int default 60,
  estado text default 'procura', payment_method text default 'cash', payment_status text default 'unpaid',
  preco_cents int default 0, extras_cents int default 0, total_cents int default 0,
  ganho_cents int default 0, comissao_cents int default 0, comissao_pct numeric,
  profissional_id uuid, orcamento_aceite_id uuid, offer_profissional_id uuid, offer_expires_at timestamptz,
  offer_round smallint default 1, offered_profissional_ids uuid[] not null default '{}', convites_enviados_em timestamptz,
  accepted_at timestamptz, on_the_way_at timestamptz, arrived_at timestamptz, started_at timestamptz, done_at timestamptz,
  confirmed_at timestamptz, cancelled_at timestamptz, cancelled_by text, cancel_reason text, cancel_fee_cents int default 0,
  rating_cliente smallint, comentario_cliente text, rating_profissional smallint, refazer_pedido_em timestamptz, refazer_motivo text,
  reembolso_pendente boolean default false, is_test_order boolean default false, idempotency_key text,
  stripe_payment_intent_id text, stripe_account text, created_at timestamptz default now());
create table casa_orcamentos (id uuid primary key default gen_random_uuid(), pedido_id uuid, profissional_id uuid, preco_cents int, inclui text, materiais text, materiais_incluidos boolean default false, prazo text, duracao_min int, estado text default 'enviado', expira_em timestamptz, decidido_em timestamptz, created_at timestamptz default now(), unique (pedido_id, profissional_id));
create table casa_ofertas (id bigserial primary key, pedido_id uuid, profissional_id uuid, user_id uuid, tipo text, enviada_em timestamptz default now(), expira_em timestamptz, tinha_aparelho boolean default true, resposta text, respondida_em timestamptz, ronda int default 1);
create table casa_extras (id uuid primary key default gen_random_uuid(), pedido_id uuid, valor_cents int, motivo text, estado text default 'pedido', created_at timestamptz default now());
create table casa_pedido_fotos (id uuid primary key default gen_random_uuid(), pedido_id uuid, tipo text, storage_path text, created_at timestamptz default now());
create table casa_pedido_eventos (id bigserial primary key, pedido_id uuid, estado_de text, estado_para text, por_papel text, detalhe jsonb, created_at timestamptz default now());
create table avisos (id bigserial primary key, user_id uuid, papel text, tipo text, titulo text, corpo text, pedido uuid);
create table avisos_admin (id bigserial primary key, titulo text, corpo text);

-- auxiliares reais (texto de produção)
create function public._casa_num(p_key text, p_default numeric) returns numeric language sql stable as $$ SELECT COALESCE((SELECT (value #>> '{}')::numeric FROM platform_settings WHERE key = p_key), p_default) $$;
create function public._casa_int(p_key text, p_default integer) returns integer language sql stable as $$ SELECT COALESCE((SELECT (value #>> '{}')::integer FROM platform_settings WHERE key = p_key), p_default) $$;
create function public._casa_bool(p_key text, p_default boolean) returns boolean language sql stable as $$ SELECT COALESCE((SELECT (value #>> '{}')::boolean FROM platform_settings WHERE key = p_key), p_default) $$;
create function public._casa_pct_do(p_prof_id uuid) returns numeric language sql stable as $$
  SELECT CASE WHEN p.sem_comissao_ate IS NOT NULL AND p.sem_comissao_ate >= (now() AT TIME ZONE 'Europe/Lisbon')::date THEN 0
              ELSE public._casa_num('casa_bora_pct', 15) END FROM casa_profissionais p WHERE p.id = p_prof_id $$;

-- auxiliares de brincar
create function public._casa_visivel() returns boolean language sql as $$ select true $$;
create function public._casa_testador(p_uid uuid) returns boolean language sql as $$ select false $$;
create function public._casa_valores_validos() returns boolean language sql as $$ select true $$;
create function public._casa_exigir_admin() returns void language sql as $$ select null::void $$;
create function public._casa_disponivel(p_prof_id uuid, p_start timestamptz, p_duracao_min int, p_ignorar uuid default null) returns boolean language sql as $$ select true $$;
create function public._casa_pessoa_prof(p_prof_id uuid, p_com_telefone boolean) returns jsonb language sql as $$ select jsonb_build_object('id', id, 'nome', name) from casa_profissionais where id = p_prof_id $$;
create function public._casa_nome_cliente(p_user_id uuid) returns text language sql as $$ select coalesce((select name from users where id = p_user_id), 'Cliente') $$;
create function public._casa_evento(p_pedido_id uuid, p_de text, p_para text, p_papel text, p_detalhe jsonb default '{}'::jsonb) returns void language sql as $$ insert into casa_pedido_eventos(pedido_id, estado_de, estado_para, por_papel, detalhe) values (p_pedido_id, p_de, p_para, p_papel, p_detalhe) $$;
create function public._casa_notificar(p_user_id uuid, p_papel text, p_tipo text, p_titulo text, p_corpo text, p_pedido_id uuid) returns void language sql as $$ insert into avisos(user_id, papel, tipo, titulo, corpo, pedido) values (p_user_id, p_papel, p_tipo, p_titulo, p_corpo, p_pedido_id) $$;
create function public._casa_notificar_admin(p_titulo text, p_corpo text) returns void language sql as $$ insert into avisos_admin(titulo, corpo) values (p_titulo, p_corpo) $$;
create function public.registar_oferta(a text, b uuid, c uuid, d uuid, e text, f boolean, g int) returns void language sql as $$ select null::void $$;
create function public.fechar_oferta(a uuid, b uuid, c text) returns void language sql as $$ select null::void $$;
create function public._cleaning_distance_km(a double precision, b double precision, c double precision, d double precision) returns double precision language sql as $$ select 5.0 $$;
create function public._casa_prof_atual() returns casa_profissionais language sql stable as $$ select * from casa_profissionais where user_id = auth.uid() $$;
-- Todos os profissionais aprovados são elegíveis (a prova não testa a rotação).
create function public._casa_elegiveis(p_pedido_id uuid) returns table (profissional_id uuid, user_id uuid, nome text, tem_aparelho boolean) language sql as $$
  select id, user_id, name, true from casa_profissionais where approval_status = 'approved' and is_active order by created_at $$;
create function public._casa_convidar(p_pedido_id uuid) returns integer language plpgsql as $$
declare e record; n int := 0;
begin
  for e in select * from public._casa_elegiveis(p_pedido_id) loop
    insert into casa_ofertas(pedido_id, profissional_id, user_id, tipo, expira_em) values (p_pedido_id, e.profissional_id, e.user_id, 'convite_orcamento', now() + interval '48 hours');
    n := n + 1;
  end loop;
  return n;
end $$;
-- km de estrada "de brincar": a prova escolhe a distância pela latitude.
create function public.cleaning_road_km(p_lat double precision, p_lng double precision) returns numeric language sql as $$
  select case when p_lat is null then null
              when p_lat = 40.5373 then 0.0
              when p_lat = 40.6 then 12.0
              when p_lat = 40.5145329 then 23.8
              when p_lat = 41.0 then 40.0
              else 5.0 end $$;

-- ───────────────── definições de PRODUÇÃO (15/12/2026) ─────────────────
CREATE OR REPLACE FUNCTION public._casa_pedido_json(p_id uuid, p_vista text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  p casa_pedidos;
  v_contacto boolean;
  v_out jsonb;
  v_cli jsonb;
BEGIN
  SELECT * INTO p FROM casa_pedidos WHERE id = p_id;
  IF p.id IS NULL THEN RETURN NULL; END IF;
  v_contacto := public._casa_pode_contactar(p);

  v_out := jsonb_build_object(
    'id', p.id, 'servico_id', p.servico_id,
    'servico_nome', (SELECT s.nome FROM casa_servicos s WHERE s.id = p.servico_id),
    'oficio', p.oficio, 'oficio_nome', (SELECT o.nome FROM casa_oficios o WHERE o.codigo = p.oficio),
    'modo', p.modo, 'quantidade', p.quantidade, 'descricao', p.descricao, 'respostas', p.respostas,
    'morada', jsonb_build_object('street', p.address_street, 'city', p.address_city,
                                 'postal', p.address_postal, 'lat', p.lat, 'lng', p.lng),
    'scheduled_at', p.scheduled_at, 'duracao_min', p.duracao_min, 'estado', p.estado,
    'payment_method', p.payment_method, 'payment_status', p.payment_status,
    'preco_cents', p.preco_cents, 'extras_cents', p.extras_cents, 'total_cents', p.total_cents,
    'is_test', p.is_test_order, 'created_at', p.created_at, 'accepted_at', p.accepted_at,
    'on_the_way_at', p.on_the_way_at, 'arrived_at', p.arrived_at, 'started_at', p.started_at,
    'done_at', p.done_at, 'confirmed_at', p.confirmed_at, 'cancelled_at', p.cancelled_at,
    'cancelled_by', p.cancelled_by, 'cancel_reason', p.cancel_reason, 'cancel_fee_cents', p.cancel_fee_cents,
    'rating_cliente', p.rating_cliente, 'comentario_cliente', p.comentario_cliente,
    'rating_profissional', p.rating_profissional, 'refazer_pedido_em', p.refazer_pedido_em,
    'garantia_ate', CASE WHEN p.confirmed_at IS NOT NULL
                         THEN p.confirmed_at + make_interval(days => public._casa_int('casa_garantia_dias', 7)) END,
    'pode_contactar', v_contacto,
    'fotos', COALESCE((SELECT jsonb_agg(jsonb_build_object('id', f.id, 'tipo', f.tipo,
                         'storage_path', f.storage_path, 'created_at', f.created_at) ORDER BY f.created_at)
                       FROM casa_pedido_fotos f WHERE f.pedido_id = p.id), '[]'::jsonb),
    'extras', COALESCE((SELECT jsonb_agg(jsonb_build_object('id', e.id, 'valor_cents', e.valor_cents,
                         'motivo', e.motivo, 'estado', e.estado, 'created_at', e.created_at) ORDER BY e.created_at)
                        FROM casa_extras e WHERE e.pedido_id = p.id), '[]'::jsonb),
    'profissional', CASE WHEN p.profissional_id IS NOT NULL
                         THEN public._casa_pessoa_prof(p.profissional_id, v_contacto OR p_vista = 'admin') END);

  IF p_vista IN ('cliente', 'admin') THEN
    v_out := v_out || jsonb_build_object('orcamentos', COALESCE((
      SELECT jsonb_agg(jsonb_build_object('id', o.id, 'preco_cents', o.preco_cents, 'inclui', o.inclui,
               'materiais', o.materiais, 'materiais_incluidos', o.materiais_incluidos, 'prazo', o.prazo,
               'duracao_min', o.duracao_min, 'estado', o.estado, 'expira_em', o.expira_em,
               'created_at', o.created_at, 'profissional', public._casa_pessoa_prof(o.profissional_id, false))
             ORDER BY o.preco_cents)
        FROM casa_orcamentos o WHERE o.pedido_id = p.id), '[]'::jsonb));
  END IF;

  IF p_vista IN ('profissional', 'admin') THEN
    SELECT jsonb_build_object('nome', COALESCE(NULLIF(u.name, ''), split_part(u.email, '@', 1)),
                              'phone', CASE WHEN v_contacto OR p_vista = 'admin' THEN NULLIF(u.phone, '') END)
      INTO v_cli FROM users u WHERE u.id = p.client_user_id;
    v_out := v_out || jsonb_build_object('ganho_cents',
               CASE WHEN p.ganho_cents > 0 THEN p.ganho_cents
                    WHEN p.profissional_id IS NOT NULL
                      THEN p.total_cents - round(p.total_cents * COALESCE(p.comissao_pct, public._casa_pct_do(p.profissional_id)) / 100.0)::int
               END,
             'cliente', COALESCE(v_cli, jsonb_build_object('nome', 'Cliente')));
  END IF;

  IF p_vista = 'admin' THEN
    v_out := v_out || jsonb_build_object('comissao_cents', p.comissao_cents, 'comissao_pct', p.comissao_pct,
             'reembolso_pendente', p.reembolso_pendente, 'refazer_motivo', p.refazer_motivo,
             'client_user_id', p.client_user_id, 'profissional_id', p.profissional_id,
             'offer_profissional_id', p.offer_profissional_id, 'offer_expires_at', p.offer_expires_at,
             'offer_round', p.offer_round);
  END IF;
  RETURN v_out;
END $function$;

CREATE OR REPLACE FUNCTION public._casa_pode_contactar(p casa_pedidos)
 RETURNS boolean LANGUAGE sql IMMUTABLE
AS $function$
  SELECT p.profissional_id IS NOT NULL
     AND p.estado IN ('aceite','a_caminho','chegou','em_curso','concluido','disputa')
     AND (p.payment_method = 'cash' OR p.payment_status IN ('held','released'))
$function$;

CREATE OR REPLACE FUNCTION public._casa_confirmar(p_pedido_id uuid, p_auto boolean)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE p casa_pedidos; v_pct numeric; v_com int;
BEGIN
  SELECT * INTO p FROM casa_pedidos WHERE id = p_pedido_id FOR UPDATE;
  IF p.id IS NULL OR p.estado <> 'concluido' THEN RETURN; END IF;
  v_pct := COALESCE(p.comissao_pct, public._casa_pct_do(p.profissional_id), 0);
  v_com := round(p.total_cents * v_pct / 100.0)::int;
  UPDATE casa_pedidos
     SET estado = 'confirmado', confirmed_at = now(), comissao_pct = v_pct, comissao_cents = v_com,
         ganho_cents = total_cents - v_com,
         payment_status = CASE WHEN payment_method = 'cash' THEN 'cash_pending'
                               WHEN payment_status = 'held' THEN 'released' ELSE payment_status END
   WHERE id = p.id;
  UPDATE casa_profissionais SET jobs_done = jobs_done + 1 WHERE id = p.profissional_id;
  PERFORM public._casa_evento(p.id, 'concluido', 'confirmado', CASE WHEN p_auto THEN 'sistema' ELSE 'client' END);
  PERFORM public._casa_notificar((SELECT user_id FROM casa_profissionais WHERE id = p.profissional_id),
    'handyman', 'casa_status', 'Trabalho confirmado',
    'O trabalho ficou confirmado — ganhas ' || replace(to_char((p.total_cents - v_com) / 100.0, 'FM999990.00'), '.', ',') || ' €.', p.id);
  IF p_auto THEN
    PERFORM public._casa_notificar(p.client_user_id, 'client', 'casa_status', 'Trabalho concluído',
      'Demos o trabalho por concluído. Se algo não ficou bem, ainda podes pedir para refazer.', p.id);
  END IF;
END $function$;

CREATE OR REPLACE FUNCTION public._casa_proxima_oferta(p_pedido_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  b casa_pedidos;
  e record;
  v_timeout int := public._casa_int('casa_offer_timeout_min', 15);
  v_curto int := public._casa_int('oferta_sem_aparelho_min', 1);
  v_ganho int;
BEGIN
  SELECT * INTO b FROM casa_pedidos WHERE id = p_pedido_id FOR UPDATE;
  IF b.id IS NULL OR b.estado <> 'procura' OR b.profissional_id IS NOT NULL THEN RETURN; END IF;
  IF b.payment_method IN ('card','mbway') AND b.payment_status = 'unpaid' THEN RETURN; END IF;

  -- Quem recusou não volta a receber este pedido; a 2.ª volta repete quem só não respondeu.
  SELECT x.* INTO e FROM public._casa_elegiveis(p_pedido_id) x
   WHERE NOT (x.profissional_id = ANY (b.offered_profissional_ids))
     AND NOT EXISTS (SELECT 1 FROM casa_ofertas co WHERE co.pedido_id = b.id
                       AND co.profissional_id = x.profissional_id AND co.resposta = 'recusada')
   LIMIT 1;

  IF e.profissional_id IS NULL AND b.offer_round < public._casa_int('casa_offer_rondas', 2)
     AND cardinality(b.offered_profissional_ids) > 0 THEN
    UPDATE casa_pedidos SET offer_round = offer_round + 1, offered_profissional_ids = '{}' WHERE id = b.id;
    b.offer_round := b.offer_round + 1; b.offered_profissional_ids := '{}';
    SELECT x.* INTO e FROM public._casa_elegiveis(p_pedido_id) x
     WHERE NOT EXISTS (SELECT 1 FROM casa_ofertas co WHERE co.pedido_id = b.id
                         AND co.profissional_id = x.profissional_id AND co.resposta = 'recusada')
     LIMIT 1;
  END IF;

  IF e.profissional_id IS NULL THEN
    UPDATE casa_pedidos SET offer_profissional_id = NULL, offer_expires_at = NULL,
                            convites_enviados_em = now() WHERE id = b.id;
    IF cardinality(b.offered_profissional_ids) = 0 AND b.offer_round = 1 THEN
      PERFORM public._casa_notificar_admin('Casa sem profissional',
        'Pedido ' || b.id || ' para ' || to_char(b.scheduled_at AT TIME ZONE 'Europe/Lisbon', 'DD/MM HH24:MI')
        || ' sem profissional disponível no ofício ' || b.oficio || '.');
    END IF;
    RETURN;
  END IF;

  IF NOT e.tem_aparelho THEN v_timeout := LEAST(v_timeout, GREATEST(v_curto, 1)); END IF;
  v_ganho := b.total_cents - round(b.total_cents * public._casa_pct_do(e.profissional_id) / 100.0)::int;

  UPDATE casa_pedidos
     SET offer_profissional_id = e.profissional_id,
         offer_expires_at = now() + make_interval(mins => v_timeout),
         offered_profissional_ids = offered_profissional_ids || e.profissional_id,
         convites_enviados_em = now()
   WHERE id = b.id;

  INSERT INTO casa_ofertas (pedido_id, profissional_id, user_id, tipo, expira_em, tinha_aparelho, ronda)
  VALUES (b.id, e.profissional_id, e.user_id, CASE WHEN b.offer_round > 1 THEN 'repeticao' ELSE 'oferta' END,
          now() + make_interval(mins => v_timeout), e.tem_aparelho, b.offer_round);
  BEGIN
    PERFORM public.registar_oferta('casa', b.id, e.profissional_id, e.user_id, e.nome, e.tem_aparelho, v_timeout);
  EXCEPTION WHEN OTHERS THEN NULL;
  END;

  PERFORM public._casa_notificar(e.user_id, 'handyman', 'casa_offer', 'Novo trabalho Casa',
    (SELECT s.nome FROM casa_servicos s WHERE s.id = b.servico_id) || ' em ' || COALESCE(NULLIF(b.address_city, ''), 'Guarda')
    || ' a ' || to_char(b.scheduled_at AT TIME ZONE 'Europe/Lisbon', 'DD/MM "às" HH24:MI')
    || ' — ganhas ' || replace(to_char(v_ganho / 100.0, 'FM999990.00'), '.', ',') || ' €. Tens ' || v_timeout || ' min para aceitar.',
    b.id);
END $function$;

CREATE OR REPLACE FUNCTION public.casa_minhas_ofertas()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE c casa_profissionais; v_pct numeric;
BEGIN
  SELECT * INTO c FROM casa_profissionais WHERE user_id = auth.uid();
  IF c.id IS NULL OR c.approval_status <> 'approved' THEN RETURN '[]'::jsonb; END IF;
  v_pct := public._casa_pct_do(c.id);
  RETURN COALESCE((
    SELECT jsonb_agg(jsonb_build_object(
      'pedido_id', b.id, 'tipo', x.tipo, 'oficio', b.oficio,
      'oficio_nome', (SELECT o.nome FROM casa_oficios o WHERE o.codigo = b.oficio),
      'servico_nome', (SELECT s.nome FROM casa_servicos s WHERE s.id = b.servico_id),
      'modo', b.modo, 'quantidade', b.quantidade, 'descricao', b.descricao, 'respostas', b.respostas,
      'localidade', COALESCE(NULLIF(b.address_city, ''), 'Guarda'),
      'distancia_km', CASE WHEN c.base_lat IS NULL OR b.lat IS NULL THEN NULL
                           ELSE round(public._cleaning_distance_km(c.base_lat, c.base_lng, b.lat, b.lng)::numeric, 1) END,
      'scheduled_at', b.scheduled_at, 'duracao_min', b.duracao_min,
      'ganho_cents', CASE WHEN x.tipo = 'oferta' THEN b.total_cents - round(b.total_cents * v_pct / 100.0)::int END,
      'total_cents', CASE WHEN x.tipo = 'oferta' THEN b.total_cents ELSE 0 END,
      'expira_em', x.expira,
      'fotos', COALESCE((SELECT jsonb_agg(f.storage_path ORDER BY f.created_at) FROM casa_pedido_fotos f
                          WHERE f.pedido_id = b.id AND f.tipo = 'problema'), '[]'::jsonb),
      'orcamentos_recebidos', (SELECT count(*) FROM casa_orcamentos q WHERE q.pedido_id = b.id AND q.estado = 'enviado'),
      'ja_orcei', EXISTS (SELECT 1 FROM casa_orcamentos q WHERE q.pedido_id = b.id AND q.profissional_id = c.id AND q.estado = 'enviado'),
      -- 31/10: a app (HandymanStore) guarda este id para poder retirar o orçamento depois de reabrir.
      'meu_orcamento_id', (SELECT q.id FROM casa_orcamentos q WHERE q.pedido_id = b.id AND q.profissional_id = c.id
                              AND q.estado = 'enviado' LIMIT 1))
      ORDER BY x.expira)
    FROM (
      SELECT p.id, 'oferta'::text AS tipo, p.offer_expires_at AS expira
        FROM casa_pedidos p
       WHERE p.offer_profissional_id = c.id AND p.estado = 'procura' AND p.offer_expires_at > now()
      UNION ALL
      SELECT co.pedido_id, 'convite_orcamento', co.expira_em
        FROM casa_ofertas co JOIN casa_pedidos p ON p.id = co.pedido_id
       WHERE co.profissional_id = c.id AND co.tipo = 'convite_orcamento' AND p.estado = 'orcamentos'
         AND (co.resposta IS NULL OR co.resposta = 'orcamento_enviado') AND co.expira_em > now()
    ) x JOIN casa_pedidos b ON b.id = x.id), '[]'::jsonb);
END $function$;

CREATE OR REPLACE FUNCTION public.casa_pagamento_confirmado(p_pedido_id uuid, p_payment_intent_id text, p_amount_cents integer, p_stripe_account text DEFAULT NULL::text, p_origem text DEFAULT 'casa-checkout'::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  p casa_pedidos;
  v_conta text := CASE WHEN p_stripe_account IN ('pessoal','empresa') THEN p_stripe_account ELSE NULL END;
  v_novo text;
  v_pct numeric;
BEGIN
  IF p_payment_intent_id IS NULL OR left(p_payment_intent_id, 3) <> 'pi_' THEN
    RETURN jsonb_build_object('ok', false, 'erro', 'pagamento_invalido');
  END IF;
  SELECT * INTO p FROM casa_pedidos WHERE id = p_pedido_id FOR UPDATE;
  IF p.id IS NULL THEN RETURN jsonb_build_object('ok', false, 'erro', 'pedido_nao_existe'); END IF;
  IF p.payment_method NOT IN ('card','mbway') THEN RETURN jsonb_build_object('ok', false, 'erro', 'nao_e_pago_na_app'); END IF;
  IF p_amount_cents IS DISTINCT FROM p.total_cents THEN
    RETURN jsonb_build_object('ok', false, 'erro', 'valor_diferente', 'esperado', p.total_cents, 'recebido', p_amount_cents);
  END IF;
  IF p.stripe_payment_intent_id IS NOT NULL THEN
    IF p.stripe_payment_intent_id = p_payment_intent_id THEN
      RETURN jsonb_build_object('ok', true, 'ja_estava', true, 'estado', p.estado,
                                'reembolsar', p.reembolso_pendente);
    END IF;
    -- Já há OUTRO pagamento retido neste pedido: este segundo tem de ser devolvido à parte.
    RETURN jsonb_build_object('ok', false, 'erro', 'outro_pagamento_ja_retido');
  END IF;

  IF p.estado = 'aguarda_pagamento' THEN
    v_novo := CASE WHEN p.profissional_id IS NULL THEN 'procura' ELSE 'aceite' END;
    UPDATE casa_pedidos
       SET payment_status = 'held', stripe_payment_intent_id = p_payment_intent_id,
           stripe_account = COALESCE(v_conta, stripe_account), estado = v_novo
     WHERE id = p.id;
    PERFORM public._casa_evento(p.id, 'aguarda_pagamento', v_novo, 'sistema',
                                jsonb_build_object('pagamento', p.payment_method, 'origem', p_origem));
    IF v_novo = 'procura' THEN
      BEGIN
        PERFORM public._casa_proxima_oferta(p.id);
      EXCEPTION WHEN OTHERS THEN
        RAISE WARNING 'casa_pagamento_confirmado: oferta falhou (pedido=%): %', p.id, SQLERRM;
      END;
    ELSE
      v_pct := COALESCE(p.comissao_pct, public._casa_pct_do(p.profissional_id), 0);
      PERFORM public._casa_notificar((SELECT user_id FROM casa_profissionais WHERE id = p.profissional_id),
        'handyman', 'casa_status', 'Orçamento aceite',
        'O cliente aceitou e pagou o teu orçamento para ' || to_char(p.scheduled_at AT TIME ZONE 'Europe/Lisbon', 'DD/MM "às" HH24:MI')
        || ' — ganhas ' || replace(to_char((p.total_cents - round(p.total_cents * v_pct / 100.0)) / 100.0, 'FM999990.00'), '.', ',') || ' €.',
        p.id);
    END IF;
    IF NOT p.is_test_order THEN
      PERFORM public._casa_notificar_admin('Novo pedido Casa (pago na app)',
        (SELECT nome FROM casa_servicos WHERE id = p.servico_id) || ' para '
        || to_char(p.scheduled_at AT TIME ZONE 'Europe/Lisbon', 'DD/MM HH24:MI'));
    END IF;
    RETURN jsonb_build_object('ok', true, 'estado', v_novo);
  END IF;

  -- O pagamento chegou com o pedido já caído (cancelado, ou 30 min sem pagar): fica retido e marcado
  -- para devolver por inteiro (a Edge devolve logo; o painel mostra "reembolso pendente").
  IF p.estado IN ('cancelado','expirado') THEN
    UPDATE casa_pedidos
       SET payment_status = 'held', stripe_payment_intent_id = p_payment_intent_id,
           stripe_account = COALESCE(v_conta, stripe_account), cancel_fee_cents = 0, reembolso_pendente = true
     WHERE id = p.id;
    PERFORM public._casa_evento(p.id, p.estado, p.estado, 'sistema',
                                jsonb_build_object('pagamento_tarde', true, 'origem', p_origem));
    RETURN jsonb_build_object('ok', true, 'estado', p.estado, 'reembolsar', true);
  END IF;

  RETURN jsonb_build_object('ok', false, 'erro', 'estado_inesperado', 'estado', p.estado);
END $function$;

CREATE OR REPLACE FUNCTION public.casa_desistir(p_pedido_id uuid, p_motivo text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE c casa_profissionais := public._casa_prof_atual(); b casa_pedidos;
BEGIN
  SELECT * INTO b FROM casa_pedidos WHERE id = p_pedido_id FOR UPDATE;
  IF b.id IS NULL OR b.profissional_id IS DISTINCT FROM c.id THEN RAISE EXCEPTION 'sem_permissao' USING ERRCODE = '42501'; END IF;
  IF b.estado NOT IN ('aceite','a_caminho') THEN RAISE EXCEPTION 'estado_invalido'; END IF;
  UPDATE casa_ofertas SET resposta = 'recusada', respondida_em = now() WHERE pedido_id = b.id AND profissional_id = c.id;
  IF b.orcamento_aceite_id IS NOT NULL THEN
    UPDATE casa_orcamentos SET estado = 'retirado', decidido_em = now() WHERE id = b.orcamento_aceite_id;
    UPDATE casa_orcamentos SET estado = 'enviado', decidido_em = NULL
     WHERE pedido_id = b.id AND estado = 'recusado' AND expira_em > now();
    UPDATE casa_pedidos SET estado = 'orcamentos', profissional_id = NULL, orcamento_aceite_id = NULL,
           preco_cents = 0, total_cents = extras_cents, accepted_at = NULL, on_the_way_at = NULL, comissao_pct = NULL
     WHERE id = b.id;
    PERFORM public._casa_convidar(b.id);
  ELSE
    UPDATE casa_pedidos SET estado = 'procura', profissional_id = NULL, accepted_at = NULL, on_the_way_at = NULL,
           comissao_pct = NULL
     WHERE id = b.id;
    PERFORM public._casa_proxima_oferta(b.id);
  END IF;
  PERFORM public._casa_evento(b.id, b.estado, CASE WHEN b.orcamento_aceite_id IS NOT NULL THEN 'orcamentos' ELSE 'procura' END,
                              'handyman', jsonb_build_object('desistiu', c.id, 'motivo', p_motivo));
  PERFORM public._casa_notificar(b.client_user_id, 'client', 'casa_status', 'O profissional teve de cancelar',
    'Estamos a procurar outro profissional para o teu pedido.', b.id);
  PERFORM public._casa_notificar_admin('Casa: profissional desistiu', c.name || ' desistiu do pedido ' || b.id || ': ' || COALESCE(p_motivo, ''));
  RETURN jsonb_build_object('ok', true);
END $function$;

CREATE OR REPLACE FUNCTION public.admin_casa_exportar(p_tipo text, p_de date, p_ate date)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_hoje date := (now() AT TIME ZONE 'Europe/Lisbon')::date;
  v_de timestamptz := COALESCE(p_de, v_hoje - 30)::timestamp AT TIME ZONE 'Europe/Lisbon';
  v_ate timestamptz := (COALESCE(p_ate, v_hoje) + 1)::timestamp AT TIME ZONE 'Europe/Lisbon';
BEGIN
  PERFORM public._casa_exigir_admin();
  IF v_ate <= v_de THEN RAISE EXCEPTION 'valor_invalido'; END IF;
  IF p_tipo = 'pedidos' THEN
    RETURN COALESCE((
      SELECT jsonb_agg((to_jsonb(b) - ARRAY['respostas','offered_profissional_ids','idempotency_key','pagamento_ref'])
                       || jsonb_build_object('servico_nome', s.nome, 'cliente_nome', public._casa_nome_cliente(b.client_user_id),
                                             'profissional_nome', c.name)
                       ORDER BY b.created_at)
        FROM casa_pedidos b
        LEFT JOIN casa_servicos s ON s.id = b.servico_id
        LEFT JOIN casa_profissionais c ON c.id = b.profissional_id
       WHERE b.created_at >= v_de AND b.created_at < v_ate), '[]'::jsonb);
  ELSIF p_tipo = 'ganhos' THEN
    RETURN COALESCE((
      SELECT jsonb_agg(jsonb_build_object(
               'pedido_id', b.id, 'confirmado_em', b.confirmed_at, 'profissional_id', c.id, 'profissional_nome', c.name,
               'profissional_nif', c.nif, 'servico_nome', s.nome, 'oficio', b.oficio, 'payment_method', b.payment_method,
               'payment_status', b.payment_status, 'total_cents', b.total_cents, 'comissao_pct', b.comissao_pct,
               'comissao_cents', b.comissao_cents, 'ganho_cents', b.ganho_cents, 'is_test', b.is_test_order,
               'reembolso_pendente', b.reembolso_pendente) ORDER BY b.confirmed_at)
        FROM casa_pedidos b
        LEFT JOIN casa_servicos s ON s.id = b.servico_id
        LEFT JOIN casa_profissionais c ON c.id = b.profissional_id
       WHERE b.estado = 'confirmado' AND b.confirmed_at >= v_de AND b.confirmed_at < v_ate), '[]'::jsonb);
  ELSIF p_tipo = 'profissionais' THEN
    RETURN COALESCE((
      SELECT jsonb_agg((to_jsonb(c) - ARRAY['docs','iban'])
                       || jsonb_build_object('oficios', (SELECT string_agg(po.oficio || ':' || po.estado, ', ' ORDER BY po.oficio)
                                                           FROM casa_profissional_oficios po WHERE po.profissional_id = c.id))
                       ORDER BY c.created_at)
        FROM casa_profissionais c), '[]'::jsonb);
  END IF;
  RAISE EXCEPTION 'acao_invalida';
END $function$;

CREATE OR REPLACE FUNCTION public.casa_enviar_orcamento(p_pedido_id uuid, p_preco_cents integer, p_inclui text, p_materiais text, p_materiais_incluidos boolean, p_prazo text, p_duracao_min integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE c casa_profissionais := public._casa_prof_atual(); b casa_pedidos; v_id uuid;
BEGIN
  SELECT * INTO b FROM casa_pedidos WHERE id = p_pedido_id FOR UPDATE;
  IF b.id IS NULL OR b.estado <> 'orcamentos' THEN RAISE EXCEPTION 'estado_invalido'; END IF;
  IF NOT EXISTS (SELECT 1 FROM casa_ofertas WHERE pedido_id = b.id AND profissional_id = c.id
                   AND tipo = 'convite_orcamento' AND expira_em > now()
                   AND (resposta IS NULL OR resposta = 'orcamento_enviado')) THEN
    RAISE EXCEPTION 'sem_permissao' USING ERRCODE = '42501';
  END IF;
  IF p_preco_cents IS NULL OR p_preco_cents <= 0 OR p_preco_cents > 1000000 THEN RAISE EXCEPTION 'preco_invalido'; END IF;
  IF NOT EXISTS (SELECT 1 FROM casa_orcamentos WHERE pedido_id = b.id AND profissional_id = c.id AND estado = 'enviado')
     AND (SELECT count(*) FROM casa_orcamentos WHERE pedido_id = b.id AND estado = 'enviado')
         >= public._casa_int('casa_quote_max_pros', 3) THEN
    RAISE EXCEPTION 'orcamentos_completos';
  END IF;
  INSERT INTO casa_orcamentos (pedido_id, profissional_id, preco_cents, inclui, materiais, materiais_incluidos,
                               prazo, duracao_min, estado, expira_em)
  VALUES (b.id, c.id, p_preco_cents, left(COALESCE(p_inclui, ''), 1000), left(COALESCE(p_materiais, ''), 1000),
          COALESCE(p_materiais_incluidos, false), left(COALESCE(p_prazo, ''), 200), p_duracao_min, 'enviado',
          now() + make_interval(hours => public._casa_int('casa_quote_validade_horas', 72)))
  ON CONFLICT (pedido_id, profissional_id) DO UPDATE SET
    preco_cents = EXCLUDED.preco_cents, inclui = EXCLUDED.inclui, materiais = EXCLUDED.materiais,
    materiais_incluidos = EXCLUDED.materiais_incluidos, prazo = EXCLUDED.prazo, duracao_min = EXCLUDED.duracao_min,
    estado = 'enviado', expira_em = EXCLUDED.expira_em, decidido_em = NULL, created_at = now()
  WHERE casa_orcamentos.estado IN ('enviado','retirado','expirado')
  RETURNING id INTO v_id;
  IF v_id IS NULL THEN RAISE EXCEPTION 'estado_invalido'; END IF;
  UPDATE casa_ofertas SET resposta = 'orcamento_enviado', respondida_em = now()
   WHERE pedido_id = b.id AND profissional_id = c.id AND tipo = 'convite_orcamento';
  PERFORM public._casa_evento(b.id, 'orcamentos', 'orcamentos', 'handyman',
                              jsonb_build_object('orcamento_id', v_id, 'preco_cents', p_preco_cents));
  PERFORM public._casa_notificar(b.client_user_id, 'client', 'casa_status', 'Recebeste um orçamento',
    c.name || ': ' || replace(to_char(p_preco_cents / 100.0, 'FM999990.00'), '.', ',') || ' €. Compara e escolhe na app.', b.id);
  RETURN jsonb_build_object('id', v_id);
END $function$;
