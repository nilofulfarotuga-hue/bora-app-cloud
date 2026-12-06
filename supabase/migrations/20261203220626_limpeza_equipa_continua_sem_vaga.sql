CREATE OR REPLACE FUNCTION public._cleaning_equipa_sem_profissional(
  p_team uuid, p_corte timestamptz, p_grace_min int, p_late_min int)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY INVOKER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_s1        cleaning_bookings;   -- a vaga 1 antes de mexer
  v_nova      cleaning_bookings;   -- a irmã que passa a vaga 1 (se for preciso)
  v_caem      int;
  v_caem_ids  uuid[];
  v_parte     int;                 -- soma das share_cents das vagas que caem
  v_vivas     int;
  v_comecou   boolean;
  v_caiu_s1   boolean;
  v_especial  boolean;
  v_pago      boolean;
  v_novo      int;
  v_slot_irma int;
  v_quando    text;
  v_sem_custo boolean;
  v_principal uuid;
BEGIN
  IF COALESCE(auth.role(), '') IN ('anon', 'authenticated') THEN
    RAISE EXCEPTION 'so_servidor' USING ERRCODE = '42501';
  END IF;

  -- Prende a equipa toda; se alguém a estiver a mexer (ex.: profissional a aceitar), tenta no minuto seguinte.
  PERFORM 1 FROM cleaning_bookings WHERE team_group_id = p_team ORDER BY team_slot FOR UPDATE NOWAIT;

  SELECT * INTO v_s1 FROM cleaning_bookings WHERE team_group_id = p_team AND team_slot = 1;
  IF v_s1.id IS NULL THEN RETURN 0; END IF;

  SELECT count(*), COALESCE(array_agg(id), '{}'), COALESCE(sum(COALESCE(share_cents, 0)), 0)
    INTO v_caem, v_caem_ids, v_parte
    FROM cleaning_bookings
   WHERE team_group_id = p_team AND status = 'scheduled' AND cleaner_id IS NULL AND scheduled_at < p_corte;
  IF v_caem = 0 THEN RETURN 0; END IF;

  SELECT count(*), COALESCE(bool_or(started_at IS NOT NULL OR status IN ('in_progress', 'done', 'completed')), false)
    INTO v_vivas, v_comecou
    FROM cleaning_bookings
   WHERE team_group_id = p_team AND cleaner_id IS NOT NULL AND status NOT LIKE 'cancelled%';

  v_caiu_s1  := v_s1.id = ANY (v_caem_ids);
  v_especial := v_s1.plan_id IS NOT NULL OR v_s1.checkin_vale_id IS NOT NULL
                OR COALESCE(v_s1.checkin_premio_cents, 0) > 0 OR v_s1.payment_method = 'premio';
  v_pago     := v_s1.payment_method <> 'cash' AND v_s1.payment_status = 'held';
  v_quando   := to_char(v_s1.scheduled_at AT TIME ZONE 'Europe/Lisbon', 'DD/MM às HH24:MI');

  -- ── 1. Ninguém aceitou: cai a equipa toda (um aviso só) ─────────────────────────────
  IF v_vivas = 0 THEN
    UPDATE cleaning_bookings
       SET status = 'cancelled_no_cleaner', cancelled_at = now(), cancel_reason = 'no_cleaner_found',
           offer_cleaner_id = NULL, offer_expires_at = NULL
     WHERE id = ANY (v_caem_ids);

    PERFORM public._cleaning_notify_admin('Limpeza sem profissional',
      'Equipa ' || left(p_team::text, 8) || ' (' || v_s1.team_size || ' vagas, ' || v_quando || '): ninguém aceitou e foi cancelada.' ||
      CASE WHEN v_s1.plan_id IS NOT NULL THEN ' Visita de plano: a devolução é automática.'
           WHEN v_pago THEN ' Devolver ao cliente o total: ' || (v_s1.total_cents / 100.0)::numeric(10,2) || ' EUR'
                || ' (pagamento ' || COALESCE(v_s1.stripe_payment_intent_id, '?') || ', conta ' || COALESCE(v_s1.stripe_account, '?')
                || '). Confirma no Stripe que ainda não foi devolvido.'
           ELSE '' END);

    PERFORM public._cleaning_notify_user(v_s1.client_user_id, 'cleaning_no_cleaner', 'Limpeza cancelada',
      'Não conseguimos encontrar profissionais para a limpeza de ' || v_quando ||
      '. O pedido foi cancelado. Pedimos desculpa pelo incómodo.', v_s1.id::text);
    RETURN v_caem;
  END IF;

  -- ── 3. Plano ou prémio do check-in: não se mexe em valores, decide uma pessoa ─────────
  IF v_especial THEN
    UPDATE cleaning_bookings
       SET status = 'cancelled_no_cleaner', cancelled_at = now(), cancel_reason = 'no_cleaner_found',
           offer_cleaner_id = NULL, offer_expires_at = NULL
     WHERE id = ANY (v_caem_ids);

    PERFORM public._cleaning_notify_admin('⚠️ URGENTE: equipa incompleta (decidir à mão)',
      'Equipa ' || left(p_team::text, 8) || ' (' || v_quando || '): ' || v_caem || ' de ' || v_s1.team_size ||
      ' vagas sem profissional, ' || v_vivas || ' a trabalhar.' ||
      CASE WHEN v_s1.plan_id IS NOT NULL AND v_caiu_s1
             THEN ' É visita de PLANO e caiu a vaga 1: o plano devolve sozinho a visita TODA ao cartão (regra antiga),'
                  || ' mas há profissional a trabalhar. Decide no painel se se cobra a parte dela.'
           WHEN v_s1.plan_id IS NOT NULL
             THEN ' É visita de PLANO: o plano devolve sozinho a parte das vagas vazias. Confirma no painel.'
           ELSE ' Tem PRÉMIO do check-in' || CASE WHEN v_caiu_s1 THEN ' e caiu a vaga 1 (a do pagamento)' ELSE '' END
                || '. A app não mexeu em valores: acerta no painel.' END ||
      ' Parte das vagas vazias: ' || (v_parte / 100.0)::numeric(10,2) || ' EUR.');

    PERFORM public._cleaning_notify_user(v_s1.client_user_id, 'cleaning_no_cleaner', 'Equipa incompleta',
      'Não conseguimos profissional para ' || v_caem || CASE WHEN v_caem = 1 THEN ' vaga' ELSE ' vagas' END ||
      ' da limpeza de ' || v_quando || '. A limpeza continua com quem aceitou e essa parte não é cobrada.' ||
      ' Pedimos desculpa pelo incómodo.', v_s1.id::text);
    RETURN v_caem;
  END IF;

  -- ── 2. Continua com quem aceitou; o cliente paga só essas vagas ─────────────────────
  v_novo := GREATEST(COALESCE(v_s1.total_cents, 0) - v_parte, 0);
  v_principal := v_s1.id;

  IF v_caiu_s1 THEN
    SELECT * INTO v_nova FROM cleaning_bookings
     WHERE team_group_id = p_team AND cleaner_id IS NOT NULL AND status NOT LIKE 'cancelled%'
     ORDER BY team_slot LIMIT 1;
    v_slot_irma := v_nova.team_slot;
    v_principal := v_nova.id;

    -- (1) a vaga 1 sai do grupo por instantes e larga a chave (índices únicos)
    UPDATE cleaning_bookings SET team_group_id = NULL, idempotency_key = NULL WHERE id = v_s1.id;

    -- (2) a irmã passa a vaga 1 e herda a carteira da equipa
    UPDATE cleaning_bookings
       SET team_slot = 1,
           total_cents = v_novo,
           team_total_cents = v_novo,
           payment_method = v_s1.payment_method,
           payment_status = v_s1.payment_status,
           stripe_payment_intent_id = v_s1.stripe_payment_intent_id,
           stripe_account = v_s1.stripe_account,
           idempotency_key = v_s1.idempotency_key,
           payment_requested_at = v_s1.payment_requested_at,
           payment_request_count = v_s1.payment_request_count
     WHERE id = v_nova.id;

    -- (3) a que caiu volta ao grupo com o lugar da irmã e fica só com a sua parte
    UPDATE cleaning_bookings
       SET team_group_id = p_team, team_slot = v_slot_irma, total_cents = 0
     WHERE id = v_s1.id;
  ELSE
    UPDATE cleaning_bookings SET total_cents = v_novo WHERE id = v_s1.id;
  END IF;

  UPDATE cleaning_bookings SET team_total_cents = v_novo WHERE team_group_id = p_team;

  UPDATE cleaning_bookings
     SET status = 'cancelled_no_cleaner', cancelled_at = now(), cancel_reason = 'no_cleaner_found',
         offer_cleaner_id = NULL, offer_expires_at = NULL
   WHERE id = ANY (v_caem_ids);

  -- O cancelamento do cliente não tem taxa se ninguém começou e a profissional já passou da
  -- tolerância de atraso (cancel_cleaning_booking: cleaning_pro_late_no_fee_minutes).
  v_sem_custo := NOT v_comecou AND p_grace_min >= p_late_min;

  PERFORM public._cleaning_notify_admin('Limpeza sem profissional',
    'Equipa ' || left(p_team::text, 8) || ' (' || v_quando || '): ' || v_caem || ' de ' || v_s1.team_size ||
    ' vagas sem profissional; continua com ' || v_vivas || '.' ||
    CASE WHEN v_caiu_s1 THEN ' A vaga 1 passou para a antiga vaga ' || v_slot_irma || ' (' || left(v_nova.id::text, 8) || ').' ELSE '' END ||
    ' Novo total: ' || (v_novo / 100.0)::numeric(10,2) || ' EUR.' ||
    CASE WHEN v_pago THEN ' Devolver ao cliente ' || (v_parte / 100.0)::numeric(10,2) || ' EUR'
              || ' (pagamento ' || COALESCE(v_s1.stripe_payment_intent_id, '?') || ', conta ' || COALESCE(v_s1.stripe_account, '?')
              || '). Confirma no Stripe que ainda não foi devolvido.'
         ELSE '' END);

  PERFORM public._cleaning_notify_user(v_s1.client_user_id, 'cleaning_no_cleaner', 'Equipa incompleta',
    'Não conseguimos profissional para ' || v_caem || CASE WHEN v_caem = 1 THEN ' vaga' ELSE ' vagas' END ||
    ' da limpeza de ' || v_quando || '. A limpeza continua com ' || v_vivas ||
    CASE WHEN v_vivas = 1 THEN ' profissional e só pagas essa vaga: ' ELSE ' profissionais e só pagas essas vagas: ' END ||
    CASE WHEN v_pago THEN 'vamos devolver-te ' || (v_parte / 100.0)::numeric(10,2) || ' €.'
         ELSE 'o novo total é ' || (v_novo / 100.0)::numeric(10,2) || ' €.' END ||
    CASE WHEN v_sem_custo THEN ' Se preferires, podes cancelar o resto na app, sem custo.' ELSE '' END,
    v_principal::text);

  RETURN v_caem;
END $function$;


CREATE OR REPLACE FUNCTION public._cleaning_cron_expire_no_cleaner()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_grace int := public._cleaning_setting_int('cleaning_no_cleaner_grace_min', 15);
  v_late  int := public._cleaning_setting_int('cleaning_pro_late_no_fee_minutes', 15);
  v_corte timestamptz := now() - make_interval(mins => v_grace);
  v_count int := 0;
  v_team  uuid;
  v_rec   record;
BEGIN
  -- 03/12/2026 (B4 parte 3): cada equipa é tratada de uma vez (regra Handy/Uber),
  -- ver _cleaning_equipa_sem_profissional. A lista das equipas não prende linhas: quem prende
  -- (com NOWAIT) é a ajudante, para o cursor nunca tentar prender uma linha que ela já mudou.
  FOR v_team IN
    SELECT DISTINCT team_group_id
    FROM cleaning_bookings
    WHERE status = 'scheduled'
      AND cleaner_id IS NULL
      AND scheduled_at < v_corte
      AND team_group_id IS NOT NULL
      AND team_size > 1
  LOOP
    BEGIN
      v_count := v_count + public._cleaning_equipa_sem_profissional(v_team, v_corte, v_grace, v_late);
    EXCEPTION
      WHEN lock_not_available THEN
        NULL;  -- alguém está a mexer nesta equipa agora: fica para o minuto seguinte
      WHEN OTHERS THEN
        -- uma equipa com problema não pára as outras nem as limpezas individuais; o erro fica no registo
        RAISE WARNING '_cleaning_cron_expire_no_cleaner: equipa % falhou: %', v_team, SQLERRM;
    END;
  END LOOP;

  -- Limpezas de uma só profissional: igual a antes.
  FOR v_rec IN
    SELECT id, client_user_id, scheduled_at
    FROM cleaning_bookings
    WHERE status = 'scheduled'
      AND cleaner_id IS NULL
      AND scheduled_at < v_corte
      AND (team_group_id IS NULL OR team_size <= 1)
    FOR UPDATE SKIP LOCKED
  LOOP
    UPDATE cleaning_bookings
    SET status = 'cancelled_no_cleaner',
        cancelled_at = now(),
        cancel_reason = 'no_cleaner_found',
        offer_cleaner_id = NULL,
        offer_expires_at = NULL
    WHERE id = v_rec.id;

    PERFORM public._cleaning_notify_user(
      v_rec.client_user_id,
      'cleaning_no_cleaner',
      'Limpeza cancelada',
      'Não conseguimos encontrar uma profissional para a limpeza de ' ||
      to_char(v_rec.scheduled_at AT TIME ZONE 'Europe/Lisbon', 'DD/MM às HH24:MI') ||
      '. O pedido foi cancelado. Pedimos desculpa pelo incómodo.',
      v_rec.id::text);

    v_count := v_count + 1;
  END LOOP;
  RETURN v_count;
END $function$;
