-- Missão avaliar-gorjeta-servicos-2026-12-25, etapa 2 (blocos D e E).
-- Gorjeta na Lavagem, Limpeza e Casa, com as regras de 30/10/2026: paga depois,
-- por cartão ou MB WAY, à parte; o profissional recebe-a menos a taxa exata da
-- Stripe; a Bora não fica com nada; uma por serviço. Autorização do Danilo a
-- 25/12/2026. Não muda preços, comissões, ganhos do serviço nem tokens.
--
-- Cada função que já existe é remendada por troca exata do texto: se em produção
-- não estiver o texto esperado (uma e uma só vez), a migração pára sem mexer em nada.

ALTER TABLE public.tips ADD COLUMN IF NOT EXISTS servico_id uuid;
COMMENT ON COLUMN public.tips.servico_id IS
  'Alvo da gorjeta quando target é lavagem (carwash_bookings), limpeza (cleaning_bookings) ou casa (casa_pedidos).';

ALTER TABLE public.tips DROP CONSTRAINT IF EXISTS tips_target_check;
ALTER TABLE public.tips ADD CONSTRAINT tips_target_check
  CHECK (target = ANY (ARRAY['order', 'tvde', 'lavagem', 'limpeza', 'casa']));
ALTER TABLE public.tips DROP CONSTRAINT IF EXISTS tips_check;
ALTER TABLE public.tips ADD CONSTRAINT tips_check CHECK (
  (target = 'order' AND order_id IS NOT NULL AND tvde_ride_id IS NULL AND servico_id IS NULL)
  OR (target = 'tvde' AND tvde_ride_id IS NOT NULL AND order_id IS NULL AND servico_id IS NULL)
  OR (target IN ('lavagem', 'limpeza', 'casa') AND servico_id IS NOT NULL AND order_id IS NULL
      AND tvde_ride_id IS NULL AND moment = 'after' AND method IN ('card', 'mbway')));

CREATE UNIQUE INDEX IF NOT EXISTS tips_uma_viva_por_servico ON public.tips (target, servico_id)
  WHERE servico_id IS NOT NULL AND status <> ALL (ARRAY['failed', 'cancelled']);

-- ── Quanto o profissional recebe em gorjetas de UMA categoria ───────────────
-- Conta na semana (de Lisboa) em que foi paga; só se paga depois de o serviço
-- acabar. Compara semanas do calendário, não "início + 7 dias", que na mudança da
-- hora contava uma hora a dobrar ou nenhuma. p_semana = o início da semana; as
-- 12 h de folga aguentam um início que venha com a hora antiga.
CREATE OR REPLACE FUNCTION public.gorjetas_servico_do_prestador(
  p_user_id uuid, p_categoria text, p_semana timestamptz)
RETURNS integer LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public'
AS $function$
  SELECT COALESCE(SUM(t.liquido_prestador_cents), 0)::int
    FROM public.tips t
   WHERE t.provider_user_id = p_user_id AND t.target = p_categoria
     AND t.servico_id IS NOT NULL AND t.status = 'succeeded'
     AND date_trunc('week', t.paid_at AT TIME ZONE 'Europe/Lisbon')
       = date_trunc('week', (p_semana + interval '12 hours') AT TIME ZONE 'Europe/Lisbon');
$function$;
REVOKE ALL ON FUNCTION public.gorjetas_servico_do_prestador(uuid, text, timestamptz) FROM PUBLIC, anon, authenticated;

-- ── Aviso "Gorjeta recebida" ao profissional ────────────────────────────────
CREATE OR REPLACE FUNCTION public._tips_avisar_gorjeta_servico()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public'
AS $function$
DECLARE v_txt text;
BEGIN
  -- 'refunded' → 'succeeded' é um reembolso que falhou, não uma gorjeta nova.
  IF TG_OP = 'UPDATE' AND OLD.status IN ('succeeded', 'refunded') THEN RETURN NULL; END IF;
  BEGIN
    v_txt := 'Recebeste uma gorjeta de '
      || replace(to_char(NEW.liquido_prestador_cents / 100.0, 'FM999999990.00'), '.', ',') || ' €';
    IF NEW.target = 'lavagem' THEN
      PERFORM public._carwash_notify_user(NEW.provider_user_id, 'carwash_gorjeta', 'Gorjeta recebida', v_txt, NEW.servico_id::text);
    ELSIF NEW.target = 'limpeza' THEN
      PERFORM public._cleaning_notify_user(NEW.provider_user_id, 'cleaning_gorjeta', 'Gorjeta recebida', v_txt, NEW.servico_id::text);
    ELSE
      PERFORM public._casa_notificar(NEW.provider_user_id, 'handyman', 'casa_status', 'Gorjeta recebida', v_txt, NEW.servico_id);
    END IF;
  EXCEPTION WHEN OTHERS THEN
    RAISE WARNING '_tips_avisar_gorjeta_servico(%): %', NEW.id, SQLERRM;  -- o aviso nunca parte a gorjeta
  END;
  RETURN NULL;
END $function$;
REVOKE ALL ON FUNCTION public._tips_avisar_gorjeta_servico() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS trg_zz_gorjeta_servico_paga ON public.tips;
CREATE TRIGGER trg_zz_gorjeta_servico_paga AFTER INSERT OR UPDATE OF status ON public.tips
  FOR EACH ROW WHEN (NEW.status = 'succeeded' AND NEW.servico_id IS NOT NULL)
  EXECUTE FUNCTION public._tips_avisar_gorjeta_servico();

-- ── Remendos às funções que já existem ──────────────────────────────────────
CREATE OR REPLACE FUNCTION pg_temp.remendar(p_fn regprocedure, p_de text, p_para text)
RETURNS void LANGUAGE plpgsql AS $f$
DECLARE v_def text := replace(pg_get_functiondef(p_fn), chr(13), '');
BEGIN
  IF position(p_para IN v_def) > 0 THEN RETURN; END IF;  -- já remendada: correr outra vez não soma a dobrar
  IF (length(v_def) - length(replace(v_def, p_de, ''))) / length(p_de) <> 1 THEN
    RAISE EXCEPTION 'remendo: texto esperado não está uma só vez em % (%)', p_fn, left(p_de, 60);
  END IF;
  EXECUTE replace(v_def, p_de, p_para);
END $f$;

-- Acerto do ESTAFETA: só entregas e corridas. Sem isto, quem é estafeta e
-- lavador na mesma conta recebia a gorjeta da lavagem nos dois acertos.
SELECT pg_temp.remendar('public.gorjetas_online_do_prestador(uuid,timestamptz,timestamptz)',
$a$     AND t.method IN ('card', 'mbway')
$a$, $b$     AND t.method IN ('card', 'mbway')
     AND t.target IN ('order', 'tvde')  -- 25/12/2026: as dos serviços vão no acerto do serviço
$b$);

-- Lavagem
SELECT pg_temp.remendar('public.compute_washer_weekly_settlement(uuid,timestamptz,boolean)',
$a$  v_net           INT := 0;
$a$, $b$  v_net           INT := 0;
  v_gorjetas      INT := 0;
$b$);
SELECT pg_temp.remendar('public.compute_washer_weekly_settlement(uuid,timestamptz,boolean)',
$a$  v_net := v_earn_a_pagar - v_fee_em_divida;
$a$, $b$  -- 25/12/2026: gorjetas das lavagens, sempre pagas na app: a Bora deve-as todas.
  v_gorjetas := public.gorjetas_servico_do_prestador(
    (SELECT user_id FROM public.washers WHERE id = p_washer_id), 'lavagem', v_bounds.week_start);
  v_total_earn := v_total_earn + v_gorjetas;
  v_earn_a_pagar := v_earn_a_pagar + v_gorjetas;

  v_net := v_earn_a_pagar - v_fee_em_divida;
$b$);
SELECT pg_temp.remendar('public.compute_washer_weekly_settlement(uuid,timestamptz,boolean)',
$a$    'net_payout_cents',      v_net,
$a$, $b$    'gorjetas_cents',        v_gorjetas,
    'net_payout_cents',      v_net,
$b$);
SELECT pg_temp.remendar('public.compute_all_washer_weekly_settlements()',
$a$      AND COALESCE(cb.completed_at, cb.scheduled_at) <= b.week_end
$a$, $b$      AND COALESCE(cb.completed_at, cb.scheduled_at) <= b.week_end
    UNION  -- 25/12/2026: gorjeta paga numa semana sem lavagens também se acerta
    SELECT w.id FROM public.washers w, public.driver_settlement_week_bounds(v_anchor) b
    WHERE public.gorjetas_servico_do_prestador(w.user_id, 'lavagem', b.week_start) > 0
$b$);

-- Limpeza
SELECT pg_temp.remendar('public.compute_cleaner_weekly_settlement(uuid,timestamptz,boolean)',
$a$  v_net           INT := 0;
$a$, $b$  v_net           INT := 0;
  v_gorjetas      INT := 0;
$b$);
SELECT pg_temp.remendar('public.compute_cleaner_weekly_settlement(uuid,timestamptz,boolean)',
$a$  -- Era `v_net := v_total_earn`.$a$, $b$  -- 25/12/2026: gorjetas das limpezas, sempre pagas na app: a Bora deve-as todas.
  v_gorjetas := public.gorjetas_servico_do_prestador(
    (SELECT user_id FROM public.cleaners WHERE id = p_cleaner_id), 'limpeza', v_bounds.week_start);
  v_total_earn := v_total_earn + v_gorjetas;
  v_earn_a_pagar := v_earn_a_pagar + v_gorjetas;

  -- Era `v_net := v_total_earn`.$b$);
SELECT pg_temp.remendar('public.compute_cleaner_weekly_settlement(uuid,timestamptz,boolean)',
$a$    'net_payout_cents',      v_net,
$a$, $b$    'gorjetas_cents',        v_gorjetas,
    'net_payout_cents',      v_net,
$b$);
SELECT pg_temp.remendar('public.compute_all_cleaner_weekly_settlements()',
$a$      AND COALESCE(cb.completed_at, cb.scheduled_at) <= b.week_end
$a$, $b$      AND COALESCE(cb.completed_at, cb.scheduled_at) <= b.week_end
    UNION  -- 25/12/2026: gorjeta paga numa semana sem limpezas também se acerta
    SELECT c.id FROM public.cleaners c, public.driver_settlement_week_bounds(v_anchor) b
    WHERE public.gorjetas_servico_do_prestador(c.user_id, 'limpeza', b.week_start) > 0
$b$);

-- Casa
SELECT pg_temp.remendar('public.casa_calcular_acerto(uuid,timestamptz,boolean)',
$a$v_net int; v_prem int;$a$, $b$v_net int; v_prem int; v_gorjetas int := 0;$b$);
SELECT pg_temp.remendar('public.casa_calcular_acerto(uuid,timestamptz,boolean)',
$a$  v_net := v.app_ganho - v.com_mao + v_prem;
$a$, $b$  -- 25/12/2026: gorjetas dos trabalhos da Casa, sempre pagas na app.
  v_gorjetas := public.gorjetas_servico_do_prestador(c.user_id, 'casa', p_week_start);
  v_net := v.app_ganho - v.com_mao + v_prem + v_gorjetas;
$b$);
SELECT pg_temp.remendar('public.casa_calcular_acerto(uuid,timestamptz,boolean)',
$a$IF p_persist AND (v.n > 0 OR v_prem > 0) THEN$a$, $b$IF p_persist AND (v.n > 0 OR v_prem > 0 OR v_gorjetas > 0
     -- acerto que já existe e ficou sem nada (gorjeta reembolsada): desce a zero
     OR EXISTS (SELECT 1 FROM casa_acertos_semanais a WHERE a.profissional_id = c.id
                 AND a.week_start_at = p_week_start AND a.status = 'pending')) THEN$b$);
SELECT pg_temp.remendar('public.casa_calcular_acerto(uuid,timestamptz,boolean)',
$a$'premios_cents', v_prem, 'net_payout_cents'$a$, $b$'premios_cents', v_prem, 'gorjetas_cents', v_gorjetas, 'net_payout_cents'$b$);
SELECT pg_temp.remendar('public.casa_calcular_acertos_todos(timestamptz)',
$a$            WHERE m.ganho_em >= v_ini AND m.ganho_em < v_ini + interval '7 days'
$a$, $b$            WHERE m.ganho_em >= v_ini AND m.ganho_em < v_ini + interval '7 days'
            UNION SELECT c.id FROM casa_profissionais c
            WHERE public.gorjetas_servico_do_prestador(c.user_id, 'casa', v_ini) > 0
$b$);

-- Botão "Recalcular" do painel da lavagem: tem contas próprias; só se lhe junta a gorjeta.
SELECT pg_temp.remendar('public.admin_carwash_recalc_settlement(uuid,date)',
$a$    AND NOT is_test_order;
$a$, $b$    AND NOT is_test_order;
  v_earn := v_earn + public.gorjetas_servico_do_prestador(
    (SELECT user_id FROM washers WHERE id = p_washer_id), 'lavagem', v_start);
$b$);

-- Gorjeta reembolsada, ou taxa lida depois do fecho: refaz o acerto dessa semana,
-- se já existe. Um acerto já pago não muda (trava _acerto_pago_congelado).
CREATE OR REPLACE FUNCTION public._tips_refazer_acerto_servico()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public'
AS $function$
DECLARE v_ini timestamptz := date_trunc('week', NEW.paid_at AT TIME ZONE 'Europe/Lisbon') AT TIME ZONE 'Europe/Lisbon'; v_pro uuid;
BEGIN
  BEGIN
    IF NEW.target = 'lavagem' THEN
      SELECT a.washer_id INTO v_pro FROM washer_weekly_settlements a JOIN washers w ON w.id = a.washer_id
       WHERE w.user_id = NEW.provider_user_id AND a.week_start_at = v_ini AND a.status = 'pending';
      IF v_pro IS NOT NULL THEN PERFORM public.compute_washer_weekly_settlement(v_pro, NEW.paid_at, true); END IF;
    ELSIF NEW.target = 'limpeza' THEN
      SELECT a.cleaner_id INTO v_pro FROM cleaner_weekly_settlements a JOIN cleaners c ON c.id = a.cleaner_id
       WHERE c.user_id = NEW.provider_user_id AND a.week_start_at = v_ini AND a.status = 'pending';
      IF v_pro IS NOT NULL THEN PERFORM public.compute_cleaner_weekly_settlement(v_pro, NEW.paid_at, true); END IF;
    ELSE
      SELECT a.profissional_id INTO v_pro FROM casa_acertos_semanais a JOIN casa_profissionais c ON c.id = a.profissional_id
       WHERE c.user_id = NEW.provider_user_id AND a.week_start_at = v_ini AND a.status = 'pending';
      IF v_pro IS NOT NULL THEN PERFORM public.casa_calcular_acerto(v_pro, v_ini, true); END IF;
    END IF;
  EXCEPTION WHEN OTHERS THEN
    RAISE WARNING '_tips_refazer_acerto_servico(%): %', NEW.id, SQLERRM;  -- nunca parte o reembolso
  END;
  RETURN NULL;
END $function$;
REVOKE ALL ON FUNCTION public._tips_refazer_acerto_servico() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS trg_zz_gorjeta_servico_acerto ON public.tips;
CREATE TRIGGER trg_zz_gorjeta_servico_acerto AFTER UPDATE OF status, stripe_fee_cents ON public.tips
  FOR EACH ROW WHEN (NEW.servico_id IS NOT NULL AND NEW.paid_at IS NOT NULL AND OLD.status IN ('succeeded', 'refunded')
    AND (OLD.status <> NEW.status OR OLD.stripe_fee_cents IS DISTINCT FROM NEW.stripe_fee_cents))
  EXECUTE FUNCTION public._tips_refazer_acerto_servico();

-- Os ganhos que o profissional da Casa vê batem com o acerto. (Lavagem e Limpeza
-- usam meus_ganhos_semana, que já soma todas as gorjetas da pessoa.)
SELECT pg_temp.remendar('public.casa_meus_ganhos()', $a$s record; v_prem int;$a$, $b$s record; v_prem int; v_gorjetas int := 0;$b$);
SELECT pg_temp.remendar('public.casa_meus_ganhos()',
$a$  RETURN jsonb_build_object(
    'semana',$a$, $b$  v_gorjetas := public.gorjetas_servico_do_prestador(c.user_id, 'casa', v_ini);
  RETURN jsonb_build_object(
    'semana',$b$);
SELECT pg_temp.remendar('public.casa_meus_ganhos()',
$a$'ganho_cents', s.ganho + v_prem, 'premios_cents'$a$, $b$'ganho_cents', s.ganho + v_prem + v_gorjetas, 'gorjetas_cents', v_gorjetas, 'premios_cents'$b$);
SELECT pg_temp.remendar('public.casa_meus_ganhos()',
$a$'a_receber_cents', s.a_receber + v_prem)$a$, $b$'a_receber_cents', s.a_receber + v_prem + v_gorjetas)$b$);

-- Painel: o número do serviço vai na mesma coluna do pedido, e o nome vem do papel certo.
SELECT pg_temp.remendar('public.admin_listar_gorjetas(timestamptz,timestamptz)',
$a$t.target, t.order_id, t.tvde_ride_id,$a$, $b$t.target, COALESCE(t.order_id, t.servico_id::text), t.tvde_ride_id,$b$);
SELECT pg_temp.remendar('public.admin_listar_gorjetas(timestamptz,timestamptz)',
$a$COALESCE(d.name, up.name, up.email, ''),$a$, $b$COALESCE(
           CASE t.target
             WHEN 'lavagem' THEN (SELECT w.name FROM public.washers w WHERE w.user_id = t.provider_user_id LIMIT 1)
             WHEN 'limpeza' THEN (SELECT c2.name FROM public.cleaners c2 WHERE c2.user_id = t.provider_user_id LIMIT 1)
             WHEN 'casa' THEN (SELECT p2.name FROM public.casa_profissionais p2 WHERE p2.user_id = t.provider_user_id LIMIT 1)
           END, d.name, up.name, up.email, ''),$b$);

-- Histórico do cliente: a gorjeta dada.
SELECT pg_temp.remendar('public.cliente_servicos_acabados(integer)',
$a$  SELECT * FROM (
$a$, $b$  SELECT t.categoria, t.id, t.titulo, t.profissional, t.estado, t.quando, t.total_cents, t.payment_method,
         t.nota, t.comentario, t.pode_avaliar,
         (SELECT g.amount_cents FROM tips g
           WHERE g.servico_id = t.id AND g.target = t.categoria AND g.status = 'succeeded' LIMIT 1)
    FROM (
$b$);
