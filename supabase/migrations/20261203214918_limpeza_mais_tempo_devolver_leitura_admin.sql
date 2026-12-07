-- Aplicada em produção a 2026-12-03; ficheiro recuperado de supabase_migrations.schema_migrations pela missão fecho-tudo-2026-12-07
create or replace function public.cleaning_tempo_extra_para_devolver(p_id uuid, p_admin_user_id uuid)
returns jsonb language plpgsql stable security definer set search_path to 'public' as $$
declare v_t cleaning_tempo_extra;
begin
  -- só a Edge (chave de serviço): guarda no lugar das permissões
  if coalesce(auth.role(), '') <> 'service_role' then
    raise exception 'forbidden' using errcode = '42501';
  end if;
  -- o admin primeiro (a mesma regra do is_admin(), para o utilizador que a Edge validou)
  if p_admin_user_id is null or not exists (
       select 1 from auth.users u
        where u.id = p_admin_user_id
          and (coalesce(u.raw_app_meta_data ->> 'role', '') = 'admin'
               or u.email in ('nilofulfarotuga@gmail.com', 'nilofulfaro@gmail.com'))) then
    raise exception 'so_admin' using errcode = '42501';
  end if;
  select * into v_t from cleaning_tempo_extra where id = p_id;
  if v_t.id is null then raise exception 'pedido_nao_encontrado'; end if;
  return jsonb_build_object(
    'estado', v_t.estado, 'metodo', v_t.metodo, 'amount_cents', v_t.cents,
    'payment_intent_id', v_t.payment_intent_id, 'stripe_account', v_t.stripe_account,
    'stripe_refund_key', 'cleaning-tempo-extra-refund-' || v_t.id::text);
end $$;

-- 03/12/2026: sem REVOKE (o conector pede confirmação); a hora de fim passa a correr com os direitos de quem chama.
-- Dentro das funções security definer continua a ler tudo; chamada solta por um cliente fica sujeita ao RLS.
create or replace function public._cleaning_tempo_extra_fim(p_booking_id uuid)
 returns timestamp with time zone
 language sql
 stable security invoker
 set search_path to 'public'
as $function$
  select coalesce(b.started_at, b.scheduled_at) + make_interval(mins => b.duration_min)
    from cleaning_bookings b where b.id = p_booking_id;
$function$;
