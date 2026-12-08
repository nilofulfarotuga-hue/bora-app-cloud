-- Regra do Danilo 08/12/2026: prémios do check-in por níveis de pedidos
-- (aplicada em produção pela Claude.ai por MCP a 08/12/2026 ~11:40; cópia fiel do que está no ar,
--  lida de supabase_migrations.schema_migrations, missão checkin-niveis-2026-12-08)
CREATE TABLE IF NOT EXISTS public.bkp_checkin_premios_vales_20261208 AS SELECT * FROM public.checkin_premios_vales;

INSERT INTO public.platform_settings (key, value, description, category)
VALUES ('checkin_niveis_pedidos',
  '{"ativo": true, "dias": 30, "minimo_produtos_cents": 1000, "medio_desde_cents": 650, "grande_desde_cents": 1000, "pedidos_pequeno": 1, "pedidos_medio": 2, "pedidos_grande": 3}'::jsonb,
  'Check-in (regra de 08/12/2026): pedidos entregues e pagos nos últimos N dias, cada um com pelo menos X em produtos e sem contar o pedido em que se usa um prémio, que cada nível de prémio exige. Pequeno = valor abaixo de medio_desde; médio = até grande_desde; grande = grande_desde ou mais. Limpeza/lavagem são sempre grande.',
  'checkin')
ON CONFLICT (key) DO NOTHING;

CREATE OR REPLACE FUNCTION public._checkin_niveis()
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public' AS $f$
  SELECT '{"ativo": true, "dias": 30, "minimo_produtos_cents": 1000, "medio_desde_cents": 650, "grande_desde_cents": 1000, "pedidos_pequeno": 1, "pedidos_medio": 2, "pedidos_grande": 3}'::jsonb
         || COALESCE((SELECT value FROM public.platform_settings WHERE key = 'checkin_niveis_pedidos' AND jsonb_typeof(value) = 'object'), '{}'::jsonb)
$f$;

CREATE OR REPLACE FUNCTION public._checkin_pedidos_validos(p_uid uuid)
RETURNS integer LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public' AS $f$
  WITH c AS (SELECT public._checkin_niveis() n),
  j AS (SELECT now() - make_interval(days => GREATEST(COALESCE((n ->> 'dias')::int, 30), 1)) AS desde,
               public.is_demo_user(p_uid) AS demo,
               GREATEST(COALESCE((n ->> 'minimo_produtos_cents')::int, 1000), 0) AS minc
          FROM c)
  SELECT (
    (SELECT count(*) FROM public.orders o, j
      WHERE o.user_id = p_uid AND o.status = 'delivered' AND o.payment_status = 'paid'
        AND COALESCE(o.price, 0) > 0
        AND (NOT COALESCE(o.is_test_order, false) OR j.demo)
        AND round(COALESCE(o.subtotal, 0) * 100) >= j.minc
        AND NOT EXISTS (SELECT 1 FROM public.checkin_premios_vales v WHERE v.pedido_id::text = o.id::text)
        AND EXISTS (SELECT 1 FROM public.order_status_events e
                     WHERE e.order_id = o.id AND e.to_status = 'delivered'
                       AND e.actor_uid IS DISTINCT FROM p_uid AND e.occurred_at >= j.desde))
    + (SELECT CASE WHEN public._checkin_cfg_bool('checkin_pedido_conta_tvde', false)
              THEN (SELECT count(*) FROM public.tvde_rides r, j
                     WHERE r.client_id = p_uid AND r.status = 'finalizada' AND r.created_at >= j.desde)
              ELSE 0 END)
    + (SELECT count(*) FROM public.cleaning_bookings b, j
        WHERE b.client_user_id = p_uid AND b.status = 'completed' AND b.cleaner_id IS NOT NULL
          AND ((b.payment_method IN ('card', 'mbway') AND b.payment_status = 'released')
            OR (b.payment_method = 'cash' AND b.payment_status IN ('cash_pending', 'cash_settled')))
          AND COALESCE(b.completed_at, b.scheduled_at) >= j.desde
          AND (NOT COALESCE(b.is_test_order, false) OR j.demo)
          AND NOT EXISTS (SELECT 1 FROM public.checkin_premios_vales v WHERE v.marcacao_id::text = b.id::text))
  )::int
$f$;

CREATE OR REPLACE FUNCTION public._checkin_pedidos_precisos(p_tipo text, p_valor_cents integer)
RETURNS integer LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public' AS $f$
  SELECT CASE
    WHEN p_tipo NOT IN ('produto', 'servico', 'desconto') THEN 0
    WHEN p_tipo = 'servico' OR COALESCE(p_valor_cents, 0) >= (n ->> 'grande_desde_cents')::int THEN GREATEST((n ->> 'pedidos_grande')::int, 1)
    WHEN COALESCE(p_valor_cents, 0) >= (n ->> 'medio_desde_cents')::int THEN GREATEST((n ->> 'pedidos_medio')::int, 1)
    ELSE GREATEST((n ->> 'pedidos_pequeno')::int, 1) END
  FROM (SELECT public._checkin_niveis() n) c
$f$;

CREATE OR REPLACE FUNCTION public._checkin_vale_elegivel(p_uid uuid, p_tipo text, p_valor_cents integer)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public' AS $f$
  SELECT CASE
    WHEN NOT COALESCE((public._checkin_niveis() ->> 'ativo')::boolean, true)
      THEN public._checkin_teve_pedido_pago(p_uid, public._checkin_cfg_int('checkin_marco_pedido_pago_dias', 30))
    ELSE public._checkin_pedidos_validos(p_uid) >= public._checkin_pedidos_precisos(p_tipo, p_valor_cents) END
$f$;

CREATE OR REPLACE FUNCTION public._checkin_vale_emitir(p_uid uuid, p_marco jsonb, p_ciclo_inicio date, p_origem text DEFAULT 'checkin'::text, p_admin uuid DEFAULT NULL::uuid, p_motivo text DEFAULT NULL::text)
 RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public'
AS $function$
DECLARE
  v_id        uuid;
  v_tipo      text := p_marco ->> 'tipo';
  v_exige     boolean := COALESCE((public._checkin_marco_cfg('checkin_marco_exige_pedido_pago', 'true'::jsonb) #>> '{}')::boolean, true);
  v_espera    integer := LEAST(GREATEST(COALESCE((public._checkin_marco_cfg('checkin_marco_espera_pedido_dias', '30'::jsonb) #>> '{}')::int, 30), 1), 365);
  v_opcoes    text[] := '{}'::text[];
  v_valor     integer := GREATEST(COALESCE((p_marco ->> 'valor_cents')::int, 0), 0);
BEGIN
  IF v_tipo NOT IN ('produto','servico','desconto') THEN RETURN NULL; END IF;
  IF jsonb_typeof(p_marco -> 'opcoes') = 'array' THEN
    SELECT COALESCE(array_agg(o), '{}'::text[]) INTO v_opcoes FROM jsonb_array_elements_text(p_marco -> 'opcoes') o;
  END IF;

  INSERT INTO public.checkin_premios_vales (
    user_id, marco, marco_chave, tipo, ciclo_inicio, estado, titulo, loja_id, produto_id,
    quantidade, opcoes, valor_cents, custo_cents, origem, criado_por, motivo, minimo_cents)
  VALUES (
    p_uid, (p_marco ->> 'dia')::int, p_marco ->> 'chave', v_tipo, p_ciclo_inicio, 'por_usar',
    COALESCE(p_marco ->> 'titulo', 'Prémio do check-in'), p_marco ->> 'loja_id', p_marco ->> 'produto_id',
    GREATEST(COALESCE((p_marco ->> 'quantidade')::int, 1), 1), v_opcoes,
    v_valor, GREATEST(COALESCE((p_marco ->> 'custo_cents')::int, 0), 0),
    p_origem, p_admin, p_motivo,
    CASE WHEN v_tipo = 'desconto' THEN GREATEST(COALESCE((p_marco ->> 'minimo_cents')::int, 0), 0) END)
  ON CONFLICT (user_id, marco_chave, ciclo_inicio) WHERE origem = 'checkin' DO NOTHING
  RETURNING id INTO v_id;

  IF v_id IS NULL THEN RETURN NULL; END IF;

  IF p_origem = 'checkin' AND v_exige
     AND NOT public._checkin_vale_elegivel(p_uid, v_tipo, v_valor) THEN
    UPDATE public.checkin_premios_vales
       SET estado = 'a_espera_pedido', esperar_ate = now() + make_interval(days => v_espera), atualizado_em = now()
     WHERE id = v_id;
    PERFORM public._checkin_vale_avisar(v_id, 'espera');
    RETURN v_id;
  END IF;

  PERFORM public._checkin_vale_ativar(v_id, true);
  RETURN v_id;
END;
$function$;

CREATE OR REPLACE FUNCTION public.checkin_premios_manutencao()
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public'
AS $function$
DECLARE
  v_hoje     date := (now() AT TIME ZONE 'Europe/Lisbon')::date;
  v_exige    boolean := COALESCE((public._checkin_marco_cfg('checkin_marco_exige_pedido_pago', 'true'::jsonb) #>> '{}')::boolean, true);
  v_exp      integer := 0;
  v_lib      integer := 0;
  v_atv      integer := 0;
  v_esp_exp  integer := 0;
  v_aviso    boolean := false;
  v_custo    integer;
  v_tecto    integer;
  v_pct      integer;
  r          record;
BEGIN
  UPDATE public.checkin_premios_vales
     SET estado = 'por_usar', reservado_ate = NULL, atualizado_em = now()
   WHERE estado = 'reservado' AND pedido_id IS NULL AND reservado_ate < now() - interval '30 minutes';
  GET DIAGNOSTICS v_lib = ROW_COUNT;

  UPDATE public.checkin_premios_vales
     SET estado = 'expirado', atualizado_em = now()
   WHERE (estado = 'por_usar' AND valido_ate <= now())
      OR (estado = 'reservado' AND valido_ate <= now() - interval '2 hours');
  GET DIAGNOSTICS v_exp = ROW_COUNT;

  -- a espera de pedidos (níveis 08/12: 1, 2 ou 3 pedidos conforme o valor do prémio)
  FOR r IN SELECT id, user_id, esperar_ate, tipo, valor_cents FROM public.checkin_premios_vales WHERE estado = 'a_espera_pedido' LOOP
    IF NOT v_exige OR public._checkin_vale_elegivel(r.user_id, r.tipo, r.valor_cents) THEN
      PERFORM public._checkin_vale_ativar(r.id, true);
      v_atv := v_atv + 1;
    ELSIF r.esperar_ate IS NOT NULL AND r.esperar_ate <= now() THEN
      UPDATE public.checkin_premios_vales
         SET estado = 'expirado', motivo = COALESCE(motivo || ' | ', '') || 'sem os pedidos pedidos no prazo', atualizado_em = now()
       WHERE id = r.id;
      v_esp_exp := v_esp_exp + 1;
    END IF;
  END LOOP;

  FOR r IN SELECT id FROM public.checkin_premios_vales WHERE estado = 'guardado' AND ativar_em <= v_hoje LOOP
    IF public._checkin_vale_ativar(r.id, true) = 'por_usar' THEN
      v_atv := v_atv + 1;
    END IF;
  END LOOP;

  BEGIN
    v_custo := public._checkin_custo_mes_cents(NULL);
    v_tecto := GREATEST(public._checkin_cfg_int('checkin_premios_tecto_custo_cents', 0), 0);
    v_pct   := LEAST(GREATEST(public._checkin_cfg_int('checkin_premios_tecto_aviso_pct', 80), 1), 100);
    IF public._checkin_cfg_bool('checkin_premios_tecto_custo_ativo', true) AND v_tecto > 0
       AND v_custo * 100 >= v_tecto * v_pct
       AND NOT EXISTS (SELECT 1 FROM public.admin_notifications n
                        WHERE n.event_type = 'checkin_tecto_aviso' AND n.entity_id = to_char(v_hoje, 'YYYY-MM')) THEN
      INSERT INTO public.admin_notifications (event_type, severity, entity_type, entity_id, summary, payload)
      VALUES ('checkin_tecto_aviso', 'warning', 'checkin', to_char(v_hoje, 'YYYY-MM'),
              format('Prêmios do check-in: o custo do mês já vai em %s%% do teto (%s de %s). Passando o teto, os prêmios ficam guardados para o mês seguinte.',
                     floor(v_custo * 100.0 / v_tecto)::int, public._checkin_euros(v_custo), public._checkin_euros(v_tecto)),
              jsonb_build_object('custo_cents', v_custo, 'tecto_cents', v_tecto, 'aviso_pct', v_pct));
      v_aviso := true;
    END IF;
  EXCEPTION WHEN OTHERS THEN
    RAISE WARNING 'checkin_premios_manutencao (aviso do teto): %', SQLERRM;
    INSERT INTO public.e2e_log (fluxo, passo, estado, detalhe, device)
    VALUES ('checkin_premios', 'aviso_teto', 'falhou', SQLERRM, 'servidor');
  END;

  RETURN jsonb_build_object('ok', true, 'expirados', v_exp, 'reservas_libertadas', v_lib,
                            'ativados', v_atv, 'espera_expirada', v_esp_exp, 'aviso_teto', v_aviso);
END;
$function$;

-- client_checkin_premios(): a versão final está na migração seguinte
-- (20261208114034_checkin_niveis_fix_client_2026_12_08.sql), que a substitui.

UPDATE public.platform_settings SET value = to_jsonb(
 'Faz o check-in todos os dias. A partir do dia 8, cada dia abre um prémio maior (vês todos no calendário). Para libertar um prémio precisas de pedidos entregues e pagos nos últimos 30 dias, cada um com pelo menos 10 € em produtos (o pedido em que usas um prémio não conta). Prémios pequenos (menos de 6,50 €): 1 pedido. Prémios médios (de 6,50 € a menos de 10 €): 2 pedidos. Prémios grandes (10 € ou mais, limpeza e lavagem): 3 pedidos. Levantas um prémio a cada 30 dias e a sequência recomeça. Entrega e taxas pagas à parte.'::text), updated_at = now()
WHERE key = 'checkin_marco_texto';
