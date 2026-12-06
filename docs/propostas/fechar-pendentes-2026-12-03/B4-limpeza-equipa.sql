-- =====================================================================================
-- fechar-pendentes-2026-12-03 · B4 · limpeza em equipa (erros de 19/11 nunca corrigidos)
-- Escrito pelo Claude Code na nuvem (só leitura no Supabase). APLICA: a Claude.ai.
-- Lido no ar a 03/12: as 3 funções abaixo ainda não sabem de equipas. 0 equipas em
-- produção até hoje (SELECT 03/12), por isso ainda não apanhou ninguém.
-- Depois de aplicar: copiar para supabase/migrations/<versão>_limpeza_equipa_avisos.sql.
-- =====================================================================================

-- -------------------------------------------------------------------------------------
-- PARTE 1 — SÓ AVISO. APLICADA pela Claude.ai a 03/12 (migração 20261203213107_limpeza_equipa_lembrete_unico,
-- já em supabase/migrations/). o cliente recebia um lembrete por cada
-- profissional da equipa (24 h e 2 h). Agora recebe um por equipa; cada profissional
-- continua a receber o seu.
-- -------------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public._cleaning_cron_reminders_24h()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_count int := 0; v_rec record;
BEGIN
  IF NOT public._cleaning_setting_bool('cleaning_reminder_24h_enabled', true) THEN RETURN 0; END IF;
  FOR v_rec IN
    SELECT b.*, c.user_id AS cleaner_user_id
    FROM cleaning_bookings b LEFT JOIN cleaners c ON c.id = b.cleaner_id
    WHERE b.status = 'accepted' AND b.reminder_24h_sent_at IS NULL
      AND b.scheduled_at BETWEEN now() + interval '23 hours' AND now() + interval '25 hours'
    ORDER BY b.team_slot NULLS FIRST
  LOOP
    -- 03/12/2026: numa equipa o cliente recebe UM lembrete (o da primeira vaga lembrada).
    IF v_rec.team_group_id IS NULL OR NOT EXISTS (
         SELECT 1 FROM cleaning_bookings s
         WHERE s.team_group_id = v_rec.team_group_id
           AND s.id <> v_rec.id
           AND s.reminder_24h_sent_at IS NOT NULL) THEN
      PERFORM public._cleaning_notify_user(v_rec.client_user_id, 'cleaning_reminder',
        'Limpeza amanhã 🧹',
        'A tua limpeza é amanhã às ' ||
        to_char(v_rec.scheduled_at AT TIME ZONE 'Europe/Lisbon', 'HH24:MI') || '.',
        v_rec.id::text);
    END IF;
    PERFORM public._cleaning_notify_user(v_rec.cleaner_user_id, 'cleaning_reminder',
      'Limpeza amanhã 🧹',
      'Tens uma limpeza amanhã às ' ||
      to_char(v_rec.scheduled_at AT TIME ZONE 'Europe/Lisbon', 'HH24:MI') || ' em ' ||
      v_rec.address_city || '.',
      v_rec.id::text);
    UPDATE cleaning_bookings SET reminder_24h_sent_at = now() WHERE id = v_rec.id;
    v_count := v_count + 1;
  END LOOP;
  RETURN v_count;
END $function$;

CREATE OR REPLACE FUNCTION public._cleaning_cron_reminders_2h()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_count int := 0; v_rec record;
BEGIN
  IF NOT public._cleaning_setting_bool('cleaning_reminder_2h_enabled', true) THEN RETURN 0; END IF;
  FOR v_rec IN
    SELECT b.*, c.user_id AS cleaner_user_id
    FROM cleaning_bookings b LEFT JOIN cleaners c ON c.id = b.cleaner_id
    WHERE b.status = 'accepted' AND b.reminder_2h_sent_at IS NULL
      AND b.scheduled_at BETWEEN now() + interval '90 minutes' AND now() + interval '150 minutes'
    ORDER BY b.team_slot NULLS FIRST
  LOOP
    -- 03/12/2026: numa equipa o cliente recebe UM lembrete.
    IF v_rec.team_group_id IS NULL OR NOT EXISTS (
         SELECT 1 FROM cleaning_bookings s
         WHERE s.team_group_id = v_rec.team_group_id
           AND s.id <> v_rec.id
           AND s.reminder_2h_sent_at IS NOT NULL) THEN
      PERFORM public._cleaning_notify_user(v_rec.client_user_id, 'cleaning_reminder',
        'Limpeza daqui a 2 horas',
        'A tua limpeza começa às ' ||
        to_char(v_rec.scheduled_at AT TIME ZONE 'Europe/Lisbon', 'HH24:MI') || '.',
        v_rec.id::text);
    END IF;
    PERFORM public._cleaning_notify_user(v_rec.cleaner_user_id, 'cleaning_reminder',
      'Limpeza daqui a 2 horas',
      'Começa às ' || to_char(v_rec.scheduled_at AT TIME ZONE 'Europe/Lisbon', 'HH24:MI') ||
      ' — ' || v_rec.address_street || ', ' || v_rec.address_city || '.',
      v_rec.id::text);
    UPDATE cleaning_bookings SET reminder_2h_sent_at = now() WHERE id = v_rec.id;
    v_count := v_count + 1;
  END LOOP;
  RETURN v_count;
END $function$;

-- Prova (transação desfeita, não toca a ninguém se não houver reservas na janela):
--   begin; select public._cleaning_cron_reminders_24h(); rollback;
-- e confirmar no corpo: select pg_get_functiondef('public._cleaning_cron_reminders_24h'::regproc) ilike '%team_group_id%';

-- -------------------------------------------------------------------------------------
-- PARTE 2 — ⚠️ MEXE EM REEMBOLSO (payment_status 'estornado'): precisa do "autorizo" do
-- Danilo. Cancelar a vaga 1 no painel (admin_cancel_cleaning) não cancelava as irmãs: as
-- profissionais das vagas 2..N continuavam marcadas e iam a uma casa sem limpeza paga.
-- Agora, cancelar a vaga 1 cancela a equipa toda (igual ao cancel_cleaning_booking do
-- cliente); cancelar uma irmã continua a cancelar só essa vaga. O estorno continua a ser
-- só o da vaga 1 (é ela que tem o total pago); as irmãs só copiam o estado.
-- -------------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.admin_cancel_cleaning(p_booking_id uuid, p_reason text DEFAULT ''::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_b cleaning_bookings; v_s record;
BEGIN
  PERFORM public._admin_op_guard();
  SELECT * INTO v_b FROM cleaning_bookings WHERE id = p_booking_id FOR UPDATE;
  IF v_b.id IS NULL THEN RAISE EXCEPTION 'booking_not_found'; END IF;
  IF v_b.status NOT IN ('scheduled','accepted','on_the_way','in_progress','done') THEN
    RAISE EXCEPTION 'cannot_cancel_from_%', v_b.status;
  END IF;

  UPDATE cleaning_bookings
  SET status = 'cancelled_client', cancelled_at = now(), cancelled_by = 'admin',
      cancel_reason = COALESCE(NULLIF(p_reason,''), 'cancelado_pelo_suporte'),
      cancel_fee_cents = 0,
      payment_status = CASE WHEN payment_status = 'held' THEN 'estornado' ELSE payment_status END,
      offer_cleaner_id = NULL, offer_expires_at = NULL
  WHERE id = p_booking_id;

  PERFORM public.log_admin_action('cleaning_cancelled', 'cleaning_booking', p_booking_id::text,
    jsonb_build_object('reason', p_reason, 'previous_status', v_b.status));

  PERFORM public._cleaning_notify_user(v_b.client_user_id, 'cleaning_cancelled',
    'Limpeza cancelada pelo suporte',
    'A tua limpeza foi cancelada pela equipa Bora. Sem qualquer custo.', p_booking_id::text);
  IF v_b.cleaner_id IS NOT NULL THEN
    PERFORM public._cleaning_notify_user(
      (SELECT user_id FROM cleaners WHERE id = v_b.cleaner_id),
      'cleaning_cancelled', 'Limpeza cancelada pelo suporte',
      'Uma limpeza da tua agenda foi cancelada pela equipa Bora.', p_booking_id::text);
  END IF;

  -- 03/12/2026: a vaga 1 leva a equipa toda (as irmãs não têm pagamento próprio).
  IF v_b.team_group_id IS NOT NULL AND COALESCE(v_b.team_size, 1) > 1
     AND COALESCE(v_b.team_slot, 1) = 1 THEN
    FOR v_s IN
      SELECT id, status, cleaner_id FROM cleaning_bookings
      WHERE team_group_id = v_b.team_group_id AND id <> v_b.id
        AND status IN ('scheduled','accepted','on_the_way','in_progress','done')
      FOR UPDATE
    LOOP
      UPDATE cleaning_bookings
      SET status = 'cancelled_client', cancelled_at = now(), cancelled_by = 'admin',
          cancel_reason = COALESCE(NULLIF(p_reason,''), 'cancelado_pelo_suporte'),
          cancel_fee_cents = 0,
          payment_status = CASE WHEN payment_status = 'held' THEN 'estornado' ELSE payment_status END,
          offer_cleaner_id = NULL, offer_expires_at = NULL
      WHERE id = v_s.id;
      PERFORM public.log_admin_action('cleaning_cancelled', 'cleaning_booking', v_s.id::text,
        jsonb_build_object('reason', p_reason, 'previous_status', v_s.status,
                           'equipa_da_vaga_1', p_booking_id));
      IF v_s.cleaner_id IS NOT NULL THEN
        PERFORM public._cleaning_notify_user(
          (SELECT user_id FROM cleaners WHERE id = v_s.cleaner_id),
          'cleaning_cancelled', 'Limpeza cancelada pelo suporte',
          'Uma limpeza da tua agenda foi cancelada pela equipa Bora.', v_s.id::text);
      END IF;
    END LOOP;
  END IF;

  RETURN (SELECT to_jsonb(b) FROM cleaning_bookings b WHERE b.id = p_booking_id);
END $function$;

-- -------------------------------------------------------------------------------------
-- PARTE 3 — ⚠️ MEXE EM REEMBOLSO E ACERTO: SÓ PROPOSTA, SEM SQL PARA APLICAR.
-- O cron _cleaning_cron_expire_no_cleaner cancela a vaga 1 (a que tem o total pago e o
-- pagamento) quando fica sem profissional, mesmo que a vaga 2 tenha profissional. A app
-- já corrige o ECRÃ (pedido de revisão ai/2026-12-03-limpeza-equipa-avisos: a lista do
-- cliente mostra a primeira vaga viva). No servidor falta decidir com o Danilo:
--   (a) promover a irmã com profissional a vaga 1: passar total_cents/payment_* para ela
--       e devolver só a share_cents da vaga que caiu; ou
--   (b) deixar a vaga 1 como "carteira" da equipa: não mudar o status para cancelado,
--       só marcar a vaga como sem profissional (cleaner_id NULL) e devolver a share_cents.
-- Enquanto não se decide, cancelar pelo cliente a partir de uma irmã (cancel_cleaning_booking
-- cancela pela vaga 1, já cancelada) pode recusar: conferir no corpo antes de escolher.
-- =====================================================================================
