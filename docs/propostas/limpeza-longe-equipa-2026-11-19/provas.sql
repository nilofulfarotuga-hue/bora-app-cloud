-- Provas do Bloco E (missão limpeza-longe-e-equipa-2026-11-19). Corre tudo numa transação e DESFAZ no fim
-- (RAISE EXCEPTION PROVA_OK {...}): nada fica gravado e ninguém é chamado. O resultado vem na mensagem do erro.
-- Nota 30/11: depois disto a regra de cancelamento mudou (migração 20261124055354); o passo 8 continua válido
-- (o cliente cancela pela vaga 2 e cai a equipa toda).
DO $p$
DECLARE
  r jsonb := '{}';
  v_cli uuid;
  v_q timestamptz := date_trunc('day', now() + interval '3 days') + interval '9 hours';
  b1 jsonb; b2 jsonb; b3 jsonb;
  v_team uuid; v_rg uuid; v_sis uuid; v_c record; v_nova uuid;
BEGIN
  SELECT id INTO v_cli FROM auth.users
   WHERE email ILIKE '%teste%' AND id NOT IN (SELECT user_id FROM cleaners)
   ORDER BY created_at LIMIT 1;
  r := r || jsonb_build_object('cliente_teste', v_cli);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_cli, 'role', 'authenticated')::text, true);
  PERFORM set_config('request.jwt.claim.sub', v_cli::text, true);

  -- 1) preço: Celorico T4+ Standard (1 profissional) e equipa de 2 × 4 h
  r := r || jsonb_build_object('q_celorico_t4',
        public.cleaning_quote_at('standard','fixed','t4plus',NULL,'single','client',40.6363,-7.3929)
          - 'type_surcharge_cents' - 'recurring_discount_cents');
  r := r || jsonb_build_object('q_equipa_2x4h',
        public.cleaning_quote_team('standard','hourly',NULL,4,'single','client',40.6363,-7.3929,2));

  -- 2) reserva Celorico, 1 profissional, dinheiro
  b1 := public.create_cleaning_booking('standard','fixed','t4plus',NULL,v_q,'single','client','cash',
          'Rua da Prova 1','Celorico da Beira','6360-000',40.6363,-7.3929,'PROVA MISSAO',NULL,'prova1-'||gen_random_uuid());
  r := r || jsonb_build_object('b1_celorico', jsonb_build_object('total', b1->'total_cents',
          'taxa', b1->'travel_fee_cents', 'km', b1->'travel_distance_km', 'equipa', b1->'team_size'));

  -- 3) equipa: Celorico, Standard, 4 h, 2 profissionais, semanal, dinheiro
  b2 := public.create_cleaning_booking('standard','hourly',NULL,4,v_q + interval '2 hours','weekly','client','cash',
          'Rua da Prova 2','Celorico da Beira','6360-000',40.6363,-7.3929,'PROVA MISSAO',NULL,'prova2-'||gen_random_uuid(),2);
  v_team := (b2->>'team_group_id')::uuid;
  v_rg := (b2->>'recurrence_group_id')::uuid;
  r := r || (SELECT jsonb_build_object('b2_equipa', jsonb_agg(jsonb_build_object(
            'vaga', team_slot, 'total', total_cents, 'parte', share_cents, 'ganho', cleaner_earnings_cents,
            'bora', bora_fee_cents, 'taxa', travel_fee_cents, 'total_equipa', team_total_cents,
            'oferta_a', offer_cleaner_id) ORDER BY team_slot))
             FROM cleaning_bookings WHERE team_group_id = v_team);

  -- 4) Guarda centro (sem taxa) e Pinhel (fora)
  b3 := public.create_cleaning_booking('standard','fixed','t2',NULL,v_q + interval '1 day','single','client','cash',
          'Rua da Prova 3','Guarda','6300-000',40.5373,-7.2676,'PROVA MISSAO',NULL,'prova3-'||gen_random_uuid());
  r := r || jsonb_build_object('b3_guarda', jsonb_build_object('total', b3->'total_cents', 'taxa', b3->'travel_fee_cents'));
  BEGIN
    PERFORM public.create_cleaning_booking('standard','fixed','t2',NULL,v_q + interval '1 day','single','client','cash',
          'Rua da Prova 4','Pinhel','6400-000',40.7740,-7.0630,'PROVA MISSAO',NULL,'prova4-'||gen_random_uuid());
    r := r || jsonb_build_object('pinhel', 'CRIOU (errado)');
  EXCEPTION WHEN OTHERS THEN
    r := r || jsonb_build_object('pinhel', sqlerrm);
  END;

  -- 5) pagamento da equipa: a vaga 1 fica paga → a vaga 2 também (gatilho)
  UPDATE cleaning_bookings SET payment_status = 'held' WHERE team_group_id = v_team AND team_slot = 1;
  r := r || (SELECT jsonb_build_object('pagamento_irma', payment_status)
               FROM cleaning_bookings WHERE team_group_id = v_team AND team_slot = 2);
  UPDATE cleaning_bookings SET payment_status = 'unpaid' WHERE team_group_id = v_team;

  -- 6) uma profissional desiste → só a vaga dela volta a tocar
  SELECT id INTO v_sis FROM cleaning_bookings WHERE team_group_id = v_team AND team_slot = 2;
  SELECT c.id, c.user_id INTO v_c FROM cleaners c
   WHERE c.approval_status = 'approved'
     AND c.id NOT IN (SELECT coalesce(cleaner_id, offer_cleaner_id) FROM cleaning_bookings
                       WHERE team_group_id = v_team AND coalesce(cleaner_id, offer_cleaner_id) IS NOT NULL)
   LIMIT 1;
  IF v_c.id IS NOT NULL THEN
    UPDATE cleaning_bookings SET cleaner_id = v_c.id, status = 'accepted',
           offer_cleaner_id = NULL, offer_expires_at = NULL WHERE id = v_sis;
    PERFORM set_config('request.jwt.claims', json_build_object('sub', v_c.user_id, 'role', 'authenticated')::text, true);
    PERFORM set_config('request.jwt.claim.sub', v_c.user_id::text, true);
    PERFORM public.cancel_cleaning_booking(v_sis, 'prova: desisto', false);
    r := r || (SELECT jsonb_build_object('desistencia', jsonb_agg(jsonb_build_object(
              'vaga', team_slot, 'estado', status, 'com_profissional', cleaner_id IS NOT NULL,
              'oferta_nova', offer_cleaner_id) ORDER BY team_slot))
               FROM cleaning_bookings WHERE team_group_id = v_team);
    PERFORM set_config('request.jwt.claims', json_build_object('sub', v_cli, 'role', 'authenticated')::text, true);
    PERFORM set_config('request.jwt.claim.sub', v_cli::text, true);
  ELSE
    r := r || jsonb_build_object('desistencia', 'sem profissional aprovada para a prova');
  END IF;

  -- 7) série: a visita seguinte nasce com a equipa e a taxa
  UPDATE cleaning_bookings SET scheduled_at = now() - interval '6 days' + interval '2 hours'
   WHERE recurrence_group_id = v_rg;
  PERFORM public.generate_recurring_bookings();
  r := r || (SELECT jsonb_build_object('serie_seguinte', jsonb_agg(jsonb_build_object(
            'vaga', team_slot, 'total', total_cents, 'parte', share_cents, 'taxa', travel_fee_cents,
            'equipa', team_size) ORDER BY team_slot))
             FROM cleaning_bookings WHERE recurrence_group_id = v_rg AND team_group_id <> v_team);

  -- 8) o cliente cancela pela vaga 2 → cai a equipa toda
  SELECT id INTO v_nova FROM cleaning_bookings
   WHERE recurrence_group_id = v_rg AND team_group_id <> v_team AND team_slot = 2;
  IF v_nova IS NOT NULL THEN
    PERFORM public.cancel_cleaning_booking(v_nova, 'prova: cliente cancela', false);
    r := r || (SELECT jsonb_build_object('cancela_cliente', jsonb_agg(jsonb_build_object(
              'vaga', team_slot, 'estado', status) ORDER BY team_slot))
               FROM cleaning_bookings WHERE recurrence_group_id = v_rg AND team_group_id <> v_team);
  END IF;

  -- tudo desfeito: nada fica gravado, ninguém é chamado
  RAISE EXCEPTION 'PROVA_OK %', r::text;
END $p$;
