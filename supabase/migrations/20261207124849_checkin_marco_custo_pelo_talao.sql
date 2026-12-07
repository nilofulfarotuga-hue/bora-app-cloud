-- Aplicada em produção a 2026-12-07; ficheiro recuperado de supabase_migrations.schema_migrations pela missão fecho-tudo-2026-12-07
CREATE OR REPLACE FUNCTION public._checkin_marco_custo_pelo_talao(p_order_id text, p_aplicar boolean DEFAULT true)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_items  jsonb;
  v_lines  jsonb;
  v_out    jsonb := '[]'::jsonb;
  r        record;
  v_key    text;
  v_marco  jsonb;
  v_custo  int;
  v_preco  int;
  v_acao   text;
BEGIN
  SELECT o.items INTO v_items FROM public.orders o WHERE o.id = p_order_id;
  SELECT rc.receipt_parsed -> 'lines' INTO v_lines
    FROM public.order_receipts_v2 rc
   WHERE rc.order_id = p_order_id AND rc.receipt_parsed IS NOT NULL
   ORDER BY rc.created_at DESC LIMIT 1;
  IF v_items IS NULL OR jsonb_typeof(v_items) <> 'array'
     OR v_lines IS NULL OR jsonb_typeof(v_lines) <> 'array' THEN
    RETURN v_out;
  END IF;

  FOR r IN
    SELECT c->>'product_id' AS produto_id, (c->>'base_talao_cents')::int AS base, c->>'linha' AS linha
      FROM jsonb_array_elements(public._talao_casar_itens(v_items, v_lines)) c
     WHERE (c->>'casou')::boolean
       AND c->>'product_id' LIKE 'premio-checkin-%'
       AND COALESCE((c->>'base_talao_cents')::int, 0) > 0
  LOOP
    SELECT s.key, s.value INTO v_key, v_marco
      FROM public.platform_settings s
     WHERE s.key LIKE 'checkin\_marco\_%'
       AND jsonb_typeof(s.value) = 'object'
       AND s.value->>'produto_id' = r.produto_id
     LIMIT 1;
    CONTINUE WHEN v_key IS NULL;
    v_custo := CASE WHEN COALESCE(v_marco->>'custo_cents', '') ~ '^[0-9]{1,9}$'
                    THEN (v_marco->>'custo_cents')::int END;
    v_preco := r.base;
    IF v_custo IS NULL OR v_preco <= v_custo THEN
      v_acao := 'fica';
    ELSIF v_custo > 0 AND v_preco > v_custo * 3 THEN
      v_acao := 'ignorado_leitura_suspeita';
    ELSE
      v_acao := 'sobe';
    END IF;

    IF p_aplicar AND v_acao = 'sobe' THEN
      UPDATE public.platform_settings
         SET value = value || jsonb_build_object(
               'custo_cents', v_preco,
               'custo_anterior_cents', v_custo,
               'custo_subiu_em', now(),
               'custo_subiu_pedido', p_order_id)
       WHERE key = v_key;
    END IF;

    IF p_aplicar AND v_acao <> 'fica' THEN
      INSERT INTO public.admin_audit_log (action, entity_type, entity_id_text, details, created_at)
      VALUES ('checkin_marco_custo_talao', 'platform_settings', v_key,
              jsonb_build_object('acao', v_acao, 'pedido', p_order_id, 'produto_id', r.produto_id,
                                 'linha_talao', r.linha, 'custo_antes_cents', v_custo,
                                 'preco_talao_cents', v_preco),
              now());
    END IF;

    v_out := v_out || jsonb_build_object('marco', v_key, 'produto_id', r.produto_id, 'linha', r.linha,
                                         'custo_cents', v_custo, 'preco_talao_cents', v_preco, 'acao', v_acao);
  END LOOP;
  RETURN v_out;
END;
$function$;

REVOKE ALL ON FUNCTION public._checkin_marco_custo_pelo_talao(text, boolean) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public._trg_checkin_marco_custo_talao()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
BEGIN
  IF NEW.receipt_parsed IS NOT NULL
     AND NEW.receipt_parsed IS DISTINCT FROM OLD.receipt_parsed
     AND EXISTS (SELECT 1 FROM public.checkin_premios_vales c
                  WHERE c.pedido_id = NEW.order_id AND c.tipo = 'produto') THEN
    BEGIN
      PERFORM public._checkin_marco_custo_pelo_talao(NEW.order_id, true);
    EXCEPTION WHEN others THEN
      RAISE WARNING 'checkin_marco_custo_talao % falhou: %', NEW.order_id, SQLERRM;
    END;
  END IF;
  RETURN NULL;
END;
$function$;

REVOKE ALL ON FUNCTION public._trg_checkin_marco_custo_talao() FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE TRIGGER trg_checkin_marco_custo_talao
  AFTER UPDATE OF receipt_parsed ON public.order_receipts_v2
  FOR EACH ROW EXECUTE FUNCTION public._trg_checkin_marco_custo_talao();
