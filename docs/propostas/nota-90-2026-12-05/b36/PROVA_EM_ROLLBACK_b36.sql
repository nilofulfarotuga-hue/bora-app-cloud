-- B36 · Moeda da Guarda · PROVA EM ROLLBACK para PRODUÇÃO (depois de aplicar as partes 1 e 2).
-- NÃO deixa nada escrito: acaba SEMPRE em exceção. Certo = a mensagem começa por
--   "RESULT TUDO CERTO".
-- Antes de correr, trocar os 4 valores de exemplo (linhas c_*):
--   c_loja    = id de uma loja PARCEIRA (restaurants.is_partner = true), ex. a loja de teste
--   c_dono    = o user_id do dono dessa loja (restaurants.user_id ou user_)
--   c_cliente = um cliente de teste que NÃO é dono nem equipa dessa loja
--   c_admin   = um admin (auth.users com app_metadata.role = 'admin')
-- O que faz, tudo dentro do mesmo bloco (desfeito no fim):
--   liga feature_moeda_guarda pela admin_update_setting; a loja adere; dá 1000 tokens ao cliente
--   pela add_tokens; o cliente pede código com 2,00 € de desconto; a loja regista 12,50 €;
--   confere desconto 2,00 € = 400 tokens, paga 10,50 €, ganha 32 tokens, saldo certo; e que o
--   acerto da semana da loja tem as duas linhas (-0,16 € e +2,00 €) e mudou só +1,84 €.
do $prova$
declare
  c_loja    text := 'TROCAR-LOJA';
  c_dono    uuid := 'TROCAR-DONO-0000-0000-000000000000';
  c_cliente uuid := 'TROCAR-CLIENTE-0000-0000-000000000000';
  c_admin   uuid := 'TROCAR-ADMIN-0000-0000-000000000000';
  v_antes   jsonb;
  v_depois  jsonb;
  v_r       jsonb;
  v_cod     jsonb;
  v_saldo0  integer;
  v_saldo1  integer;
begin
  -- Como admin: ligar (caminho oficial e auditado; é desfeito no fim).
  perform set_config('request.jwt.claim.sub', c_admin::text, true);
  perform set_config('request.jwt.claims', jsonb_build_object('sub', c_admin, 'role', 'authenticated',
                     'app_metadata', jsonb_build_object('role', 'admin'))::text, true);
  perform public.admin_update_setting('feature_moeda_guarda', 'true'::jsonb);

  -- Acerto da semana ANTES (sem sessão, como o fecho automático).
  perform set_config('request.jwt.claim.sub', '', true);
  perform set_config('request.jwt.claims', '', true);
  v_antes := public.compute_partner_weekly_settlement(c_loja, now(), false);

  -- Dono: aderir.
  perform set_config('request.jwt.claim.sub', c_dono::text, true);
  perform set_config('request.jwt.claims', jsonb_build_object('sub', c_dono, 'role', 'authenticated')::text, true);
  v_r := public.moeda_parceiro_aderir(c_loja, true);
  if not coalesce((v_r->>'ok')::boolean, false) then raise exception 'FALHOU aderir: %', v_r; end if;

  -- Tokens de teste ao cliente (função oficial; desfeito no fim).
  perform public.add_tokens(c_cliente, 'client', 1000, 'prova-b36-rollback');

  -- Cliente: código com 2,00 € de desconto.
  perform set_config('request.jwt.claim.sub', c_cliente::text, true);
  perform set_config('request.jwt.claims', jsonb_build_object('sub', c_cliente, 'role', 'authenticated')::text, true);
  v_saldo0 := public.get_user_tokens(c_cliente);
  v_cod := public.moeda_meu_codigo(200);
  if (v_cod->>'desconto_autorizado_cents')::int <> 200 then raise exception 'FALHOU código: %', v_cod; end if;

  -- Dono: registar 12,50 €.
  perform set_config('request.jwt.claim.sub', c_dono::text, true);
  perform set_config('request.jwt.claims', jsonb_build_object('sub', c_dono, 'role', 'authenticated')::text, true);
  v_r := public.moeda_parceiro_registar(c_loja, v_cod->>'codigo', 1250);
  if not coalesce((v_r->>'ok')::boolean, false)
     or (v_r->>'desconto_cents')::int <> 200 or (v_r->>'tokens_usados')::int <> 400
     or (v_r->>'a_pagar_cents')::int <> 1050 or (v_r->>'tokens_ganhos')::int <> 32 then
    raise exception 'FALHOU registo: %', v_r;
  end if;

  -- Cliente: saldo = antes - 400 + 32.
  perform set_config('request.jwt.claim.sub', c_cliente::text, true);
  perform set_config('request.jwt.claims', jsonb_build_object('sub', c_cliente, 'role', 'authenticated')::text, true);
  v_saldo1 := public.get_user_tokens(c_cliente);
  if v_saldo1 <> v_saldo0 - 400 + 32 then raise exception 'FALHOU saldo: antes % depois %', v_saldo0, v_saldo1; end if;

  -- Acerto DEPOIS: as duas linhas e a diferença.
  perform set_config('request.jwt.claim.sub', '', true);
  perform set_config('request.jwt.claims', '', true);
  v_depois := public.compute_partner_weekly_settlement(c_loja, now(), false);
  if (v_depois->>'moeda_tokens_ganhos_total')::numeric - coalesce((v_antes->>'moeda_tokens_ganhos_total')::numeric, 0) <> -0.16
     or (v_depois->>'moeda_tokens_usados_total')::numeric - coalesce((v_antes->>'moeda_tokens_usados_total')::numeric, 0) <> 2.00
     or (v_depois->>'net_balance')::numeric - (v_antes->>'net_balance')::numeric <> 1.84 then
    raise exception 'FALHOU acerto: antes % depois %', v_antes, v_depois;
  end if;

  raise exception 'RESULT TUDO CERTO | desconto=2,00 (400 tokens) pago=10,50 ganhos=32 saldo % -> % | acerto: tokens ganhos -0,16 tokens usados +2,00 saldo da semana % -> % (+1,84) | nada fica escrito',
    v_saldo0, v_saldo1, v_antes->>'net_balance', v_depois->>'net_balance';
end $prova$;
