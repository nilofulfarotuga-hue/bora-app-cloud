-- Aplicada em produção a 2026-12-07; ficheiro recuperado de supabase_migrations.schema_migrations pela missão fecho-tudo-2026-12-07
-- Origem: supabase/migrations/PROPOSTA_20261206_nota90_b31_parte2_acerto_bonus_meta.sql (texto igual ao de produção).
-- =============================================================================
-- PROPOSTA (NÃO aplicada em produção) — nota-90 B31, 06/12/2026 — PARTE 2 de 2
-- METAS DA SEMANA: a linha "Bónus meta" entra no ACERTO SEMANAL do estafeta.
--
-- ISTO MEXE EM PAGAMENTO/DINHEIRO. Autorização do Danilo: 05/12/2026 10:02 ("Eu autorizo
-- fazer o que mexe com o dinheiro aí"), valores do prompt nota-90 B31 (15 = 5 €, 30 = +7 €,
-- teto 50 €/semana). Aplicar só DEPOIS da PARTE 1.
--
-- Sem DROP, sem mudar assinaturas; o único REVOKE é sobre a sobrecarga NOVA de 9 (criada
-- aqui), para nascer fechada a anon como a de 8. O que faz:
--   1. driver_weekly_settlements.bonus_meta (numeric, 0 por defeito) — ADD COLUMN IF NOT EXISTS.
--   2. driver_settlement_parcelas com 9 argumentos (NOVA sobrecarga; a de 7 e a de 8 ficam
--      iguais): as mesmas parcelas da de 8 + a linha "Bónus meta" logo a seguir a
--      "Entregas"/"Corridas" quando o bónus não é zero.
--   3. Três trocas de texto cirúrgicas nas funções VIVAS (lidas com pg_get_functiondef no
--      momento de aplicar, como a migração 20261130104741 fez), cada troca com guarda:
--      o texto antigo tem de aparecer EXATAMENTE uma vez, senão a migração pára com erro e
--      nada fica aplicado. Se a função já tiver 'bonus_meta', salta (aplicar 2x = igual).
--        a) compute_driver_settlement: v_bonus_meta := metas_semana_bonus_estafeta(...);
--           net_balance passa a somar + v_bonus_meta; grava bonus_meta na linha da semana;
--           devolve 'bonus_meta' no JSON. NADA mais muda (ganhos, dinheiro em mão,
--           reembolsos, tokens, TVDE ficam iguais). Com o interruptor desligado e a semana
--           sem metas, v_bonus_meta = 0 e o acerto dá exatamente o mesmo de hoje.
--        b) extrato_prestador (app do estafeta / painel): as parcelas da semana fechada e da
--           semana em curso passam a chamar a sobrecarga de 9 (com o bónus).
--        c) weekly_closeout_compile (comprovativo por email): idem para a semana fechada.
--      Os textos procurados foram contados na produção a 06/12/2026 (SELECT, 1 vez cada).
--      07/12/2026: depois do B30 (levantar já) o fim da conta passou a "- v_levantado, 2);";
--      a troca do net_balance procura agora esse texto e mantém o "- v_levantado" (recontado
--      na produção a 07/12: todos os textos 1 vez; md5 do corpo vivo 7635b4fe…).
--
-- O que NÃO muda: preços, pricing_service, despacho, finalizePurchase, bora_tokens,
-- stripe-webhook, RLS, ledger_entries (o bónus é um custo da Bora pago pelo acerto, como
-- as gorjetas e os tokens convertidos; não há pedido a que pendurar uma linha do ledger),
-- driver_transactions, post_order_to_ledger, apply_order_financial_split.
--
-- REVERTER (em comentário, não se corre): desligar feature_metas_semana no painel e não
-- haver semanas em metas_semana_semanas por pagar chega para o acerto voltar a dar o mesmo
-- de antes (v_bonus_meta = 0). Para tirar o código: aplicar de novo o corpo das três funções
-- guardado em bkp_b31_funcoes_20261206 (tabela criada abaixo antes de qualquer troca).
-- =============================================================================

-- 1. Coluna nova na linha do acerto -------------------------------------------
ALTER TABLE public.driver_weekly_settlements
  ADD COLUMN IF NOT EXISTS bonus_meta numeric NOT NULL DEFAULT 0;
COMMENT ON COLUMN public.driver_weekly_settlements.bonus_meta IS
  'nota-90 B31: bónus das metas da semana (€) já somado em net_balance. 0 quando não houve metas.';

-- 2. Parcelas com o bónus (sobrecarga NOVA de 9 argumentos) -----------------------
CREATE OR REPLACE FUNCTION public.driver_settlement_parcelas(
  p_total_deliveries integer, p_total_earnings numeric, p_tvde_rides_count integer,
  p_tvde_earnings numeric, p_total_reimbursements numeric, p_tokens_converted_value numeric,
  p_total_cash_received numeric, p_pago_loja numeric, p_bonus_meta numeric)
RETURNS jsonb
LANGUAGE sql
IMMUTABLE
SET search_path TO 'public', 'pg_temp'
AS $fn$
  -- nota-90 B31: as parcelas da versão de 8 argumentos, e a linha "Bónus meta" a seguir aos
  -- ganhos (Entregas/Corridas) e antes do que adiantou e do dinheiro em mão.
  WITH base AS (
    SELECT public.driver_settlement_parcelas(p_total_deliveries, p_total_earnings, p_tvde_rides_count,
             p_tvde_earnings, p_total_reimbursements, p_tokens_converted_value, p_total_cash_received,
             p_pago_loja) AS a
  )
  SELECT CASE WHEN round(COALESCE(p_bonus_meta, 0) * 100)::int = 0 THEN a
    ELSE (SELECT COALESCE(jsonb_agg(x.e ORDER BY x.g, x.o), '[]'::jsonb) FROM (
            SELECT t.e, CASE WHEN t.e->>'label' IN ('Entregas', 'Corridas') THEN 0 ELSE 2 END AS g, t.o
              FROM jsonb_array_elements(a) WITH ORDINALITY t(e, o)
            UNION ALL
            SELECT jsonb_build_object('label', 'Bónus meta',
                                      'value_cents', round(COALESCE(p_bonus_meta, 0) * 100)::int), 1, 0
         ) x)
  END
  FROM base
$fn$;
-- Nasce fechada a anon (mesmos privilégios da sobrecarga de 8 em produção a 07/12/2026:
-- authenticated e service_role). REVOKE só sobre esta função nova deste ficheiro.
REVOKE ALL ON FUNCTION public.driver_settlement_parcelas(integer, numeric, integer, numeric, numeric, numeric, numeric, numeric, numeric) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.driver_settlement_parcelas(integer, numeric, integer, numeric, numeric, numeric, numeric, numeric, numeric) TO authenticated, service_role;

-- 3. Cópia de segurança dos corpos vivos + trocas de texto com guarda ----------------
CREATE TABLE IF NOT EXISTS public.bkp_b31_funcoes_20261206 (
  funcao text PRIMARY KEY,
  definicao text NOT NULL,
  guardada_em timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE public.bkp_b31_funcoes_20261206 ENABLE ROW LEVEL SECURITY;

DO $b31$
DECLARE
  v_fn   text;
  v_def  text;
  v_par  text[];
  i      int;
  v_n    int;
  -- [função, procurar, trocar por, procurar, trocar por, ...]
  v_trocas jsonb := jsonb_build_object(
    'public.compute_driver_settlement(uuid,timestamptz,boolean)', jsonb_build_array(
      'v_settlement_id UUID;',
      E'v_settlement_id UUID;\n  v_bonus_meta NUMERIC := 0; -- nota-90 B31 metas da semana',
      '  v_net_balance := ROUND(v_total_earnings - v_total_cash_received',
      E'  -- nota-90 B31: bónus das metas da semana (0 com o interruptor desligado e a semana sem metas)\n'
      || E'  v_bonus_meta := public.metas_semana_bonus_estafeta(p_driver_id, v_bounds.week_start);\n\n'
      || '  v_net_balance := ROUND(v_total_earnings - v_total_cash_received',
      '- v_levantado, 2);',
      E'- v_levantado\n                       + v_bonus_meta, 2);',
      'net_balance, direction, status, pago_loja_na_recolha',
      'net_balance, direction, status, pago_loja_na_recolha, bonus_meta',
      'v_net_balance, v_direction, ''pending'', v_pago_loja',
      'v_net_balance, v_direction, ''pending'', v_pago_loja, v_bonus_meta',
      'pago_loja_na_recolha   = EXCLUDED.pago_loja_na_recolha',
      E'pago_loja_na_recolha   = EXCLUDED.pago_loja_na_recolha,\n      bonus_meta             = EXCLUDED.bonus_meta',
      '''net_balance'', v_net_balance,',
      E'''bonus_meta'', v_bonus_meta,\n    ''net_balance'', v_net_balance,'),
    'public.extrato_prestador(integer,uuid)', jsonb_build_array(
      's.total_reimbursements, s.tokens_converted_value, s.total_cash_received, s.pago_loja_na_recolha)',
      's.total_reimbursements, s.tokens_converted_value, s.total_cash_received, s.pago_loja_na_recolha, COALESCE(s.bonus_meta, 0))',
      '(v_semana->>''total_cash_received'')::numeric));',
      '(v_semana->>''total_cash_received'')::numeric, 0, COALESCE((v_semana->>''bonus_meta'')::numeric, 0)));'),
    'public.weekly_closeout_compile(date)', jsonb_build_array(
      's.total_reimbursements, s.tokens_converted_value, s.total_cash_received, s.pago_loja_na_recolha)',
      's.total_reimbursements, s.tokens_converted_value, s.total_cash_received, s.pago_loja_na_recolha, COALESCE(s.bonus_meta, 0))')
  );
BEGIN
  FOR v_fn IN SELECT jsonb_object_keys(v_trocas) LOOP
    v_def := pg_get_functiondef(v_fn::regprocedure);
    IF strpos(v_def, 'bonus_meta') > 0 THEN
      RAISE NOTICE 'B31: % já tem bonus_meta, salto', v_fn;
      CONTINUE;
    END IF;
    INSERT INTO public.bkp_b31_funcoes_20261206 (funcao, definicao) VALUES (v_fn, v_def)
    ON CONFLICT (funcao) DO NOTHING;
    SELECT array_agg(x ORDER BY o) INTO v_par
      FROM jsonb_array_elements_text(v_trocas->v_fn) WITH ORDINALITY t(x, o);
    i := 1;
    WHILE i < array_length(v_par, 1) LOOP
      v_n := (length(v_def) - length(replace(v_def, v_par[i], ''))) / length(v_par[i]);
      IF v_n <> 1 THEN
        RAISE EXCEPTION 'B31: em % o texto "%" aparece % vezes (esperava 1). Nada aplicado.', v_fn, v_par[i], v_n;
      END IF;
      v_def := replace(v_def, v_par[i], v_par[i + 1]);
      i := i + 2;
    END LOOP;
    EXECUTE v_def;
    RAISE NOTICE 'B31: % atualizada', v_fn;
  END LOOP;
END
$b31$;
