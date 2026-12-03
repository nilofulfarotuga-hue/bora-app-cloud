-- =====================================================================================
-- B4 PARTE 3 [APLICADA no ar a 03/12 22:18 pela Claude.ai: migração 20261203220626_limpeza_equipa_continua_sem_vaga, prova no ar ok] — Equipa de limpeza: uma vaga fica sem profissional (missão fechar-pendentes-2026-12-03)
-- Decisão do Danilo (03/12, 21:39): "você decide, como os melhores fazem" (regra Handy / Uber).
--
-- O QUE MUDA (só a função do cron _cleaning_cron_expire_no_cleaner + uma ajudante nova):
--   1. Nenhuma vaga com profissional  → cancela a equipa toda (como hoje), com UM aviso ao
--      cliente e UM alerta ao admin com o total a devolver (hoje saía um por vaga).
--   2. Pelo menos uma vaga com profissional → a limpeza continua com quem aceitou:
--        - o cliente paga só as vagas com profissional: o total da equipa desce a parte
--          (share_cents) de cada vaga que caiu;
--        - se o pagamento já estava feito (cartão/MB Way 'held'), o admin recebe o valor exato a
--          devolver, com o PaymentIntent e a conta Stripe (a devolução continua manual, como hoje);
--        - o cliente é avisado do novo total/devolução e de que pode cancelar o resto sem custo
--          (só se diz isto quando é verdade: ninguém começou e a tolerância do cron >= a do atraso);
--        - se a vaga que caiu é a 1, a irmã com profissional e o team_slot mais baixo passa a vaga 1
--          e herda o papel de "carteira da equipa": total_cents, team_total_cents, payment_method,
--          payment_status, stripe_payment_intent_id, stripe_account, idempotency_key e o pedido de
--          pagamento MB Way (payment_requested_at/count). A vaga que caiu fica com o lugar da irmã,
--          total_cents 0 e só a sua share_cents (o que se devolve).
--      Assim cancel_cleaning_booking, cleaning_request_payment, _cleaning_complete (tokens pela
--      vaga 1, sobre o total novo), compute_cleaner_weekly_settlement (por linha, nada muda),
--      o tempo extra e o painel continuam a trabalhar pela vaga 1 sem mudar nada.
--   3. Equipa com visita de PLANO ou com PRÉMIO do check-in → NÃO se mexe em valores
--      automaticamente: cancela as vagas vazias como hoje e manda alerta URGENTE ao admin para
--      decidir à mão. Porquê (o "caminho mais seguro"): nesses dois casos o dinheiro vive noutras
--      tabelas (cleaning_plan_charge_items/refunds e checkin_premios_vales, ligadas ao id da vaga 1).
--      Mudar a vaga 1 obrigava a mexer também nelas; hoje há 0 equipas em produção e 0 equipas de
--      plano ou prémio. A regra principal (cartão, MB Way, dinheiro) fica toda automática.
--
-- PORQUÊ A TROCA DE LUGAR E NÃO "PASSAR A PROFISSIONAL PARA A LINHA DA VAGA 1":
--   a profissional que está a trabalhar veria a reserva dela ser cancelada e a outra aparecer;
--   o chat, as fotos, as ofertas (fechar_oferta) e a garantia estão ligados ao id da reserva dela.
--   Trocar o número da vaga não mexe em nada disso.
--
-- COMO SE FAZ A TROCA SEM PARTIR OS ÍNDICES:
--   cleaning_bookings_team_slot_uq (team_group_id, team_slot) não é adiável e team_chk obriga
--   1 <= team_slot <= team_size <= 10. Em 3 passos: (1) a vaga que caiu sai do grupo por instantes
--   (team_group_id NULL, o índice ignora NULL) e larga a idempotency_key; (2) a irmã passa a slot 1
--   com os campos de pagamento; (3) a que caiu volta ao grupo com o lugar da irmã. Depois o cancelamento.
--
-- GATILHOS QUE CORREM NESTAS ESCRITAS (vistos um a um no ar a 03/12):
--   trg_cleaning_team_paid / trg_cleaning_paid_offer: só unpaid→held; a irmã já tem o mesmo
--     payment_status da vaga 1 (o team_paid copiou-o), por isso não disparam; se disparassem, a
--     irmã tem profissional (paid_offer não oferece) e as outras irmãs passam a held (correto).
--   prémio (guarda_campos / guarda_pagamento / limpeza_cancelada): equipas com prémio ficam de fora (3).
--   plano (visita_caiu / profissional_fixa): equipas de plano ficam de fora (3).
--   trg_cleaning_notify_admin_cancel: só cancelled_by client/cleaner; aqui fica NULL (como hoje).
--   trg_fechar_oferta_limpeza: fecha a oferta pendente da vaga vazia como 'sem_resposta' (como hoje).
--
-- SEGURANÇA: a ajudante é SECURITY INVOKER e tem guarda (recusa anon/authenticated); só o cron
-- (postgres, SECURITY DEFINER) a chama. Sem DROP, REVOKE, DELETE nem TRUNCATE.
-- ⚠️ MEXE EM VALORES COBRADOS (total da equipa). Autorizado pela decisão do Danilo de 03/12 21:39
--    acima; quem aplica é a Claude.ai.
-- =====================================================================================

-- PROVA JÁ FEITA (Claude Code, 03/12, Postgres 16 local com a tabela, os índices, o team_chk e os
-- gatilhos copiados do ar com pg_get_functiondef): a PROVA do fim deste ficheiro dá a antiga vaga 2
-- como vaga 1 (accepted, total 4500, held, pi_prova_p3, conta empresa, com a chave) e a antiga vaga 1
-- como vaga 2 cancelled_no_cleaner com total 0 e share 4500; aviso ao cliente "vamos devolver-te 45.00 €"
-- e alerta ao admin "Devolver ao cliente 45.00 EUR (pagamento pi_prova_p3, conta empresa)"; no fim 0 linhas.
-- Mais 5 casos provados: 3 vagas com a 1 e a 3 vazias (a 2 passa a 1, devolve 60 €); ninguém aceitou
-- (cancela tudo, 1 aviso); vaga 1 já a trabalhar em dinheiro (sem "cancelar sem custo", novo total 30 €);
-- visita de plano (não mexe em valores, alerta urgente); limpeza individual (igual a antes). E o cliente
-- a cancelar depois da promoção pela vaga já cancelada: reencaminha para a nova vaga 1, taxa 0, 'estornado'.
--
-- RISCO QUE FICA (zona Stripe, não mexido): a ação 'reverse' da Edge cleaning-checkout recusa estornar se o
-- PaymentIntent já tiver QUALQUER estorno. Se o admin devolver à mão a parte da vaga que caiu e depois o
-- cliente cancelar o resto, o 'reverse' responde already_reversed e não devolve o resto: o admin tem de o
-- devolver à mão também. A captura ('capture') também captura o PaymentIntent inteiro (por isso a parte da
-- vaga vazia volta por devolução manual, como hoje).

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


-- =====================================================================================
-- PROVA (correr DEPOIS das duas funções acima, numa transação que se desfaz no fim).
-- Equipa de teste de 2 vagas, is_test_order, pagas por cartão ('held'), a vaga 1 sem
-- profissional e a vaga 2 aceite pela profissional de teste "PROVA Limpeza (teste)".
-- Os avisos (in_app_notifications e pedidos pg_net) também se desfazem com o ROLLBACK.
-- =====================================================================================
BEGIN;

CREATE TEMP TABLE prova_p3 ON COMMIT DROP AS
SELECT gen_random_uuid() AS team, gen_random_uuid() AS v1, gen_random_uuid() AS v2,
       (SELECT user_id FROM cleaners WHERE id = '5ce24ec7-adbf-4fd2-918f-0fe9e57576bd') AS cliente;

INSERT INTO cleaning_bookings (id, client_user_id, cleaner_id, scheduled_at, address_street, address_city, address_postal,
  lat, lng, status, payment_method, payment_status, stripe_payment_intent_id, stripe_account, total_cents,
  cleaner_earnings_cents, bora_fee_cents, team_group_id, team_size, team_slot, team_total_cents, share_cents,
  idempotency_key, is_test_order, accepted_at)
SELECT v1, cliente, NULL::uuid, now() - interval '20 minutes', 'Rua da Prova 1', 'Guarda', '6300-000', 40.537, -7.267,
       'scheduled', 'card', 'held', 'pi_prova_p3', 'empresa', 9000, 3825, 675, team, 2, 1, 9000, 4500,
       'prova-p3-' || team, true, NULL::timestamptz
  FROM prova_p3
UNION ALL
SELECT v2, cliente, '5ce24ec7-adbf-4fd2-918f-0fe9e57576bd'::uuid, now() - interval '20 minutes', 'Rua da Prova 1', 'Guarda', '6300-000',
       40.537, -7.267, 'accepted', 'card', 'held', NULL::text, 'pessoal', 0, 3825, 675, team, 2, 2, 9000, 4500,
       NULL::text, true, now() - interval '1 day'
  FROM prova_p3;

-- ANTES
SELECT 'antes' AS momento, b.id = p.v1 AS e_a_v1_original, b.team_slot, b.status, b.cleaner_id IS NOT NULL AS tem_profissional,
       b.total_cents, b.team_total_cents, b.share_cents, b.payment_method, b.payment_status,
       b.stripe_payment_intent_id, b.stripe_account, b.idempotency_key IS NOT NULL AS tem_chave
  FROM cleaning_bookings b, prova_p3 p WHERE b.team_group_id = p.team ORDER BY b.team_slot;

-- CORRE O CRON (só apanha as reservas já vencidas; tudo se desfaz no fim)
SELECT public._cleaning_cron_expire_no_cleaner() AS vagas_canceladas;

-- DEPOIS: esperado → a antiga vaga 2 (com profissional) é agora a vaga 1, total 4500, held, pi_prova_p3,
-- conta empresa, com a chave; a antiga vaga 1 é a vaga 2, cancelled_no_cleaner, total 0, share 4500.
SELECT 'depois' AS momento, b.id = p.v1 AS e_a_v1_original, b.team_slot, b.status, b.cleaner_id IS NOT NULL AS tem_profissional,
       b.total_cents, b.team_total_cents, b.share_cents, b.payment_method, b.payment_status,
       b.stripe_payment_intent_id, b.stripe_account, b.idempotency_key IS NOT NULL AS tem_chave
  FROM cleaning_bookings b, prova_p3 p WHERE b.team_group_id = p.team ORDER BY b.team_slot;

-- O QUE O CLIENTE RECEBE (esperado: "... só pagas essa vaga: vamos devolver-te 45.00 €. Se preferires, ...")
SELECT n.title, n.body, n.related_id = p.v2::text AS aponta_para_a_nova_vaga_1
  FROM in_app_notifications n, prova_p3 p
 WHERE n.user_id = p.cliente AND n.related_id IN (p.v1::text, p.v2::text);

-- O ALERTA DO ADMIN (pedido pg_net para notify-admin-urgent; esperado: "Devolver ao cliente 45.00 EUR (pagamento pi_prova_p3, conta empresa)")
SELECT convert_from(q.body, 'UTF8')::jsonb ->> 'title' AS titulo, convert_from(q.body, 'UTF8')::jsonb ->> 'body' AS texto
  FROM net.http_request_queue q, prova_p3 p
 WHERE q.url LIKE '%notify-admin-urgent' AND convert_from(q.body, 'UTF8') LIKE '%' || left(p.team::text, 8) || '%';

ROLLBACK;
