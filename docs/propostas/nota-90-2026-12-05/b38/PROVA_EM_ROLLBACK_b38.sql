-- B38 · PROVA EM ROLLBACK (para correr à mão em PRODUÇÃO depois de aplicar as 3 partes, ANTES de
-- ligar o interruptor). Não deixa NADA escrito: acaba sempre numa exceção, que desfaz tudo
-- (pedidos por telefone, mensagens, definições ligadas só para a prova).
--
-- Trocar o uuid 00000000-0000-0000-0000-000000000000 pelo de uma conta de cliente de TESTE
-- (com telemóvel português na conta). Escolhe sozinha um restaurante parceiro aprovado com um
-- prato disponível SEM opções, e uma morada a ~500 m da loja.
--
-- O que prova:
--   1. o total que a atendente lê é IGUAL ao que a quote_order_pricing oficial dá para a mesma
--      entrada, pedida diretamente como essa conta (sem identidade emprestada);
--   2. depois de cotar, quem chamou volta a ser quem era (auth.uid() igual ao de antes);
--   3. confirmar → link de 64 letras; a página mostra o mesmo total; reservar volta a cotar e dá
--      o mesmo valor; ligar um PaymentIntent de valor diferente é recusado;
--   4. nada foi escrito em orders, payment_drafts, client_wallets ou wallet_transactions.
-- Esperado: RESULT TUDO CERTO | total=<x> € loja=<nome> ...
do $prova$
declare
  v_user   uuid := '00000000-0000-0000-0000-000000000000';
  v_tel    text;
  v_loja   record;
  v_prod   record;
  v_m      jsonb; v_c jsonb; v_l jsonb; v_v jsonb; v_r jsonb; v_x jsonb;
  v_oficial jsonb;
  v_cod    text;
  v_antes  text := current_setting('request.jwt.claim.sub', true);
  v_ord0 bigint; v_drf0 bigint; v_wal0 bigint; v_wtx0 bigint;
begin
  select count(*) into v_ord0 from public.orders;
  select count(*) into v_drf0 from public.payment_drafts;
  select coalesce(sum(free_balance_cents), 0) into v_wal0 from public.client_wallets;
  select count(*) into v_wtx0 from public.wallet_transactions;

  select phone into v_tel from public.users where id = v_user;
  if public._b38_tel(v_tel) is null then
    raise exception 'RESULT PREPARAR: a conta de teste precisa de um telemóvel português (users.phone)';
  end if;
  select r.id, r.name, r.lat, r.lng into v_loja
    from public.restaurants r
   where r.category = 'restaurant' and r.is_partner and r.approval_status = 'approved' and not r.coming_soon
     and r.lat is not null
     and exists (select 1 from public.products p where p.restaurant_id = r.id and p.is_available and p.price between 3 and 20
                   and not exists (select 1 from public.product_option_groups g where g.product_id = p.id))
   order by r.name limit 1;
  if not found then raise exception 'RESULT PREPARAR: nenhum restaurante parceiro com prato sem opções'; end if;
  select p.id, p.name into v_prod from public.products p
   where p.restaurant_id = v_loja.id and p.is_available and p.price between 3 and 20
     and not exists (select 1 from public.product_option_groups g where g.product_id = p.id)
   order by p.price limit 1;

  update public.platform_settings set value = 'true'::jsonb where key = 'feature_pedido_telefone';

  v_m := public.pedido_telefone_montar(jsonb_build_object(
    'telefone', v_tel, 'user_id', v_user, 'nome', 'Prova B38', 'loja_id', v_loja.id,
    'itens', jsonb_build_array(jsonb_build_object('product_id', v_prod.id, 'quantidade', 2)),
    'morada', 'Prova (rollback)', 'lat', v_loja.lat + 0.0045, 'lng', v_loja.lng, 'teste', true));
  if not coalesce((v_m->>'ok')::boolean, false) then raise exception 'RESULT FALHOU montar: %', v_m; end if;

  v_c := public.pedido_telefone_cotar((v_m->>'id')::uuid);
  if not coalesce((v_c->>'ok')::boolean, false) then raise exception 'RESULT FALHOU cotar: %', v_c; end if;
  if coalesce(current_setting('request.jwt.claim.sub', true), '') <> coalesce(v_antes, '') then
    raise exception 'RESULT FALHOU: a identidade não voltou ao que era';
  end if;

  -- A mesma entrada, pedida diretamente à função oficial como essa conta.
  perform set_config('request.jwt.claim.sub', v_user::text, true);
  perform set_config('request.jwt.claims', jsonb_build_object('sub', v_user, 'role', 'authenticated')::text, true);
  v_oficial := public.quote_order_pricing(public._b38_entrada((v_m->>'id')::uuid));
  perform set_config('request.jwt.claim.sub', coalesce(v_antes, ''), true);
  perform set_config('request.jwt.claims', '', true);
  if round((v_oficial->>'payment_buffer_total')::numeric * 100)::integer <> (v_c->>'cobrar_cents')::integer then
    raise exception 'RESULT FALHOU: cotação % ≠ oficial %', v_c->>'cobrar_cents', v_oficial->>'payment_buffer_total';
  end if;

  v_l := public.pedido_telefone_confirmar((v_m->>'id')::uuid, true, 'prova', 'familiar', 'Familiar Prova', '936000111');
  if not coalesce((v_l->>'ok')::boolean, false) then raise exception 'RESULT FALHOU confirmar: %', v_l; end if;
  v_cod := substring(v_l->>'url' from 'c=([0-9a-f]{64})$');
  v_v := public.pedido_telefone_ver(v_cod);
  if (v_v->>'cobrar_cents')::integer <> (v_c->>'cobrar_cents')::integer or v_v ? 'morada' then
    raise exception 'RESULT FALHOU ver: %', v_v;
  end if;
  v_r := public.pedido_telefone_reservar_pagamento(v_cod);
  if not coalesce((v_r->>'ok')::boolean, false) or (v_r->>'cobrar_cents')::integer <> (v_c->>'cobrar_cents')::integer then
    raise exception 'RESULT FALHOU reservar: %', v_r;
  end if;
  v_x := public.pedido_telefone_ligar_pagamento((v_m->>'id')::uuid, gen_random_uuid(), 'pi_prova_b38', 'empresa',
                                                 (v_c->>'cobrar_cents')::integer - 1);
  if v_x->>'erro' is distinct from 'valor_diferente' then raise exception 'RESULT FALHOU valor diferente aceite: %', v_x; end if;

  if (select count(*) from public.orders) <> v_ord0 or (select count(*) from public.payment_drafts) <> v_drf0
     or (select coalesce(sum(free_balance_cents), 0) from public.client_wallets) <> v_wal0
     or (select count(*) from public.wallet_transactions) <> v_wtx0 then
    raise exception 'RESULT FALHOU: mexeu em pedidos, rascunhos ou carteiras';
  end if;

  raise exception 'RESULT TUDO CERTO | total=% loja=% prato=% x2 oficial=% link=64 letras ver=ok reservar=ok valor_diferente=recusado',
    public._b38_eur((v_c->>'cobrar_cents')::integer), v_loja.name, v_prod.name, v_oficial->>'payment_buffer_total';
end
$prova$;
