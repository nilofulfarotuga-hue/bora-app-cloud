-- =============================================================================
-- Viagem com vários pedidos — missão viagem-varios-pedidos-2026-12-03 (Blocos 1, 3 e 4)
-- =============================================================================
-- Porquê (03/12, 7 entregas do Danilo): com 2 pedidos da mesma loja a app mostrava
-- dois "Recolher pedido — Boom! Burger" e dois "Concluir entrega" sem dizer de quem
-- era cada um; no Fuku Sushi o talão do sashimi ficou no pedido do nigiri e o do
-- sashimi passou a "a caminho" sem talão (accc11c5), preso depois na entrega.
--
-- O que nasce aqui:
--   * A VIAGEM do estafeta = lista ORDENADA de paragens (recolha / compra / favor /
--     entrega), cada pedido com LETRA e COR fixas durante a viagem.
--     Fonte única da ordem: public._viagem_calcular(uid). A app, o painel, o
--     cliente e o parceiro leem daqui; ninguém calcula a ordem no telemóvel.
--   * GÉMEA de public.fila_do_estafeta (migração 20261115132849): a viagem escolhe
--     a paragem atual e grava em estafeta_pedido_em_curso o primeiro pedido dela,
--     por isso a fila (em_curso / em_espera, aviso ao cliente) segue a viagem.
--     Mudar uma = mudar a outra (testes nos dois lados: test/viagem_estafeta_test.dart
--     e a prova em transação desfeita do e2e_log B1).
--   * Regra da ordem (Danilo, 03/12):
--       1. recolha antes da entrega do mesmo pedido; mesma loja = UMA paragem;
--       2. primeiro as recolhas, depois as entregas (salvo a guarda do ponto 5);
--       3. o primeiro aceite atrasado (prazo + viagem_atraso_tolerancia_min) →
--          entregas pela ordem de aceitação;
--       4. ninguém atrasado → a ordem com menos tempo pela ESTRADA (tempos do Google
--          com trânsito em viagem_tempos, gravados pela Edge viagem-tempos; enquanto
--          não há tempo do Google usa-se uma estimativa marcada tempo_estimado=true);
--       5. guarda: um pedido já recolhido nunca passa do prazo por causa de uma
--          recolha nova — entrega-se primeiro e depois vai-se à recolha;
--       6. a paragem atual nunca muda sozinha; Favor urgente logo a seguir; Favor
--          normal no fim; agendados pela hora marcada;
--       7. viagem_max_pedidos (3) — a app avisa acima disso; quem aceita é o
--          despacho (zona protegida, não mexida aqui).
--   * "Prazo prometido ao cliente": o pedido não guarda uma hora prometida. Aqui é
--     (scheduled_for ou created_at) + viagem_prazo_entrega_min (45 por defeito,
--     editável no painel). POR CONFIRMAR com o Danilo.
--   * Definições em public.viagem_definicoes (tabela própria, editável no painel).
--   * Trava nova (Bloco 3): pedido não-parceiro de compra (purchase_flow_version 2)
--     não passa a recolhido / a caminho sem final_purchase_value. A de entregar
--     (trg_exige_talao_antes_de_entregar) continua.
-- Nada aqui muda valores cobrados ou pagos, o despacho, nem as permissões das
-- tabelas de pedidos. "Pede código?" vem de public.order_precisa_codigo(id), que já
-- existia; "quanto cobrar" fica na app (OrderModel), a conta de sempre.
-- =============================================================================

-- 1. Definições (não financeiras) ---------------------------------------------
-- Tabela própria (como voz_definicoes): a trava do modo automático só deixa mexer
-- em platform_settings pela função de admin com sessão. Editáveis no painel por
-- admin_viagem_guardar_definicao.
CREATE TABLE IF NOT EXISTS public.viagem_definicoes (
  chave         text PRIMARY KEY,
  valor         integer NOT NULL,
  descricao     text NOT NULL,
  atualizado_em timestamptz NOT NULL DEFAULT now(),
  atualizado_por uuid
);
ALTER TABLE public.viagem_definicoes ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.viagem_definicoes FROM PUBLIC, anon, authenticated;
INSERT INTO public.viagem_definicoes (chave, valor, descricao) VALUES
  ('viagem_atraso_tolerancia_min', 5,
   'Minutos depois da hora prometida ao cliente a partir dos quais o pedido conta como atrasado (as entregas passam a seguir a ordem de aceitação).'),
  ('viagem_max_pedidos', 3,
   'Máximo de pedidos na mesma viagem do estafeta.'),
  ('viagem_aviso_longe_m', 150,
   'Metros de distância à morada do cliente a partir dos quais a app avisa antes de marcar entregue.'),
  ('viagem_prazo_entrega_min', 45,
   'Minutos prometidos ao cliente desde o pedido (ou desde a hora agendada) até à entrega.')
ON CONFLICT (chave) DO NOTHING;

CREATE OR REPLACE FUNCTION public._viagem_cfg(p_key text, p_default numeric)
RETURNS numeric LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public AS $$
  SELECT COALESCE((SELECT d.valor::numeric FROM public.viagem_definicoes d WHERE d.chave = p_key), p_default);
$$;

-- 2. Tabelas --------------------------------------------------------------------
-- Letra e cor de cada pedido, fixas durante a viagem.
CREATE TABLE IF NOT EXISTS public.viagem_pedidos (
  order_id     text PRIMARY KEY REFERENCES public.orders(id),
  driver_uid   uuid NOT NULL,
  letra        text NOT NULL,
  cor          text NOT NULL,
  atribuido_em timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS viagem_pedidos_driver_idx ON public.viagem_pedidos (driver_uid);

-- Paragem atual e quem decidiu (sistema, estafeta ou admin).
CREATE TABLE IF NOT EXISTS public.viagem_estado (
  driver_uid        uuid PRIMARY KEY,
  paragem_atual     text,
  decidido_por      text NOT NULL DEFAULT 'sistema'
                    CHECK (decidido_por IN ('sistema', 'estafeta', 'admin')),
  ordem_admin       text[],
  tempos_pedidos_em timestamptz,
  atualizado_em     timestamptz NOT NULL DEFAULT now()
);

-- Registo de cada escolha (painel: "quem escolheu a ordem").
CREATE TABLE IF NOT EXISTS public.viagem_escolhas (
  id           bigserial PRIMARY KEY,
  driver_uid   uuid NOT NULL,
  paragem      text,
  decidido_por text NOT NULL,
  quem         uuid,
  detalhe      jsonb NOT NULL DEFAULT '{}'::jsonb,
  em           timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS viagem_escolhas_driver_idx ON public.viagem_escolhas (driver_uid, em DESC);

-- Tempos pela estrada (Google, com trânsito). Chave = ponto arredondado.
CREATE TABLE IF NOT EXISTS public.viagem_tempos (
  origem        text NOT NULL,
  destino       text NOT NULL,
  segundos      integer NOT NULL,
  metros        integer,
  fonte         text NOT NULL DEFAULT 'google',
  atualizado_em timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (origem, destino)
);

ALTER TABLE public.viagem_pedidos  ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.viagem_estado   ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.viagem_escolhas ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.viagem_tempos   ENABLE ROW LEVEL SECURITY;
-- Sem políticas: só as funções SECURITY DEFINER abaixo (e o service_role) lhes tocam.
REVOKE ALL ON public.viagem_pedidos, public.viagem_estado, public.viagem_escolhas,
              public.viagem_tempos FROM PUBLIC, anon, authenticated;

-- 3. Auxiliares -----------------------------------------------------------------
CREATE OR REPLACE FUNCTION public._viagem_ponto(p_lat double precision, p_lng double precision,
                                               p_casas integer DEFAULT 4)
RETURNS text LANGUAGE sql IMMUTABLE AS $$
  SELECT CASE WHEN p_lat IS NULL OR p_lng IS NULL THEN NULL
              ELSE round(p_lat::numeric, p_casas)::text || ',' || round(p_lng::numeric, p_casas)::text END;
$$;

-- Segundos de A a B: o do Google se o houver (6 h), senão estimativa
-- (km em linha reta × 1,4 a 25 km/h), marcada como estimada.
CREATE OR REPLACE FUNCTION public._viagem_segundos(p_lat1 double precision, p_lng1 double precision,
                                                  p_lat2 double precision, p_lng2 double precision,
                                                  p_casas_origem integer DEFAULT 4,
                                                  OUT segundos integer, OUT estimado boolean)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = public AS $$
DECLARE v_km double precision;
BEGIN
  IF p_lat1 IS NULL OR p_lng1 IS NULL OR p_lat2 IS NULL OR p_lng2 IS NULL THEN
    segundos := 0; estimado := true; RETURN;
  END IF;
  SELECT t.segundos INTO segundos FROM public.viagem_tempos t
   WHERE t.origem = public._viagem_ponto(p_lat1, p_lng1, p_casas_origem)
     AND t.destino = public._viagem_ponto(p_lat2, p_lng2)
     AND t.atualizado_em > now() - interval '6 hours';
  IF segundos IS NOT NULL THEN estimado := false; RETURN; END IF;
  v_km := 2 * 6371 * asin(sqrt(power(sin(radians(p_lat2 - p_lat1) / 2), 2)
          + cos(radians(p_lat1)) * cos(radians(p_lat2)) * power(sin(radians(p_lng2 - p_lng1) / 2), 2)));
  segundos := greatest(0, round(v_km * 1.4 / 25.0 * 3600))::int;
  estimado := true;
END $$;

-- "3 Duplo Smash, Fanta Laranja" a partir de orders.items.
CREATE OR REPLACE FUNCTION public._viagem_itens_resumo(p_items jsonb)
RETURNS text LANGUAGE sql IMMUTABLE AS $$
  SELECT left(string_agg(
           CASE WHEN COALESCE((i->>'quantity')::numeric, 1) > 1
                THEN trim(to_char((i->>'quantity')::numeric, 'FM999')) || ' ' ELSE '' END
           || COALESCE(i->>'name', '?'), ', ' ORDER BY ord), 240)
    FROM jsonb_array_elements(CASE WHEN jsonb_typeof(p_items) = 'array' THEN p_items ELSE '[]'::jsonb END)
         WITH ORDINALITY AS t(i, ord)
   WHERE COALESCE(i->>'purchaseStatus', '') <> 'unavailable';
$$;

-- Letras A, B, C… e cores bem diferentes (texto branco em cima de todas).
CREATE OR REPLACE FUNCTION public._viagem_letras(p_uid uuid)
RETURNS void LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = public AS $$
DECLARE
  v_letras constant text[] := ARRAY['A','B','C','D','E','F','G','H'];
  v_cores  constant text[] := ARRAY['#2563EB','#9333EA','#DB2777','#0F766E','#B45309','#4B5563','#0369A1','#BE123C'];
  r record;
  v_usadas text[];
  i int;
BEGIN
  IF p_uid IS NULL THEN RETURN; END IF;
  PERFORM pg_advisory_xact_lock(hashtext('viagem_letras:' || p_uid::text));
  FOR r IN
    SELECT f.id FROM public._fila_pedidos_ativos(p_uid) f
     WHERE NOT EXISTS (SELECT 1 FROM public.viagem_pedidos vp
                        WHERE vp.order_id = f.id AND vp.driver_uid = p_uid)
     ORDER BY f.aceite, f.id
  LOOP
    SELECT COALESCE(array_agg(vp.letra), '{}') INTO v_usadas
      FROM public.viagem_pedidos vp
      JOIN public._fila_pedidos_ativos(p_uid) f ON f.id = vp.order_id
     WHERE vp.driver_uid = p_uid;
    FOR i IN 1..array_length(v_letras, 1) LOOP
      EXIT WHEN NOT (v_letras[i] = ANY (v_usadas));
    END LOOP;
    INSERT INTO public.viagem_pedidos (order_id, driver_uid, letra, cor, atribuido_em)
    VALUES (r.id, p_uid, v_letras[i], v_cores[i], now())
    ON CONFLICT (order_id) DO UPDATE
      SET driver_uid = EXCLUDED.driver_uid, letra = EXCLUDED.letra,
          cor = EXCLUDED.cor, atribuido_em = now();
  END LOOP;
END $$;

-- Os pedidos ativos do estafeta com tudo o que a viagem precisa.
CREATE OR REPLACE FUNCTION public._viagem_pedidos(p_uid uuid)
RETURNS TABLE(order_id text, status text, service_type text, restaurant_id text,
              aceite timestamptz, classe integer, recolhido boolean,
              letra text, cor text, cliente text, codigo text, loja text,
              compra boolean, compra_feita boolean,
              r_lat double precision, r_lng double precision, r_morada text,
              e_lat double precision, e_lng double precision, e_morada text,
              prazo timestamptz, agendado_para timestamptz,
              precisa_codigo boolean, itens_resumo text, itens_qtd integer)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public AS $$
  SELECT f.id, f.status, f.service_type, f.restaurant_id, f.aceite, f.classe, f.recolhido,
         vp.letra, vp.cor,
         COALESCE(NULLIF(btrim(o.customer_name), ''), 'Cliente'),
         '#' || upper(left(replace(o.id, '-', ''), 4)),
         COALESCE(NULLIF(btrim(o.vendor_name), ''), CASE WHEN f.service_type = 'errand' THEN 'Favor' END),
         (NOT COALESCE(o.is_partner_store, false) AND f.service_type IN ('storeShopping', 'restaurant')),
         COALESCE(o.is_purchase_finalized, false),
         CASE WHEN f.service_type = 'errand' THEN COALESCE(o.errand_location_lat, o.pickup_lat::double precision)
              ELSE o.pickup_lat::double precision END,
         CASE WHEN f.service_type = 'errand' THEN COALESCE(o.errand_location_lng, o.pickup_lng::double precision)
              ELSE o.pickup_lng::double precision END,
         CASE WHEN f.service_type = 'errand' THEN COALESCE(o.errand_location, o.pickup_address)
              ELSE o.pickup_address END,
         o.dropoff_lat::double precision, o.dropoff_lng::double precision, o.dropoff_address,
         COALESCE(o.scheduled_for, o.created_at)
           + make_interval(mins => public._viagem_cfg('viagem_prazo_entrega_min', 45)::int),
         CASE WHEN o.scheduled_for > now() + interval '30 minutes' THEN o.scheduled_for END,
         COALESCE(public.order_precisa_codigo(o.id), true),
         public._viagem_itens_resumo(o.items),
         CASE WHEN jsonb_typeof(o.items) = 'array' THEN jsonb_array_length(o.items) ELSE 0 END
    FROM public._fila_pedidos_ativos(p_uid) f
    JOIN public.orders o ON o.id = f.id
    LEFT JOIN public.viagem_pedidos vp ON vp.order_id = f.id AND vp.driver_uid = p_uid;
$$;

-- A melhor ordem de N pontos a partir de um ponto (força bruta até 5, depois o
-- mais perto a seguir). p_fixa = a ordem dada. Devolve {ordem:[1..n], segundos}.
CREATE OR REPLACE FUNCTION public._viagem_melhor(p_lat double precision, p_lng double precision,
                                                p_casas integer, p_pts jsonb,
                                                p_fixa boolean DEFAULT false)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = public AS $$
DECLARE
  n int := COALESCE(jsonb_array_length(p_pts), 0);
  ini int[]; m int[];
  i int; j int; k int; s int;
  v_perm int[]; v_best int[]; v_custo int; v_best_c int;
  v_livres int[]; v_cur int; v_min int; v_pick int;
BEGIN
  IF n = 0 THEN RETURN jsonb_build_object('ordem', '[]'::jsonb, 'segundos', 0); END IF;
  ini := array_fill(0, ARRAY[n]); m := array_fill(0, ARRAY[n * n]);
  FOR i IN 1..n LOOP
    SELECT x.segundos INTO s FROM public._viagem_segundos(p_lat, p_lng,
      (p_pts->(i-1)->>'lat')::double precision, (p_pts->(i-1)->>'lng')::double precision, p_casas) x;
    ini[i] := s;
    FOR j IN 1..n LOOP
      IF i <> j THEN
        SELECT x.segundos INTO s FROM public._viagem_segundos(
          (p_pts->(i-1)->>'lat')::double precision, (p_pts->(i-1)->>'lng')::double precision,
          (p_pts->(j-1)->>'lat')::double precision, (p_pts->(j-1)->>'lng')::double precision, 4) x;
        m[(i-1) * n + j] := s;
      END IF;
    END LOOP;
  END LOOP;

  IF p_fixa OR n = 1 THEN
    v_best := ARRAY(SELECT generate_series(1, n));
  ELSIF n <= 5 THEN
    FOR v_perm IN
      WITH RECURSIVE p(o) AS (
        SELECT ARRAY[g] FROM generate_series(1, n) g
        UNION ALL
        SELECT p.o || g FROM p, generate_series(1, n) g
         WHERE NOT (g = ANY (p.o)) AND cardinality(p.o) < n)
      SELECT o FROM p WHERE cardinality(o) = n ORDER BY o
    LOOP
      v_custo := ini[v_perm[1]];
      FOR k IN 2..n LOOP v_custo := v_custo + m[(v_perm[k-1]-1) * n + v_perm[k]]; END LOOP;
      IF v_best_c IS NULL OR v_custo < v_best_c THEN v_best_c := v_custo; v_best := v_perm; END IF;
    END LOOP;
  ELSE
    v_livres := ARRAY(SELECT generate_series(1, n)); v_best := '{}'; v_cur := NULL;
    WHILE cardinality(v_livres) > 0 LOOP
      v_min := NULL;
      FOREACH k IN ARRAY v_livres LOOP
        s := CASE WHEN v_cur IS NULL THEN ini[k] ELSE m[(v_cur-1) * n + k] END;
        IF v_min IS NULL OR s < v_min THEN v_min := s; v_pick := k; END IF;
      END LOOP;
      v_best := v_best || v_pick; v_cur := v_pick; v_livres := array_remove(v_livres, v_pick);
    END LOOP;
  END IF;

  v_custo := ini[v_best[1]];
  FOR k IN 2..n LOOP v_custo := v_custo + m[(v_best[k-1]-1) * n + v_best[k]]; END LOOP;
  RETURN jsonb_build_object('ordem', to_jsonb(v_best), 'segundos', v_custo);
END $$;

-- Reordena um array jsonb de paragens pela ordem [1..n] devolvida por _viagem_melhor.
CREATE OR REPLACE FUNCTION public._viagem_aplicar(p_stops jsonb, p_ordem jsonb)
RETURNS jsonb LANGUAGE sql IMMUTABLE AS $$
  SELECT COALESCE(jsonb_agg(p_stops->((o.v)::int - 1) ORDER BY o.ord), '[]'::jsonb)
    FROM jsonb_array_elements_text(COALESCE(p_ordem, '[]'::jsonb)) WITH ORDINALITY AS o(v, ord);
$$;

-- 4. A VIAGEM ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public._viagem_calcular(p_uid uuid, p_gravar boolean DEFAULT true)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = public AS $$
DECLARE
  v_tol    int := public._viagem_cfg('viagem_atraso_tolerancia_min', 5)::int;
  v_max    int := public._viagem_cfg('viagem_max_pedidos', 3)::int;
  v_longe  int := public._viagem_cfg('viagem_aviso_longe_m', 150)::int;
  v_dlat double precision; v_dlng double precision;
  v_ped    jsonb;            -- order_id -> dados do pedido
  v_stops  jsonb;            -- todas as paragens por fazer (sem ordem)
  v_est    public.viagem_estado%ROWTYPE;
  v_atual  text;
  v_decidido text := 'sistema';
  v_ordem_por text := 'sistema';
  v_regra  text := 'estrada';
  v_atual_stop jsonb;
  v_urg jsonb; v_pick jsonb; v_entr jsonb; v_entr_rec jsonb; v_entr_resto jsonb;
  v_agend jsonb; v_normal jsonb;
  v_lat double precision; v_lng double precision; v_casas int;
  v_res jsonb; v_res2 jsonb; v_planA jsonb; v_planB jsonb; v_meio jsonb;
  v_atrasado_primeiro boolean := false;
  v_final  jsonb := '[]'::jsonb;
  v_out    jsonb := '[]'::jsonb;
  v_falta  jsonb := '[]'::jsonb;
  s jsonb; v_ped_stop jsonb; v_oid text;
  v_t timestamptz := now(); v_seg int; v_est_flag boolean; v_servico int;
  v_plat double precision; v_plng double precision; v_pcasas int;
  v_ord int := 0;
  v_ok boolean;
  v_chaves text[];
  v_n_ped int;
BEGIN
  IF p_uid IS NULL THEN RETURN jsonb_build_object('ok', false, 'erro', 'sem_estafeta'); END IF;
  PERFORM public._viagem_letras(p_uid);

  SELECT d.lat, d.lng INTO v_dlat, v_dlng FROM public.drivers d
   WHERE d.user_id = p_uid ORDER BY d.updated_at DESC NULLS LAST LIMIT 1;

  SELECT COALESCE(jsonb_object_agg(p.order_id, to_jsonb(p)), '{}'::jsonb), count(*)
    INTO v_ped, v_n_ped
    FROM public._viagem_pedidos(p_uid) p;

  IF v_n_ped = 0 THEN
    IF p_gravar THEN
      UPDATE public.viagem_estado SET paragem_atual = NULL, ordem_admin = NULL,
             decidido_por = 'sistema', atualizado_em = now()
       WHERE driver_uid = p_uid AND paragem_atual IS NOT NULL;
    END IF;
    RETURN jsonb_build_object('ok', true, 'driver_uid', p_uid, 'paragens', '[]'::jsonb,
      'pedidos', '[]'::jsonb, 'total_paragens', 0, 'atual', NULL, 'calculado_em', now(),
      'aviso_longe_m', v_longe, 'max_pedidos', v_max);
  END IF;

  -- Paragens por fazer. grupo: nucleo | urgente | normal | agendado.
  SELECT COALESCE(jsonb_agg(x ORDER BY x.primeiro_aceite, x.chave), '[]'::jsonb) INTO v_stops FROM (
    SELECT CASE WHEN bool_or(p.service_type = 'errand') THEN 'F:' || min(p.order_id)
                ELSE 'R:' || COALESCE(min(p.restaurant_id), min(p.order_id)) END AS chave,
           CASE WHEN bool_or(p.service_type = 'errand') THEN 'favor'
                WHEN bool_or(p.compra) THEN 'compra' ELSE 'recolha' END AS tipo,
           min(p.loja) AS loja, min(p.r_morada) AS morada,
           avg(p.r_lat) AS lat, avg(p.r_lng) AS lng,
           jsonb_agg(p.order_id ORDER BY p.aceite, p.order_id) AS pedidos,
           min(p.aceite) AS primeiro_aceite,
           CASE WHEN bool_or(p.classe = 1) THEN 'urgente'
                WHEN bool_or(p.classe = 3) THEN 'normal'
                WHEN bool_and(p.agendado_para IS NOT NULL) THEN 'agendado'
                ELSE 'nucleo' END AS grupo,
           min(p.agendado_para) AS agendado_para,
           false AS recolhido
      FROM public._viagem_pedidos(p_uid) p
     WHERE NOT p.recolhido
     GROUP BY CASE WHEN p.service_type = 'errand' THEN 'F:' || p.order_id
                   ELSE 'R:' || COALESCE(p.restaurant_id, p.order_id) END
    UNION ALL
    SELECT 'E:' || p.order_id, 'entrega', p.loja, p.e_morada, p.e_lat, p.e_lng,
           jsonb_build_array(p.order_id), p.aceite,
           CASE WHEN p.classe = 1 THEN 'urgente' WHEN p.classe = 3 THEN 'normal'
                WHEN p.agendado_para IS NOT NULL THEN 'agendado' ELSE 'nucleo' END,
           p.agendado_para, p.recolhido
      FROM public._viagem_pedidos(p_uid) p
  ) x;

  -- Paragem atual guardada (nunca muda sozinha enquanto existir).
  SELECT * INTO v_est FROM public.viagem_estado WHERE driver_uid = p_uid;
  IF v_est.paragem_atual IS NOT NULL AND EXISTS (
       SELECT 1 FROM jsonb_array_elements(v_stops) e WHERE e->>'chave' = v_est.paragem_atual) THEN
    v_atual := v_est.paragem_atual;
    v_decidido := v_est.decidido_por;
  END IF;
  SELECT e INTO v_atual_stop FROM jsonb_array_elements(v_stops) e WHERE e->>'chave' = v_atual;

  -- Ponto de partida do resto: a paragem atual, senão o estafeta.
  IF v_atual_stop IS NOT NULL THEN
    v_lat := (v_atual_stop->>'lat')::double precision; v_lng := (v_atual_stop->>'lng')::double precision; v_casas := 4;
  ELSE
    v_lat := v_dlat; v_lng := v_dlng; v_casas := 3;
  END IF;

  -- Favor urgente logo a seguir (recolha antes da entrega, pela aceitação).
  SELECT COALESCE(jsonb_agg(e ORDER BY (e->>'primeiro_aceite')::timestamptz,
                             CASE WHEN e->>'tipo' = 'entrega' THEN 1 ELSE 0 END), '[]'::jsonb)
    INTO v_urg FROM jsonb_array_elements(v_stops) e
   WHERE e->>'grupo' = 'urgente' AND e->>'chave' IS DISTINCT FROM v_atual;
  IF jsonb_array_length(v_urg) > 0 THEN
    v_lat := (v_urg->-1->>'lat')::double precision; v_lng := (v_urg->-1->>'lng')::double precision; v_casas := 4;
  END IF;

  -- Núcleo: recolhas e entregas.
  SELECT COALESCE(jsonb_agg(e ORDER BY e->>'chave'), '[]'::jsonb) INTO v_pick
    FROM jsonb_array_elements(v_stops) e
   WHERE e->>'grupo' = 'nucleo' AND e->>'tipo' <> 'entrega' AND e->>'chave' IS DISTINCT FROM v_atual;
  SELECT COALESCE(jsonb_agg(e ORDER BY (e->>'primeiro_aceite')::timestamptz, e->>'chave'), '[]'::jsonb) INTO v_entr
    FROM jsonb_array_elements(v_stops) e
   WHERE e->>'grupo' = 'nucleo' AND e->>'tipo' = 'entrega' AND e->>'chave' IS DISTINCT FROM v_atual;

  -- Regra 3: o primeiro aceite (de todos os pedidos normais) já atrasado?
  SELECT now() > (p.value->>'prazo')::timestamptz + make_interval(mins => v_tol)
    INTO v_atrasado_primeiro
    FROM jsonb_each(v_ped) p
   WHERE (p.value->>'classe')::int = 2
   ORDER BY (p.value->>'aceite')::timestamptz, p.key LIMIT 1;
  v_atrasado_primeiro := COALESCE(v_atrasado_primeiro, false);
  IF v_atrasado_primeiro THEN v_regra := 'aceitacao'; END IF;

  -- Plano A: recolhas (menos tempo) e depois entregas.
  v_res := public._viagem_melhor(v_lat, v_lng, v_casas, v_pick, false);
  v_planA := public._viagem_aplicar(v_pick, v_res->'ordem');
  IF jsonb_array_length(v_planA) > 0 THEN
    v_plat := (v_planA->-1->>'lat')::double precision; v_plng := (v_planA->-1->>'lng')::double precision; v_pcasas := 4;
  ELSE
    v_plat := v_lat; v_plng := v_lng; v_pcasas := v_casas;
  END IF;
  v_res2 := public._viagem_melhor(v_plat, v_plng, v_pcasas, v_entr, v_atrasado_primeiro);
  v_planA := v_planA || public._viagem_aplicar(v_entr, v_res2->'ordem');

  -- Guarda (regra 5): comida já recolhida nunca passa do prazo por uma recolha nova.
  SELECT COALESCE(jsonb_agg(e ORDER BY (e->>'primeiro_aceite')::timestamptz), '[]'::jsonb) INTO v_entr_rec
    FROM jsonb_array_elements(v_entr) e WHERE (e->>'recolhido')::boolean;
  IF jsonb_array_length(v_pick) > 0 AND jsonb_array_length(v_entr_rec) > 0 THEN
    v_t := now(); v_ok := true;
    v_plat := v_lat; v_plng := v_lng; v_pcasas := v_casas;
    FOR s IN SELECT value FROM jsonb_array_elements(v_planA) LOOP
      SELECT x.segundos INTO v_seg FROM public._viagem_segundos(v_plat, v_plng,
        (s->>'lat')::double precision, (s->>'lng')::double precision, v_pcasas) x;
      v_t := v_t + make_interval(secs => v_seg
               + CASE s->>'tipo' WHEN 'compra' THEN 600 WHEN 'entrega' THEN 120 ELSE 180 END);
      IF s->>'tipo' = 'entrega' AND (s->>'recolhido')::boolean
         AND v_t > (v_ped->(s->'pedidos'->>0)->>'prazo')::timestamptz THEN
        v_ok := false;
      END IF;
      v_plat := (s->>'lat')::double precision; v_plng := (s->>'lng')::double precision; v_pcasas := 4;
    END LOOP;
    IF NOT v_ok THEN
      v_regra := 'guarda_recolhido';
      v_res := public._viagem_melhor(v_lat, v_lng, v_casas, v_entr_rec, v_atrasado_primeiro);
      v_planB := public._viagem_aplicar(v_entr_rec, v_res->'ordem');
      v_plat := (v_planB->-1->>'lat')::double precision; v_plng := (v_planB->-1->>'lng')::double precision;
      v_res := public._viagem_melhor(v_plat, v_plng, 4, v_pick, false);
      v_meio := public._viagem_aplicar(v_pick, v_res->'ordem');
      v_planB := v_planB || v_meio;
      SELECT COALESCE(jsonb_agg(e ORDER BY (e->>'primeiro_aceite')::timestamptz), '[]'::jsonb) INTO v_entr_resto
        FROM jsonb_array_elements(v_entr) e WHERE NOT (e->>'recolhido')::boolean;
      v_plat := (v_planB->-1->>'lat')::double precision; v_plng := (v_planB->-1->>'lng')::double precision;
      v_res := public._viagem_melhor(v_plat, v_plng, 4, v_entr_resto, v_atrasado_primeiro);
      v_planA := v_planB || public._viagem_aplicar(v_entr_resto, v_res->'ordem');
    END IF;
  END IF;

  -- Agendados pela hora marcada (recolha e depois entrega); Favor normal no fim.
  SELECT COALESCE(jsonb_agg(e ORDER BY (e->>'agendado_para')::timestamptz,
                             CASE WHEN e->>'tipo' = 'entrega' THEN 1 ELSE 0 END), '[]'::jsonb)
    INTO v_agend FROM jsonb_array_elements(v_stops) e
   WHERE e->>'grupo' = 'agendado' AND e->>'chave' IS DISTINCT FROM v_atual;
  SELECT COALESCE(jsonb_agg(e ORDER BY (e->>'primeiro_aceite')::timestamptz,
                             CASE WHEN e->>'tipo' = 'entrega' THEN 1 ELSE 0 END), '[]'::jsonb)
    INTO v_normal FROM jsonb_array_elements(v_stops) e
   WHERE e->>'grupo' = 'normal' AND e->>'chave' IS DISTINCT FROM v_atual;

  v_final := CASE WHEN v_atual_stop IS NOT NULL THEN jsonb_build_array(v_atual_stop) ELSE '[]'::jsonb END
             || v_urg || v_planA || v_agend || v_normal;

  -- Ordem do painel (admin reordenou): vale se ainda cumprir "recolha antes da entrega".
  IF v_est.ordem_admin IS NOT NULL AND cardinality(v_est.ordem_admin) > 0 THEN
    WITH f AS (
      SELECT e, ord,
             COALESCE(array_position(v_est.ordem_admin, e->>'chave'), 1000 + ord::int) AS pos
        FROM jsonb_array_elements(v_final) WITH ORDINALITY AS t(e, ord)
    )
    SELECT jsonb_agg(f.e ORDER BY (f.e->>'chave' = v_atual) DESC, f.pos) INTO v_res FROM f;
    v_ok := true; v_chaves := '{}';
    FOR s IN SELECT value FROM jsonb_array_elements(v_res) LOOP
      IF s->>'tipo' = 'entrega' AND NOT (s->>'recolhido')::boolean THEN
        IF NOT EXISTS (SELECT 1 FROM jsonb_array_elements(v_res) r2
                        WHERE r2->>'tipo' <> 'entrega'
                          AND r2->'pedidos' ? (s->'pedidos'->>0)
                          AND r2->>'chave' = ANY (v_chaves)) THEN
          v_ok := false;
        END IF;
      END IF;
      v_chaves := v_chaves || (s->>'chave');
    END LOOP;
    IF v_ok THEN v_final := v_res; v_ordem_por := 'admin'; v_regra := 'admin'; END IF;
  END IF;

  IF v_atual IS NULL THEN
    v_atual := v_final->0->>'chave';
    v_decidido := 'sistema';
  END IF;

  -- ETA, tempos e detalhe de cada paragem.
  v_t := now(); v_plat := v_dlat; v_plng := v_dlng; v_pcasas := 3;
  FOR s IN SELECT value FROM jsonb_array_elements(v_final) LOOP
    v_ord := v_ord + 1;
    SELECT x.segundos, x.estimado INTO v_seg, v_est_flag FROM public._viagem_segundos(v_plat, v_plng,
      (s->>'lat')::double precision, (s->>'lng')::double precision, v_pcasas) x;
    IF v_est_flag AND v_plat IS NOT NULL AND (s->>'lat') IS NOT NULL THEN
      v_falta := v_falta || jsonb_build_array(jsonb_build_object(
        'o', jsonb_build_array(v_plat, v_plng), 'oc', v_pcasas,
        'd', jsonb_build_array((s->>'lat')::double precision, (s->>'lng')::double precision)));
    END IF;
    v_servico := CASE s->>'tipo' WHEN 'compra' THEN 600 WHEN 'entrega' THEN 120 ELSE 180 END;
    v_t := v_t + make_interval(secs => v_seg);
    SELECT COALESCE(jsonb_agg(
             (v_ped->x.oid) - 'r_lat' - 'r_lng' - 'e_lat' - 'e_lng' - 'classe' - 'aceite'
             || jsonb_build_object(
                  'atrasado', now() > ((v_ped->x.oid->>'prazo')::timestamptz + make_interval(mins => v_tol)))
             ORDER BY x.ord), '[]'::jsonb)
      INTO v_ped_stop
      FROM jsonb_array_elements_text(s->'pedidos') WITH ORDINALITY AS x(oid, ord);
    v_out := v_out || jsonb_build_array(jsonb_build_object(
      'ordem', v_ord,
      'chave', s->>'chave',
      'tipo', s->>'tipo',
      'grupo', s->>'grupo',
      'atual', (s->>'chave') = v_atual,
      'loja', s->>'loja',
      'morada', s->>'morada',
      'lat', (s->>'lat')::double precision,
      'lng', (s->>'lng')::double precision,
      'segundos', v_seg,
      'tempo_estimado', v_est_flag,
      'eta', v_t,
      'pedidos', v_ped_stop));
    v_t := v_t + make_interval(secs => v_servico);
    v_plat := (s->>'lat')::double precision; v_plng := (s->>'lng')::double precision; v_pcasas := 4;
  END LOOP;

  IF p_gravar THEN
    INSERT INTO public.viagem_estado (driver_uid, paragem_atual, decidido_por, atualizado_em)
    VALUES (p_uid, v_atual, v_decidido, now())
    ON CONFLICT (driver_uid) DO UPDATE
      SET paragem_atual = EXCLUDED.paragem_atual,
          decidido_por = EXCLUDED.decidido_por,
          atualizado_em = now()
      WHERE public.viagem_estado.paragem_atual IS DISTINCT FROM EXCLUDED.paragem_atual;
    -- Gémea: o em curso da fila = o primeiro pedido da paragem atual.
    v_oid := (SELECT e->'pedidos'->>0 FROM jsonb_array_elements(v_final) e WHERE e->>'chave' = v_atual);
    IF v_oid IS NOT NULL THEN
      INSERT INTO public.estafeta_pedido_em_curso (driver_uid, order_id, desde)
      VALUES (p_uid, v_oid, now())
      ON CONFLICT (driver_uid) DO UPDATE SET order_id = EXCLUDED.order_id, desde = now()
        WHERE public.estafeta_pedido_em_curso.order_id IS DISTINCT FROM EXCLUDED.order_id;
    END IF;
  END IF;

  RETURN jsonb_build_object(
    'ok', true,
    'driver_uid', p_uid,
    'paragens', v_out,
    'total_paragens', jsonb_array_length(v_out),
    'atual', v_atual,
    'decidido_por', v_decidido,
    'ordem_por', v_ordem_por,
    'regra', v_regra,
    'pedidos', (SELECT COALESCE(jsonb_agg(jsonb_build_object(
                   'order_id', p.key, 'letra', p.value->>'letra', 'cor', p.value->>'cor',
                   'cliente', p.value->>'cliente', 'codigo', p.value->>'codigo',
                   'status', p.value->>'status') ORDER BY p.value->>'letra'), '[]'::jsonb)
                  FROM jsonb_each(v_ped) p),
    'acima_do_maximo', v_n_ped > v_max,
    'max_pedidos', v_max,
    'aviso_longe_m', v_longe,
    'tolerancia_min', v_tol,
    'estafeta_lat', v_dlat, 'estafeta_lng', v_dlng,
    'tempos_em_falta', v_falta,
    'calculado_em', now());
END $$;

-- 5. RPCs do estafeta ----------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.viagem_do_estafeta()
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = public AS $$
BEGIN
  IF auth.uid() IS NULL THEN RETURN jsonb_build_object('ok', false, 'erro', 'auth_required'); END IF;
  RETURN public._viagem_calcular(auth.uid(), true);
END $$;

CREATE OR REPLACE FUNCTION public.viagem_escolher_paragem(p_paragem text)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = public AS $$
DECLARE
  v_uid uuid := auth.uid();
  v jsonb; s jsonb;
BEGIN
  IF v_uid IS NULL THEN RETURN jsonb_build_object('ok', false, 'erro', 'auth_required'); END IF;
  v := public._viagem_calcular(v_uid, false);
  SELECT e INTO s FROM jsonb_array_elements(v->'paragens') e WHERE e->>'chave' = p_paragem;
  IF s IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'erro', 'paragem_inexistente',
      'mensagem', 'Esta paragem já não existe. A lista foi atualizada.');
  END IF;
  IF s->>'tipo' = 'entrega' AND NOT EXISTS (
       SELECT 1 FROM jsonb_array_elements(s->'pedidos') p WHERE (p->>'recolhido')::boolean) THEN
    RETURN jsonb_build_object('ok', false, 'erro', 'recolha_primeiro',
      'mensagem', 'Primeiro tens de recolher o pedido ' || COALESCE(s->'pedidos'->0->>'letra', '') || '.');
  END IF;
  INSERT INTO public.viagem_estado (driver_uid, paragem_atual, decidido_por, atualizado_em)
  VALUES (v_uid, p_paragem, 'estafeta', now())
  ON CONFLICT (driver_uid) DO UPDATE
    SET paragem_atual = EXCLUDED.paragem_atual, decidido_por = 'estafeta', atualizado_em = now();
  INSERT INTO public.viagem_escolhas (driver_uid, paragem, decidido_por, quem, detalhe)
  VALUES (v_uid, p_paragem, 'estafeta', v_uid,
          jsonb_build_object('antes', v->>'atual', 'tipo', s->>'tipo'));
  RETURN public._viagem_calcular(v_uid, true);
END $$;

-- Código falhou 2 vezes: entrega sem código COM foto da entrega, registada no painel.
CREATE OR REPLACE FUNCTION public.estafeta_entregar_sem_codigo(p_order_id text, p_motivo text DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = public AS $$
DECLARE
  v_uid uuid := auth.uid();
  o record; v_falhas int; v_res jsonb;
BEGIN
  IF v_uid IS NULL THEN RETURN jsonb_build_object('ok', false, 'erro', 'auth_required'); END IF;
  SELECT id, status, assigned_driver_id, foto_entrega_url INTO o FROM public.orders WHERE id = p_order_id;
  IF NOT FOUND OR public._estafeta_uid_de(o.assigned_driver_id) IS DISTINCT FROM v_uid THEN
    RETURN jsonb_build_object('ok', false, 'erro', 'not_your_order');
  END IF;
  SELECT count(*) INTO v_falhas FROM public.delivery_pin_attempts
   WHERE order_id = p_order_id AND pin_ok = false;
  IF v_falhas < 2 THEN
    RETURN jsonb_build_object('ok', false, 'erro', 'tenta_o_codigo',
      'mensagem', 'Pede o código ao cliente. Só depois de 2 tentativas erradas podes entregar sem código.');
  END IF;
  IF o.foto_entrega_url IS NULL OR btrim(o.foto_entrega_url) = '' THEN
    RETURN jsonb_build_object('ok', false, 'erro', 'falta_foto',
      'mensagem', 'Tira primeiro a foto da entrega.');
  END IF;
  v_res := public._entregue_sem_codigo(p_order_id,
             COALESCE(NULLIF(btrim(p_motivo), ''), 'Código falhou ' || v_falhas || ' vezes; entregue com foto pelo estafeta'),
             'estafeta', v_uid, NULL);
  RETURN v_res || jsonb_build_object('erro', v_res->>'error');
END $$;

-- 6. Talão: este talão é mesmo deste pedido? (Bloco 3) -----------------------------
-- p_linhas = nomes lidos no talão (texto). Compara com os itens de TODOS os
-- pedidos da viagem ainda por comprar e devolve a pontuação de cada um.
CREATE OR REPLACE FUNCTION public.viagem_talao_comparar(p_order_id text, p_linhas jsonb)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = public, extensions AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_res jsonb; v_melhor jsonb; v_este jsonb;
BEGIN
  IF v_uid IS NULL THEN RETURN jsonb_build_object('ok', false, 'erro', 'auth_required'); END IF;
  IF NOT EXISTS (SELECT 1 FROM public._fila_pedidos_ativos(v_uid) f WHERE f.id = p_order_id) THEN
    RETURN jsonb_build_object('ok', false, 'erro', 'not_your_order');
  END IF;
  WITH linhas AS (
    SELECT public._talao_norm(l #>> '{}') AS t
      FROM jsonb_array_elements(CASE WHEN jsonb_typeof(p_linhas) = 'array' THEN p_linhas ELSE '[]'::jsonb END) l
     WHERE length(btrim(l #>> '{}')) > 1
  ), cand AS (
    SELECT p.order_id, p.letra, p.cliente, p.itens_resumo, o.items
      FROM public._viagem_pedidos(v_uid) p JOIN public.orders o ON o.id = p.order_id
     WHERE p.compra AND NOT p.compra_feita
  ), itens AS (
    SELECT c.order_id, public._talao_norm(i->>'name') AS nome
      FROM cand c, jsonb_array_elements(CASE WHEN jsonb_typeof(c.items) = 'array' THEN c.items ELSE '[]'::jsonb END) i
     WHERE COALESCE(i->>'purchaseStatus', '') <> 'unavailable'
  ), pont AS (
    SELECT it.order_id,
           avg(COALESCE((SELECT max(extensions.word_similarity(it.nome, l.t)) FROM linhas l), 0)) AS pontos
      FROM itens it GROUP BY it.order_id
  )
  SELECT COALESCE(jsonb_agg(jsonb_build_object('order_id', c.order_id, 'letra', c.letra,
           'cliente', c.cliente, 'itens_resumo', c.itens_resumo,
           'pontos', round(COALESCE(pt.pontos, 0)::numeric, 3))
           ORDER BY COALESCE(pt.pontos, 0) DESC), '[]'::jsonb)
    INTO v_res FROM cand c LEFT JOIN pont pt ON pt.order_id = c.order_id;
  v_melhor := v_res->0;
  SELECT e INTO v_este FROM jsonb_array_elements(v_res) e WHERE e->>'order_id' = p_order_id;
  RETURN jsonb_build_object('ok', true, 'pedidos', v_res,
    'melhor', v_melhor,
    -- outro pedido bate claramente melhor (e este bate mal)
    'parece_de_outro', v_melhor IS NOT NULL AND v_melhor->>'order_id' <> p_order_id
                       AND (v_melhor->>'pontos')::numeric >= 0.5
                       AND (v_melhor->>'pontos')::numeric - COALESCE((v_este->>'pontos')::numeric, 0) >= 0.25);
END $$;

-- Trava (Bloco 3): compra não-parceira não sai da loja sem o valor pago na loja.
CREATE OR REPLACE FUNCTION public.trg_exige_valor_compra_antes_de_sair()
RETURNS trigger LANGUAGE plpgsql SET search_path = public AS $$
BEGIN
  IF NEW.status IN ('pickedUp', 'onTheWay')
     AND OLD.status IS DISTINCT FROM NEW.status
     AND COALESCE(OLD.status, '') NOT IN ('pickedUp', 'onTheWay')
     AND COALESCE(NEW.purchase_flow_version, 1) = 2
     AND NEW.service_type IN ('storeShopping', 'restaurant')
     AND NOT COALESCE(NEW.is_partner_store, false)
     AND NEW.final_purchase_value IS NULL THEN
    RAISE EXCEPTION 'Falta o talão deste pedido (o valor pago na loja). Faz o talão antes de seguir para a entrega.'
      USING ERRCODE = 'P0001', HINT = 'talao_em_falta';
  END IF;
  RETURN NEW;
END $$;

CREATE OR REPLACE TRIGGER trg_exige_valor_compra_antes_de_sair
  BEFORE UPDATE OF status ON public.orders
  FOR EACH ROW EXECUTE FUNCTION public.trg_exige_valor_compra_antes_de_sair();

-- 7. Cliente e parceiro (Bloco 4) -----------------------------------------------------
CREATE OR REPLACE FUNCTION public.cliente_viagem_do_pedido(p_order_id text)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = public AS $$
DECLARE
  o record; v_drv uuid; v jsonb; v_minha jsonb; v_ordem int;
BEGIN
  IF auth.uid() IS NULL THEN RETURN jsonb_build_object('ok', false, 'erro', 'auth_required'); END IF;
  SELECT id, user_id, status, assigned_driver_id INTO o FROM public.orders WHERE id = p_order_id;
  IF NOT FOUND OR o.user_id IS DISTINCT FROM auth.uid() THEN
    RETURN jsonb_build_object('ok', false, 'erro', 'not_your_order');
  END IF;
  IF o.status NOT IN ('driverAccepted', 'pickedUp', 'onTheWay') THEN
    RETURN jsonb_build_object('ok', true, 'ativo', false);
  END IF;
  v_drv := public._estafeta_uid_de(o.assigned_driver_id);
  IF v_drv IS NULL THEN RETURN jsonb_build_object('ok', true, 'ativo', false); END IF;
  v := public._viagem_calcular(v_drv, false);
  SELECT e INTO v_minha FROM jsonb_array_elements(v->'paragens') e WHERE e->>'chave' = 'E:' || p_order_id;
  IF v_minha IS NULL THEN RETURN jsonb_build_object('ok', true, 'ativo', false); END IF;
  v_ordem := (v_minha->>'ordem')::int;
  RETURN jsonb_build_object('ok', true, 'ativo', true,
    'entregas_antes', (SELECT count(*) FROM jsonb_array_elements(v->'paragens') e
                        WHERE e->>'tipo' = 'entrega' AND (e->>'ordem')::int < v_ordem),
    'paragens_antes', v_ordem - 1,
    'eta', v_minha->>'eta',
    'tempo_estimado', (v_minha->>'tempo_estimado')::boolean,
    'letra', v_minha->'pedidos'->0->>'letra');
END $$;

CREATE OR REPLACE FUNCTION public.parceiro_viagem_do_pedido(p_order_id text)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = public AS $$
DECLARE
  o record; v_drv uuid; v_res jsonb;
BEGIN
  IF auth.uid() IS NULL THEN RETURN jsonb_build_object('ok', false, 'erro', 'auth_required'); END IF;
  IF NOT (public._partner_owns_order(p_order_id, auth.uid()) OR public.is_admin()) THEN
    RETURN jsonb_build_object('ok', false, 'erro', 'forbidden');
  END IF;
  SELECT id, restaurant_id, assigned_driver_id INTO o FROM public.orders WHERE id = p_order_id;
  v_drv := public._estafeta_uid_de(o.assigned_driver_id);
  IF v_drv IS NULL OR o.restaurant_id IS NULL THEN
    RETURN jsonb_build_object('ok', true, 'pedidos', '[]'::jsonb);
  END IF;
  PERFORM public._viagem_letras(v_drv);
  SELECT COALESCE(jsonb_agg(jsonb_build_object(
           'order_id', p.order_id, 'letra', p.letra, 'cor', p.cor,
           'cliente', split_part(p.cliente, ' ', 1), 'codigo', p.codigo,
           'recolhido', p.recolhido) ORDER BY p.letra), '[]'::jsonb)
    INTO v_res
    FROM public._viagem_pedidos(v_drv) p
   WHERE p.restaurant_id = o.restaurant_id;
  RETURN jsonb_build_object('ok', true, 'pedidos', v_res);
END $$;

-- 8. Painel admin (Bloco 4) ------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.admin_viagens_estafetas()
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = public AS $$
DECLARE v_res jsonb;
BEGIN
  IF NOT public.is_admin() THEN RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501'; END IF;
  WITH uids AS (
    SELECT DISTINCT public._estafeta_uid_de(o.assigned_driver_id) AS uid
      FROM public.orders o
     WHERE o.status IN ('driverAccepted', 'pickedUp', 'onTheWay')
       AND o.assigned_driver_id IS NOT NULL
  )
  SELECT COALESCE(jsonb_agg(jsonb_build_object(
           'driver_uid', u.uid,
           'nome', (SELECT d.name FROM public.drivers d WHERE d.user_id = u.uid
                     ORDER BY d.updated_at DESC NULLS LAST LIMIT 1),
           'escolhas', (SELECT COALESCE(jsonb_agg(jsonb_build_object('paragem', e.paragem,
                          'decidido_por', e.decidido_por, 'em', e.em) ORDER BY e.em DESC), '[]'::jsonb)
                          FROM (SELECT * FROM public.viagem_escolhas x WHERE x.driver_uid = u.uid
                                 ORDER BY x.em DESC LIMIT 5) e),
           'viagem', public._viagem_calcular(u.uid, false))), '[]'::jsonb)
    INTO v_res FROM uids u WHERE u.uid IS NOT NULL;
  RETURN jsonb_build_object('ok', true, 'estafetas', v_res,
    'definicoes', jsonb_build_object(
      'viagem_atraso_tolerancia_min', public._viagem_cfg('viagem_atraso_tolerancia_min', 5),
      'viagem_max_pedidos', public._viagem_cfg('viagem_max_pedidos', 3),
      'viagem_aviso_longe_m', public._viagem_cfg('viagem_aviso_longe_m', 150),
      'viagem_prazo_entrega_min', public._viagem_cfg('viagem_prazo_entrega_min', 45)));
END $$;

CREATE OR REPLACE FUNCTION public.admin_viagem_reordenar(p_driver uuid, p_chaves text[])
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = public AS $$
DECLARE v jsonb; v_ok boolean := true; s jsonb; v_vistas text[] := '{}';
BEGIN
  IF NOT public.is_admin() THEN RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501'; END IF;
  IF p_chaves IS NULL OR cardinality(p_chaves) = 0 THEN
    RETURN jsonb_build_object('ok', false, 'erro', 'ordem_vazia');
  END IF;
  v := public._viagem_calcular(p_driver, false);
  FOR s IN SELECT e FROM unnest(p_chaves) WITH ORDINALITY AS c(chave, ord)
            JOIN jsonb_array_elements(v->'paragens') e ON e->>'chave' = c.chave ORDER BY c.ord LOOP
    IF s->>'tipo' = 'entrega' AND NOT COALESCE((s->'pedidos'->0->>'recolhido')::boolean, false)
       AND NOT EXISTS (SELECT 1 FROM jsonb_array_elements(v->'paragens') r,
                                     jsonb_array_elements(r->'pedidos') rp
                        WHERE r->>'tipo' <> 'entrega'
                          AND rp->>'order_id' = s->'pedidos'->0->>'order_id'
                          AND r->>'chave' = ANY (v_vistas)) THEN
      v_ok := false;
    END IF;
    v_vistas := v_vistas || (s->>'chave');
  END LOOP;
  IF NOT v_ok THEN
    RETURN jsonb_build_object('ok', false, 'erro', 'recolha_antes_da_entrega',
      'mensagem', 'A recolha de um pedido tem de vir antes da entrega dele.');
  END IF;
  INSERT INTO public.viagem_estado (driver_uid, paragem_atual, decidido_por, ordem_admin, atualizado_em)
  VALUES (p_driver, p_chaves[1], 'admin', p_chaves, now())
  ON CONFLICT (driver_uid) DO UPDATE
    SET paragem_atual = EXCLUDED.paragem_atual, decidido_por = 'admin',
        ordem_admin = EXCLUDED.ordem_admin, atualizado_em = now();
  INSERT INTO public.viagem_escolhas (driver_uid, paragem, decidido_por, quem, detalhe)
  VALUES (p_driver, p_chaves[1], 'admin', auth.uid(), jsonb_build_object('ordem', to_jsonb(p_chaves)));
  RETURN public._viagem_calcular(p_driver, true);
END $$;

CREATE OR REPLACE FUNCTION public.admin_viagem_ordem_automatica(p_driver uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = public AS $$
BEGIN
  IF NOT public.is_admin() THEN RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501'; END IF;
  UPDATE public.viagem_estado SET paragem_atual = NULL, ordem_admin = NULL,
         decidido_por = 'sistema', atualizado_em = now()
   WHERE driver_uid = p_driver;
  INSERT INTO public.viagem_escolhas (driver_uid, paragem, decidido_por, quem, detalhe)
  VALUES (p_driver, NULL, 'admin', auth.uid(), '{"acao":"ordem_automatica"}'::jsonb);
  RETURN public._viagem_calcular(p_driver, true);
END $$;

-- Só as 4 definições da viagem (não financeiras).
CREATE OR REPLACE FUNCTION public.admin_viagem_guardar_definicao(p_key text, p_valor integer)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = public AS $$
BEGIN
  IF NOT public.is_admin() THEN RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501'; END IF;
  IF p_key NOT IN ('viagem_atraso_tolerancia_min', 'viagem_max_pedidos',
                   'viagem_aviso_longe_m', 'viagem_prazo_entrega_min') THEN
    RETURN jsonb_build_object('ok', false, 'erro', 'definicao_desconhecida');
  END IF;
  IF p_valor IS NULL OR p_valor < 0 OR p_valor > 10000
     OR (p_key = 'viagem_max_pedidos' AND (p_valor < 1 OR p_valor > 8)) THEN
    RETURN jsonb_build_object('ok', false, 'erro', 'valor_invalido');
  END IF;
  UPDATE public.viagem_definicoes SET valor = p_valor, atualizado_em = now(), atualizado_por = auth.uid()
   WHERE chave = p_key;
  INSERT INTO public.admin_audit_log (admin_id, admin_email, action, entity_type, entity_id_text, details)
  VALUES (auth.uid(), auth.jwt()->>'email', 'viagem_definicao', 'viagem_definicoes', p_key,
          jsonb_build_object('valor', p_valor));
  RETURN jsonb_build_object('ok', true, 'key', p_key, 'valor', p_valor);
END $$;

-- 9. Permissões ------------------------------------------------------------------------
REVOKE ALL ON FUNCTION public._viagem_cfg(text, numeric) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public._viagem_segundos(double precision, double precision, double precision, double precision, integer) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public._viagem_letras(uuid) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public._viagem_pedidos(uuid) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public._viagem_melhor(double precision, double precision, integer, jsonb, boolean) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public._viagem_calcular(uuid, boolean) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.viagem_do_estafeta() FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.viagem_escolher_paragem(text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.estafeta_entregar_sem_codigo(text, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.viagem_talao_comparar(text, jsonb) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.cliente_viagem_do_pedido(text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.parceiro_viagem_do_pedido(text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.admin_viagens_estafetas() FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.admin_viagem_reordenar(uuid, text[]) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.admin_viagem_ordem_automatica(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.admin_viagem_guardar_definicao(text, integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.viagem_do_estafeta() TO authenticated;
GRANT EXECUTE ON FUNCTION public.viagem_escolher_paragem(text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.estafeta_entregar_sem_codigo(text, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.viagem_talao_comparar(text, jsonb) TO authenticated;
GRANT EXECUTE ON FUNCTION public.cliente_viagem_do_pedido(text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.parceiro_viagem_do_pedido(text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_viagens_estafetas() TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_viagem_reordenar(uuid, text[]) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_viagem_ordem_automatica(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_viagem_guardar_definicao(text, integer) TO authenticated;
