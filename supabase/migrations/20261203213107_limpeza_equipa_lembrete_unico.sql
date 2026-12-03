-- Missão fechar-pendentes-2026-12-03, B4 parte 1 (só avisos): numa equipa o cliente recebe UM lembrete de 24 h / 2 h.
CREATE OR REPLACE FUNCTION public._cleaning_cron_reminders_24h()
 RETURNS integer LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public'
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
    -- 03/12/2026: numa equipa o cliente recebe UM lembrete.
    IF v_rec.team_group_id IS NULL OR NOT EXISTS (
         SELECT 1 FROM cleaning_bookings s
         WHERE s.team_group_id = v_rec.team_group_id AND s.id <> v_rec.id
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
 RETURNS integer LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public'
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
         WHERE s.team_group_id = v_rec.team_group_id AND s.id <> v_rec.id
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
