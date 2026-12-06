-- =============================================================================
-- B30 "Levantar já" · PROVA EM ROLLBACK para PRODUÇÃO (depois de aplicar as 3 partes).
-- NÃO deixa nada escrito: acaba SEMPRE numa exceção. Se a última linha disser
--   RESULT TUDO CERTO | ...
-- a prova passou; qualquer outra mensagem é a falha, com a conta que não bateu.
--
-- Antes de correr: trocar os 2 uuid abaixo
--   v_estafeta = user_id de um estafeta de TESTE aprovado (drivers.approval_status='approved',
--                sem bloqueio por dívida e sem levantamento hoje);
--   v_admin    = user_id de um admin.
-- Dentro da transação (e só dentro dela): liga feature_levantar_ja, desliga a Stripe do B30,
-- dá ao estafeta 15,00 € de tokens convertidos nesta semana (para ter saldo), pede 10,00 €,
-- confere payout, ledger e o acerto, paga como admin e volta tudo atrás.
-- =============================================================================
do $prova$
declare
  v_estafeta uuid := '11111111-1111-1111-1111-111111111111';
  v_admin    uuid := 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa';
  v_antes    jsonb;
  v_depois   jsonb;
  v_saldo    jsonb;
  v_pedido   jsonb;
  v_pago     jsonb;
  v_id       uuid;
  v_payout   public.payouts;
  v_ledger   numeric;
  v_ref      text;
begin
  update public.platform_settings set value = 'true'::jsonb  where key = 'feature_levantar_ja';
  update public.platform_settings set value = 'false'::jsonb where key = 'levantar_ja_stripe_ligado';
  insert into public.driver_transactions (driver_id, amount, type, status, created_at, notes)
  values (v_estafeta, 15.00, 'token_conversion', 'completed', now(), 'prova B30 em rollback');

  perform set_config('request.jwt.claim.sub', v_estafeta::text, true);
  perform set_config('request.jwt.claims', jsonb_build_object('sub', v_estafeta, 'role', 'authenticated')::text, true);

  v_antes := public.compute_driver_settlement(v_estafeta, now(), false);
  v_saldo := public.levantar_ja_saldo();
  if v_saldo ->> 'bloqueio' is not null then
    raise exception 'FALHOU: o estafeta de teste não pode levantar (%). Saldo: %', v_saldo ->> 'bloqueio', v_saldo;
  end if;

  v_pedido := public.levantar_ja_pedir(1000);
  if not coalesce((v_pedido ->> 'ok')::boolean, false) then
    raise exception 'FALHOU: pedido recusado: %', v_pedido;
  end if;
  v_id := (v_pedido -> 'levantamento' ->> 'id')::uuid;

  select p.* into v_payout from public.payouts p
    join public.levantamentos_ja l on l.payout_id = p.id where l.id = v_id;
  if v_payout.amount <> 10.00 or v_payout.status <> 'pending' or v_payout.user_type <> 'driver'
     or v_payout.user_id <> v_estafeta::text then
    raise exception 'FALHOU: payout errado: %', to_jsonb(v_payout);
  end if;
  select sum(amount), min(reference) into v_ledger, v_ref
    from public.ledger_entries where reference = 'payout:' || v_payout.id::text;
  if v_ledger <> -10.00 then
    raise exception 'FALHOU: ledger % (esperado −10,00)', v_ledger;
  end if;

  v_depois := public.compute_driver_settlement(v_estafeta, now(), false);
  if (v_depois ->> 'net_balance')::numeric <> round((v_antes ->> 'net_balance')::numeric - 10.00, 2)
     or (v_depois ->> 'levantado_ja')::numeric <> (v_antes ->> 'levantado_ja')::numeric + 10.00 then
    raise exception 'FALHOU: acerto antes % depois %', v_antes ->> 'net_balance', v_depois ->> 'net_balance';
  end if;

  perform set_config('request.jwt.claim.sub', v_admin::text, true);
  perform set_config('request.jwt.claims',
    jsonb_build_object('sub', v_admin, 'role', 'authenticated', 'app_metadata', jsonb_build_object('role', 'admin'))::text, true);
  v_pago := public.admin_levantar_ja_marcar_pago(v_id, 'mbway', 'PROVA-ROLLBACK');
  if not coalesce((v_pago ->> 'ok')::boolean, false)
     or (select status from public.payouts where id = v_payout.id) <> 'paid' then
    raise exception 'FALHOU: marcar pago: %', v_pago;
  end if;

  raise exception 'RESULT TUDO CERTO | levantado=10.00 acerto_antes=% acerto_depois=% ledger=% ref=% payout=paid',
    v_antes ->> 'net_balance', v_depois ->> 'net_balance', v_ledger, v_ref;
end
$prova$;
