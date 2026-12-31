-- Missão favor-agendado-2026-12-31, etapa 2 (ordem do Danilo): o Favor pode ser agendado e o
-- estafeta só é chamado perto da hora marcada. Um Favor sem hora continua a chamar logo.
-- Não mexe em preços, ganhos nem despacho. _orders_agendado_retem já segura qualquer pedido com hora.

CREATE OR REPLACE FUNCTION public._orders_agendado_na_criacao()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_sched  timestamptz;
  v_pago   boolean := false;
  v_pend   uuid;
  v_cfg    jsonb;
  v_valid  boolean;
  -- 31/12/2026: o Favor não tem loja; a hora dele marca-se com '__favor__'.
  v_favor  boolean := COALESCE(NEW.service_type, '') = 'errand';
  v_loja   text := CASE WHEN COALESCE(NEW.service_type, '') = 'errand' THEN '__favor__' ELSE NEW.restaurant_id END;
BEGIN
  IF NEW.scheduled_for IS NOT NULL THEN RETURN NEW; END IF;
  -- 1) pela RPC client_create_order_agendado
  v_sched := NULLIF(current_setting('app.agendar_para', true), '')::timestamptz;
  -- 2) marcação prévia deste cliente nesta loja
  IF v_sched IS NULL AND NEW.user_id IS NOT NULL AND v_loja IS NOT NULL THEN
    SELECT p.id, p.scheduled_for INTO v_pend, v_sched
      FROM public.pedido_agendamento_pendente p
     WHERE p.user_id = NEW.user_id AND p.restaurant_id = v_loja
       AND p.usado_em IS NULL AND p.expira_em > now()
     ORDER BY p.criado_em DESC
     LIMIT 1;
  END IF;
  -- 3) cartão pelo rascunho
  IF v_sched IS NULL AND NEW.payment_intent_id IS NOT NULL THEN
    SELECT NULLIF(d.payload->>'scheduled_for', '')::timestamptz INTO v_sched
      FROM public.payment_drafts d
     WHERE d.payment_intent_id = NEW.payment_intent_id
     ORDER BY d.created_at DESC
     LIMIT 1;
  END IF;
  IF v_sched IS NULL THEN RETURN NEW; END IF;

  v_pago := NEW.payment_intent_id IS NOT NULL OR COALESCE(NEW.payment_status, '') = 'paid'
            AND COALESCE(NEW.payment_method, 'cash') <> 'cash';
  v_cfg := public._sched_cfg();
  IF NOT v_pago THEN
    -- Ainda nada pago: a hora tem de ser uma janela válida desta loja, senão não há pedido.
    IF NOT (v_cfg->>'enabled')::boolean THEN RAISE EXCEPTION 'scheduled_orders_disabled'; END IF;
    IF v_loja IS NULL OR NEW.service_type NOT IN ('restaurant', 'storeShopping', 'errand') THEN
      RAISE EXCEPTION 'schedule_not_supported';
    END IF;
    SELECT EXISTS (
      SELECT 1 FROM jsonb_array_elements(
               public._sched_windows_core(v_loja, (v_sched AT TIME ZONE 'Europe/Lisbon')::date, 10)) w
       WHERE (w->>'inicio')::timestamptz = v_sched) INTO v_valid;
    IF NOT v_valid THEN RAISE EXCEPTION 'schedule_window_invalid'; END IF;
    NEW.scheduled_for := v_sched;
  ELSE
    -- Já pago (cartão): basta a loja abrir nessa hora; se não, segue sem hora e a guarda decide como sempre.
    IF v_loja IS NOT NULL
       AND NEW.service_type IN ('restaurant', 'storeShopping', 'errand')
       AND (v_cfg->>'enabled')::boolean
       AND v_sched > now()
       AND v_sched <= now() + make_interval(days => (v_cfg->>'max_days')::integer + 1)
       AND (v_favor OR COALESCE((public.is_partner_open(NEW.restaurant_id, v_sched)->>'is_open')::boolean, false))
    THEN
      NEW.scheduled_for := v_sched;
    ELSE
      RAISE WARNING '_orders_agendado_na_criacao: hora % recusada num pedido ja pago (loja %)', v_sched, NEW.restaurant_id;
    END IF;
  END IF;
  IF v_pend IS NOT NULL AND NEW.scheduled_for IS NOT NULL THEN
    UPDATE public.pedido_agendamento_pendente SET usado_em = now(), order_id = NEW.id WHERE id = v_pend;
  END IF;
  RETURN NEW;
END;
$function$;

CREATE OR REPLACE FUNCTION public._sched_windows_core(p_restaurant_id text, p_day date, p_folga_min integer DEFAULT 0)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_cfg     jsonb;
  v_hoje    date;
  v_r       record;
  v_hours   jsonb;
  v_dh      jsonb;
  v_key     text;
  v_o       integer;
  v_c       integer;
  v_bs      integer;
  v_be      integer;
  v_c_eff   integer;
  v_seg     integer;
  v_seg_ini integer;
  v_seg_fim integer;
  v_slot    integer;
  v_ini     timestamptz;
  v_fim     timestamptz;
  v_min_ts  timestamptz;
  v_max_ts  timestamptz;
  v_out     jsonb := '[]'::jsonb;
  -- 31/12/2026: o Favor não tem loja; marca-se com este nome (kLojaFavor na app).
  v_favor   boolean := COALESCE(p_restaurant_id, '') = '__favor__';
BEGIN
  IF p_restaurant_id IS NULL OR p_day IS NULL THEN RETURN '[]'::jsonb; END IF;

  v_cfg := public._sched_cfg();
  IF NOT (v_cfg->>'enabled')::boolean THEN RETURN '[]'::jsonb; END IF;

  v_hoje := (now() AT TIME ZONE 'Europe/Lisbon')::date;
  IF p_day < v_hoje OR p_day > v_hoje + (v_cfg->>'max_days')::integer THEN RETURN '[]'::jsonb; END IF;
  v_min_ts := now() + make_interval(mins => GREATEST((v_cfg->>'min_lead_minutes')::integer - GREATEST(COALESCE(p_folga_min, 0), 0), 0));
  v_max_ts := now() + make_interval(days => (v_cfg->>'max_days')::integer);

  SELECT category, business_hours, pausa_ate,
         COALESCE(is_online, true)        AS online,
         COALESCE(coming_soon, false)     AS em_breve,
         COALESCE(is_active_admin, true)  AS ativo_admin,
         approval_status
    INTO v_r
    FROM public.restaurants WHERE id = p_restaurant_id;
  -- 30/10/2026: parceiros e não parceiros (mercados e restantes lojas), como na Glovo/Uber Eats.
  -- 27/11/2026: festas também (itens "Na hora" marcam-se para quando a loja abrir).
  IF v_favor THEN
    IF NOT COALESCE((public.get_setting('errand_available') #>> '{}')::boolean, true) THEN RETURN '[]'::jsonb; END IF;
  ELSIF NOT FOUND
     OR NOT v_r.online OR v_r.em_breve OR NOT v_r.ativo_admin
     OR (v_r.approval_status IS NOT NULL AND v_r.approval_status <> 'approved')
  THEN
    RETURN '[]'::jsonb;
  END IF;

  v_hours := v_r.business_hours;
  IF v_favor THEN
    -- Mesma hora de abertura das chamadas aos estafetas; marca-se até à meia-noite.
    SELECT jsonb_object_agg(d, jsonb_build_object(
             'open',  COALESCE(public.get_setting('dispatch_forcado_horario_inicio') #>> '{}', '08:00'),
             'close', '00:00'))
      INTO v_hours FROM unnest(ARRAY['sun','mon','tue','wed','thu','fri','sat']) d;
  END IF;
  IF v_hours IS NULL OR jsonb_typeof(v_hours) <> 'object' THEN RETURN '[]'::jsonb; END IF;

  v_dh := NULL;
  IF v_hours ? 'special_dates' AND jsonb_typeof(v_hours->'special_dates') = 'array' THEN
    SELECT elem INTO v_dh
      FROM jsonb_array_elements(v_hours->'special_dates') elem
     WHERE elem->>'date' = to_char(p_day, 'YYYY-MM-DD')
     LIMIT 1;
  END IF;
  IF v_dh IS NULL THEN
    v_key := CASE EXTRACT(DOW FROM p_day)::integer
               WHEN 0 THEN 'sun' WHEN 1 THEN 'mon' WHEN 2 THEN 'tue' WHEN 3 THEN 'wed'
               WHEN 4 THEN 'thu' WHEN 5 THEN 'fri' ELSE 'sat' END;
    v_dh := v_hours->v_key;
  END IF;
  IF v_dh IS NULL OR jsonb_typeof(v_dh) <> 'object' OR (v_dh->>'closed')::boolean IS TRUE THEN
    RETURN '[]'::jsonb;
  END IF;

  v_o := public._parse_hhmm_to_minutes(v_dh->>'open');
  v_c := public._parse_hhmm_to_minutes(v_dh->>'close');
  IF v_o IS NULL OR v_c IS NULL THEN RETURN '[]'::jsonb; END IF;
  v_c_eff := CASE WHEN v_c <= v_o THEN 1440 ELSE v_c END;

  v_bs := public._parse_hhmm_to_minutes(v_dh->>'break_start');
  v_be := public._parse_hhmm_to_minutes(v_dh->>'break_end');

  FOR v_seg IN 1..2 LOOP
    IF v_bs IS NOT NULL AND v_be IS NOT NULL AND v_bs < v_be AND v_bs > v_o AND v_be < v_c_eff THEN
      IF v_seg = 1 THEN v_seg_ini := v_o;  v_seg_fim := v_bs;
      ELSE              v_seg_ini := v_be; v_seg_fim := v_c_eff;
      END IF;
    ELSE
      EXIT WHEN v_seg = 2;
      v_seg_ini := v_o; v_seg_fim := v_c_eff;
    END IF;

    v_slot := ((v_seg_ini + 29) / 30) * 30;
    WHILE v_slot + 30 <= v_seg_fim LOOP
      v_ini := (p_day::timestamp + make_interval(mins => v_slot)) AT TIME ZONE 'Europe/Lisbon';
      v_fim := v_ini + interval '30 minutes';
      IF v_ini >= v_min_ts
         AND v_ini <= v_max_ts
         AND (v_r.pausa_ate IS NULL OR v_ini >= v_r.pausa_ate)
         AND (v_favor OR COALESCE((public.is_partner_open(p_restaurant_id, v_ini)->>'is_open')::boolean, false))
         AND (v_favor OR COALESCE((public.is_partner_open(p_restaurant_id, v_fim - interval '1 minute')->>'is_open')::boolean, false))
      THEN
        v_out := v_out || jsonb_build_array(jsonb_build_object(
          'inicio',      v_ini,
          'fim',         v_fim,
          'hora_inicio', public._sched_hhmm(v_slot),
          'hora_fim',    public._sched_hhmm(v_slot + 30)
        ));
      END IF;
      v_slot := v_slot + 30;
    END LOOP;
  END LOOP;

  RETURN v_out;
END;
$function$;

CREATE OR REPLACE FUNCTION public.admin_scheduled_orders()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
BEGIN
  IF NOT public.is_admin() THEN RAISE EXCEPTION 'admin_required' USING ERRCODE = '42501'; END IF;
  RETURN COALESCE((
    SELECT jsonb_agg(to_jsonb(x) ORDER BY x.scheduled_for, x.id)
      FROM (
        SELECT o.id, o.status, o.scheduled_for, o.restaurant_id,
               CASE WHEN o.service_type = 'errand' THEN 'Favor' ELSE r.name END AS restaurant_name, r.category AS restaurant_category,
               o.price, o.customer_name, o.payment_method, o.payment_status,
               o.prep_time_minutes, o.created_at,
               COALESCE(o.is_partner_store, false) AS is_partner_store, o.service_type
          FROM public.orders o
          LEFT JOIN public.restaurants r ON r.id = o.restaurant_id
         WHERE o.scheduled_for IS NOT NULL
           AND o.scheduled_for > now() - interval '1 day'
           AND o.status NOT IN ('delivered', 'cancelled', 'rejected')
         ORDER BY o.scheduled_for, o.id
         LIMIT 300
      ) x
  ), '[]'::jsonb);
END;
$function$;

CREATE OR REPLACE FUNCTION public.agendados_nao_parceiros_despachar()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_o   record;
  v_n   integer := 0;
begin
  for v_o in
    select id, status
      from public.orders
     where status in ('created', 'preparing')
       and scheduled_for is not null
       and service_type in ('restaurant', 'storeShopping', 'errand')
       and not (service_type = 'restaurant' and coalesce(is_partner_store, false))
       and not public._loja_entrega_propria(restaurant_id)
       and assigned_driver_id is null
       and driver_id is null
       and (coalesce(payment_method, 'cash') = 'cash' or payment_status in ('paid', 'authorized'))
       and now() >= coalesce(ready_at_promised, scheduled_for)
                    - make_interval(mins => public._agendado_minutos_antes(id))
     order by scheduled_for
     limit 50
     for update skip locked
  loop
    begin
      perform set_config('app.order_transition_source', 'agendados_nao_parceiros_despachar', true);
      if v_o.status = 'created' then
        update public.orders set status = 'preparing' where id = v_o.id and status = 'created';
      end if;
      update public.orders set status = 'callingDriver' where id = v_o.id and status = 'preparing';
      v_n := v_n + 1;
    exception when others then
      insert into public.order_lifecycle_errors(order_id, component, error_message)
      values (v_o.id, 'agendados_nao_parceiros_despachar', sqlerrm);
    end;
  end loop;
  return v_n;
end;
$function$;
