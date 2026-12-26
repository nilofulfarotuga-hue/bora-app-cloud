-- 23/12/2026 (Danilo): a oferta da Casa e da Lavagem repete o toque a cada minuto até aceitar, recusar
-- ou acabar, como a da Limpeza já fazia. Só o toque: não cria avisos novos no sino. JÁ APLICADA.
CREATE OR REPLACE FUNCTION public._oferta_retoque_casa_lavagem()
RETURNS integer LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$
DECLARE v_url text; v_key text; r record; n int := 0;
BEGIN
  IF NOT public._casa_bool('oferta_retoque_casa_lavagem_enabled', true) THEN RETURN 0; END IF;
  SELECT decrypted_secret INTO v_url FROM vault.decrypted_secrets WHERE name='project_url' LIMIT 1;
  SELECT decrypted_secret INTO v_key FROM vault.decrypted_secrets WHERE name='service_role_key' LIMIT 1;
  IF v_url IS NULL OR v_key IS NULL THEN RETURN 0; END IF;
  FOR r IN
    SELECT 'notify-handyman' AS fn, 'casa_offer' AS tipo, b.id, c.user_id, b.scheduled_at AS quando, b.offer_expires_at AS fim,
           COALESCE((SELECT s.nome FROM casa_servicos s WHERE s.id = b.servico_id), 'Trabalho Casa') AS nome,
           b.total_cents - round((b.total_cents - b.deslocacao_cents) * public._casa_pct_do(c.id) / 100.0)::int AS ganho
      FROM casa_pedidos b JOIN casa_profissionais c ON c.id = b.offer_profissional_id
     WHERE b.estado = 'procura' AND b.profissional_id IS NULL AND b.offer_expires_at > now() AND NOT b.is_test_order
    UNION ALL
    SELECT 'notify-washer', 'carwash_offer', b.id, w.user_id, COALESCE(b.scheduled_at, now()), b.offer_expires_at,
           'Lavagem de carro', COALESCE(b.washer_earnings_cents, 0)
      FROM carwash_bookings b JOIN washers w ON w.id = b.offer_washer_id
     WHERE b.status = 'scheduled' AND b.washer_id IS NULL AND b.offer_expires_at > now() AND NOT COALESCE(b.is_test_order, false)
  LOOP
    PERFORM net.http_post(
      url := v_url || '/functions/v1/' || r.fn,
      headers := jsonb_build_object('Content-Type','application/json','Authorization','Bearer '||v_key),
      body := jsonb_build_object('targetUserId', r.user_id::text, 'papel', 'handyman', 'bookingId', r.id::text,
        'title', 'Trabalho à tua espera',
        'body', r.nome || ' a ' || to_char(r.quando AT TIME ZONE 'Europe/Lisbon', 'DD/MM "às" HH24:MI') || ' — ganhas '
                || replace(to_char(r.ganho / 100.0, 'FM999990.00'), '.', ',') || ' €. Aceita ou recusa (faltam '
                || GREATEST(1, ceil(extract(epoch FROM (r.fim - now())) / 60))::int || ' min).',
        'kind', r.tipo || '_reping', 'type', r.tipo));
    n := n + 1;
  END LOOP;
  RETURN n;
END $f$;
REVOKE ALL ON FUNCTION public._oferta_retoque_casa_lavagem() FROM PUBLIC, anon, authenticated;
SELECT cron.schedule('oferta-retoque-casa-lavagem', '* * * * *', 'SELECT public._oferta_retoque_casa_lavagem()');
