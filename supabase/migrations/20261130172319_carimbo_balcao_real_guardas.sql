-- Missão balcao-real-2026-11-28 (docs/missoes/balcao-real-2026-11-28-sql.md), aplicada pela Claude.ai por MCP a 30/11/2026.
-- Carimbo do balcão real (trigger BEFORE INSERT em orders), duas guardas novas — só ecrã:
--  (1) um `balcaoReal` que venha já no pedido (da app ou de outro lado) é sempre tirado: só o
--      servidor o carimba. Antes passava intacto e podia mostrar ao estafeta um balcão inventado
--      ou velho (ex.: item copiado de um pedido antigo cujo produto já não tem balcão real).
--  (2) produtos ao quilo (variable_weight) não levam balcão real: o talão deles muda com o peso.
--      A app do estafeta já os ignora (lib/services/preco_balcao.dart); o Telegram passa a bater.
CREATE OR REPLACE FUNCTION public._orders_carimba_balcao_real()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_out jsonb := '[]'::jsonb; v_it jsonb; v_real numeric; v_mudou boolean := false;
BEGIN
  BEGIN
    IF jsonb_typeof(NEW.items) IS DISTINCT FROM 'array' OR jsonb_array_length(NEW.items) = 0 THEN
      RETURN NEW;
    END IF;
    FOR v_it IN SELECT e.value FROM jsonb_array_elements(NEW.items) e LOOP
      IF jsonb_typeof(v_it) = 'object' AND v_it ? 'balcaoReal' THEN
        v_it := v_it - 'balcaoReal';
        v_mudou := true;
      END IF;
      v_real := NULL;
      IF NOT COALESCE(NEW.is_partner_store, false)
         AND (v_it->>'productId') IS NOT NULL AND (v_it->>'basePrice') IS NOT NULL
         AND COALESCE(v_it->>'variable_weight', 'false') <> 'true' THEN
        SELECT p.preco_balcao_real INTO v_real FROM products p
         WHERE p.id = v_it->>'productId' AND p.preco_balcao_real IS NOT NULL
           AND NOT COALESCE(p.variable_weight, false);
      END IF;
      IF v_real IS NOT NULL AND v_real > 0 AND v_real < (v_it->>'basePrice')::numeric THEN
        v_it := v_it || jsonb_build_object('balcaoReal', ROUND(v_real, 2));
        v_mudou := true;
      END IF;
      v_out := v_out || jsonb_build_array(v_it);
    END LOOP;
    IF v_mudou THEN NEW.items := v_out; END IF;
  EXCEPTION WHEN others THEN NULL;   -- nunca parte a criação do pedido
  END;
  RETURN NEW;
END $function$;
