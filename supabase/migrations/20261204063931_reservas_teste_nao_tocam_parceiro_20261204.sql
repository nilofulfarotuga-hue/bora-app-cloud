-- Aplicada em produção a 2026-12-04; ficheiro recuperado de supabase_migrations.schema_migrations pela missão fecho-tudo-2026-12-07
create table if not exists public.bkp_fn_reservas_notify_partner_push_20261204 as
select now() as guardado_em, pg_get_functiondef('public._reservas_pro_notify_partner_push'::regproc) as definicao;
alter table public.bkp_fn_reservas_notify_partner_push_20261204 enable row level security;

CREATE OR REPLACE FUNCTION public._reservas_pro_notify_partner_push(p_partner_user_id uuid, p_kind text, p_title text, p_body text, p_related_id text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_restaurant_id text;
  v_supabase_url  text;
  v_service_key   text;
BEGIN
  IF p_partner_user_id IS NULL THEN RETURN; END IF;

  -- 04/12/2026 (autorizado pelo Danilo): reserva feita por conta de teste (e2e/demo) nunca toca no parceiro real
  IF p_related_id IS NOT NULL AND EXISTS (
    SELECT 1 FROM reservations r
    WHERE r.id::text = p_related_id
      AND public.ia_conta_de_teste(r.client_user_id)
  ) THEN
    RETURN;
  END IF;

  PERFORM _push_in_app_notification(
    p_partner_user_id, p_kind, p_title, p_body, p_related_id
  );

  SELECT id INTO v_restaurant_id
  FROM restaurants
  WHERE user_ = p_partner_user_id
  LIMIT 1;
  IF v_restaurant_id IS NULL THEN RETURN; END IF;

  SELECT decrypted_secret INTO v_supabase_url
  FROM vault.decrypted_secrets WHERE name = 'project_url' LIMIT 1;
  SELECT decrypted_secret INTO v_service_key
  FROM vault.decrypted_secrets WHERE name = 'service_role_key' LIMIT 1;
  IF v_supabase_url IS NULL OR v_service_key IS NULL THEN RETURN; END IF;

  PERFORM net.http_post(
    url     := v_supabase_url || '/functions/v1/notify-partner',
    headers := jsonb_build_object(
      'Content-Type',  'application/json',
      'Authorization', 'Bearer ' || v_service_key
    ),
    body := jsonb_build_object(
      'orderId',      COALESCE(p_related_id, ''),
      'restaurantId', v_restaurant_id,
      'items',        '',
      'total',        0,
      'customTitle',  p_title,
      'customBody',   p_body,
      'kind',         p_kind
    )
  );
END;
$function$;
