CREATE TABLE IF NOT EXISTS public.embaixador_premios (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  code text NOT NULL REFERENCES public.embaixadores(code) ON UPDATE CASCADE,
  embaixador_user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  cliente_user_id uuid NOT NULL UNIQUE,
  pedido_id text,
  valor_cents integer NOT NULL CHECK (valor_cents >= 0),
  ganho_em timestamptz NOT NULL DEFAULT now()
);
COMMENT ON TABLE public.embaixador_premios IS 'Prémio de quem entregou o panfleto: 1 linha por cliente novo com 1.º pedido feito. cliente_user_id é único: cada cliente só paga prémio uma vez, a um só código.';
CREATE INDEX IF NOT EXISTS embaixador_premios_emb_idx ON public.embaixador_premios (embaixador_user_id, ganho_em);
ALTER TABLE public.embaixador_premios ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.embaixador_premios FROM anon, authenticated;
ALTER TABLE public.casa_acertos_semanais ADD COLUMN IF NOT EXISTS premios_cents integer NOT NULL DEFAULT 0;

-- 1.º pedido passa a contar também Casa, Limpeza e Lavagem (o panfleto anuncia-as)
DO $mig$
DECLARE d text; n text;
BEGIN
  d := pg_get_viewdef('public.vw_embaixador_ipg'::regclass, true);
  n := regexp_replace(d, '(o\.user_id IS NOT NULL)(\s*\), primeiro AS)', E'\\1
        UNION ALL
         SELECT s.uid, s.pid, s.em, "right"(regexp_replace(COALESCE(su.phone, \'\'), \'\\\\D\', \'\', \'g\'), 9),
            lower(regexp_replace(TRIM(BOTH FROM s.mor), \'\\\\s+\', \' \', \'g\'))
           FROM ( SELECT c.client_user_id AS uid, c.id::text AS pid, COALESCE(c.confirmed_at, c.created_at) AS em, concat_ws(\' \', c.address_street, c.address_postal, c.address_city) AS mor
                    FROM casa_pedidos c WHERE c.estado = \'confirmado\' AND NOT COALESCE(c.is_test_order, false) AND NOT COALESCE(c.reembolso_pendente, false)
                  UNION ALL
                  SELECT l.client_user_id, l.id::text, COALESCE(l.completed_at, l.created_at), concat_ws(\' \', l.address_street, l.address_postal, l.address_city)
                    FROM cleaning_bookings l WHERE l.status = \'completed\' AND l.payment_status <> \'unpaid\' AND NOT COALESCE(l.is_test_order, false)
                  UNION ALL
                  SELECT w.client_user_id, w.id::text, COALESCE(w.completed_at, w.created_at), concat_ws(\' \', w.address_street, w.address_postal, w.address_city)
                    FROM carwash_bookings w WHERE w.status = \'completed\' AND w.payment_status <> \'unpaid\' AND NOT COALESCE(w.is_test_order, false)) s
             LEFT JOIN users su ON su.id = s.uid
          WHERE s.uid IS NOT NULL\\2');
  IF n = d THEN RAISE EXCEPTION 'vista nao mudou'; END IF;
  EXECUTE 'CREATE OR REPLACE VIEW public.vw_embaixador_ipg WITH (security_invoker=true) AS ' || n;
END $mig$;

CREATE OR REPLACE FUNCTION public._embaixador_avisar(p_user uuid, p_titulo text, p_corpo text)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$
BEGIN
  IF EXISTS (SELECT 1 FROM casa_profissionais WHERE user_id = p_user) THEN
    PERFORM public._casa_notificar(p_user, 'handyman', 'casa_status', p_titulo, p_corpo, NULL);
  ELSIF EXISTS (SELECT 1 FROM cleaners WHERE user_id = p_user) THEN
    PERFORM public._cleaning_notify_user(p_user, 'cleaning_status', p_titulo, p_corpo, NULL);
  ELSIF EXISTS (SELECT 1 FROM washers WHERE user_id = p_user) THEN
    PERFORM public._carwash_notify_user(p_user, 'carwash_status', p_titulo, p_corpo, NULL);
  ELSE
    PERFORM public._push_in_app_notification(p_user, 'embaixador', p_titulo, p_corpo, NULL);
  END IF;
END $f$;

CREATE OR REPLACE FUNCTION public._embaixador_avaliar(p_cliente uuid)
RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$
DECLARE r record; v_ja int; v_id uuid; v_eur text;
BEGIN
  SELECT v.code, v.pedido_id, e.user_id AS emb, e.valor_por_cliente_cents AS val, e.teto_semana_cents AS teto
    INTO r FROM vw_embaixador_ipg v JOIN embaixadores e ON e.code = v.code
   WHERE v.user_id = p_cliente AND v.motivo_exclusao IS NULL
   ORDER BY v.usou_em LIMIT 1;
  IF r.code IS NULL OR r.emb IS NULL OR r.val <= 0 THEN RETURN false; END IF;
  SELECT COALESCE(sum(valor_cents), 0) INTO v_ja FROM embaixador_premios
   WHERE code = r.code AND ganho_em >= _casa_inicio_semana(now());
  IF v_ja + r.val > r.teto THEN RETURN false; END IF;
  INSERT INTO embaixador_premios (code, embaixador_user_id, cliente_user_id, pedido_id, valor_cents)
  VALUES (r.code, r.emb, p_cliente, r.pedido_id, r.val)
  ON CONFLICT (cliente_user_id) DO NOTHING RETURNING id INTO v_id;
  IF v_id IS NULL THEN RETURN false; END IF;
  v_eur := replace(to_char(r.val / 100.0, 'FM990.00'), '.', ',') || ' €';
  PERFORM _embaixador_avisar(r.emb, 'Ganhaste ' || v_eur || '!',
    'O cliente que usou o teu código ' || r.code || ' fez o primeiro pedido. Os ' || v_eur || ' entram no teu acerto desta semana.');
  RETURN true;
END $f$;

CREATE OR REPLACE FUNCTION public.trg_embaixador_codigo_usado()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$
DECLARE e embaixadores;
BEGIN
  SELECT * INTO e FROM embaixadores WHERE code = NEW.code;
  IF e.user_id IS NULL OR e.user_id = NEW.user_id THEN RETURN NEW; END IF;
  IF EXISTS (SELECT 1 FROM vw_embaixador_ipg v WHERE v.code = NEW.code AND v.user_id = NEW.user_id
                AND v.motivo_exclusao = 'ainda sem pedido pago entregue')
     AND NOT EXISTS (SELECT 1 FROM promo_code_uses u JOIN embaixadores x ON x.code = u.code
                      WHERE u.user_id = NEW.user_id AND u.id <> NEW.id) THEN
    PERFORM _embaixador_avisar(e.user_id, 'Cliente novo com o teu código!',
      'Um cliente registou-se com o código ' || NEW.code || ' do teu panfleto. Falta só ele fazer o primeiro pedido para ganhares '
      || replace(to_char(e.valor_por_cliente_cents / 100.0, 'FM990.00'), '.', ',') || ' €.');
  END IF;
  RETURN NEW;
EXCEPTION WHEN OTHERS THEN
  INSERT INTO notification_failures (user_id, kind, source, erro) VALUES (NEW.user_id, 'embaixador', 'trg_embaixador_codigo_usado', SQLERRM);
  RETURN NEW;
END $f$;

CREATE OR REPLACE FUNCTION public.trg_embaixador_pedido_feito()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$
DECLARE v_cli uuid;
BEGIN
  v_cli := (to_jsonb(NEW) ->> TG_ARGV[0])::uuid;
  IF v_cli IS NOT NULL AND EXISTS (SELECT 1 FROM promo_code_uses u JOIN embaixadores e ON e.code = u.code WHERE u.user_id = v_cli) THEN
    PERFORM _embaixador_avaliar(v_cli);
  END IF;
  RETURN NEW;
EXCEPTION WHEN OTHERS THEN
  INSERT INTO notification_failures (user_id, kind, source, erro) VALUES (v_cli, 'embaixador', 'trg_embaixador_pedido_feito:' || TG_TABLE_NAME, SQLERRM);
  RETURN NEW;
END $f$;

-- dar dono a um código mais tarde não perde os clientes que já fizeram pedido
CREATE OR REPLACE FUNCTION public.trg_embaixador_dono()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$
DECLARE r record;
BEGIN
  FOR r IN SELECT DISTINCT user_id FROM promo_code_uses WHERE code = NEW.code LOOP
    PERFORM _embaixador_avaliar(r.user_id);
  END LOOP;
  RETURN NEW;
EXCEPTION WHEN OTHERS THEN
  INSERT INTO notification_failures (user_id, kind, source, erro) VALUES (NEW.user_id, 'embaixador', 'trg_embaixador_dono', SQLERRM);
  RETURN NEW;
END $f$;

REVOKE ALL ON FUNCTION public._embaixador_avisar(uuid,text,text), public._embaixador_avaliar(uuid),
  public.trg_embaixador_codigo_usado(), public.trg_embaixador_pedido_feito(), public.trg_embaixador_dono() FROM PUBLIC, anon, authenticated;

CREATE TRIGGER trg_embaixador_codigo_usado AFTER INSERT ON public.promo_code_uses FOR EACH ROW EXECUTE FUNCTION public.trg_embaixador_codigo_usado();
CREATE TRIGGER trg_embaixador_dono AFTER UPDATE OF user_id ON public.embaixadores FOR EACH ROW WHEN (NEW.user_id IS NOT NULL AND NEW.user_id IS DISTINCT FROM OLD.user_id) EXECUTE FUNCTION public.trg_embaixador_dono();
CREATE TRIGGER zzz_embaixador_pedido AFTER UPDATE OF status, payment_status ON public.orders FOR EACH ROW WHEN (NEW.status = 'delivered' AND NEW.payment_status = 'paid') EXECUTE FUNCTION public.trg_embaixador_pedido_feito('user_id');
CREATE TRIGGER zzz_embaixador_pedido AFTER UPDATE OF estado, reembolso_pendente ON public.casa_pedidos FOR EACH ROW WHEN (NEW.estado = 'confirmado') EXECUTE FUNCTION public.trg_embaixador_pedido_feito('client_user_id');
CREATE TRIGGER zzz_embaixador_pedido AFTER UPDATE OF status, payment_status ON public.cleaning_bookings FOR EACH ROW WHEN (NEW.status = 'completed') EXECUTE FUNCTION public.trg_embaixador_pedido_feito('client_user_id');
CREATE TRIGGER zzz_embaixador_pedido AFTER UPDATE OF status, payment_status ON public.carwash_bookings FOR EACH ROW WHEN (NEW.status = 'completed') EXECUTE FUNCTION public.trg_embaixador_pedido_feito('client_user_id');

-- os prémios entram no acerto semanal e no ecrã de ganhos do profissional da Casa
DO $mig$
DECLARE d text; n text;
BEGIN
  d := pg_get_functiondef('public.casa_calcular_acerto(uuid,timestamptz,boolean)'::regprocedure);
  n := replace(d, 'v_net int;', 'v_net int; v_prem int;');
  n := replace(n, 'v_net := v.app_ganho - v.com_mao;', 'SELECT COALESCE(sum(valor_cents), 0)::int INTO v_prem FROM embaixador_premios
   WHERE embaixador_user_id = c.user_id AND ganho_em >= p_week_start AND ganho_em < v_fim;
  v_net := v.app_ganho - v.com_mao + v_prem;');
  n := replace(n, 'IF p_persist AND v.n > 0 THEN', 'IF p_persist AND (v.n > 0 OR v_prem > 0) THEN');
  n := replace(n, 'net_payout_cents, direction)', 'net_payout_cents, direction, premios_cents)');
  n := replace(n, 'v.mao, abs(v_net), v_dir)', 'v.mao, abs(v_net), v_dir, v_prem)');
  n := replace(n, 'direction = EXCLUDED.direction', 'direction = EXCLUDED.direction, premios_cents = EXCLUDED.premios_cents');
  n := replace(n, '''net_payout_cents'', abs(v_net)', '''premios_cents'', v_prem, ''net_payout_cents'', abs(v_net)');
  IF (length(n) - length(replace(n, 'prem', ''))) / 4 < 10 THEN RAISE EXCEPTION 'casa_calcular_acerto nao mudou toda'; END IF;
  EXECUTE n;

  d := pg_get_functiondef('public.casa_calcular_acertos_todos(timestamptz)'::regprocedure);
  n := replace(d, 'AND confirmed_at >= v_ini AND confirmed_at < v_ini + interval ''7 days''', 'AND confirmed_at >= v_ini AND confirmed_at < v_ini + interval ''7 days''
            UNION SELECT c.id FROM casa_profissionais c JOIN embaixador_premios m ON m.embaixador_user_id = c.user_id
            WHERE m.ganho_em >= v_ini AND m.ganho_em < v_ini + interval ''7 days''');
  IF n = d THEN RAISE EXCEPTION 'casa_calcular_acertos_todos nao mudou'; END IF;
  EXECUTE n;

  d := pg_get_functiondef('public.casa_meus_ganhos()'::regprocedure);
  n := replace(d, 's record;', 's record; v_prem int;');
  n := replace(n, 'RETURN jsonb_build_object(
    ''semana''', 'SELECT COALESCE(sum(valor_cents), 0)::int INTO v_prem FROM embaixador_premios
   WHERE embaixador_user_id = c.user_id AND ganho_em >= v_ini;
  RETURN jsonb_build_object(
    ''semana''');
  n := replace(n, '''ganho_cents'', s.ganho,', '''ganho_cents'', s.ganho + v_prem, ''premios_cents'', v_prem,');
  n := replace(n, '''a_receber_cents'', s.a_receber)', '''a_receber_cents'', s.a_receber + v_prem)');
  IF (length(n) - length(replace(n, 'v_prem', ''))) / 6 <> 5 THEN RAISE EXCEPTION 'casa_meus_ganhos nao mudou toda'; END IF;
  EXECUTE n;
END $mig$;
