-- 30/11/2026 — missão cancelar-escolha-reserva-2026-11-30, bloco B2 (portões).
-- Autorização do Danilo: 30/11/2026 05:09 e "eu autorizo" às 05:33. NÃO muda preços, comissões nem taxas.
--
-- Dois sítios do banco só deixavam o pedido andar com payment_status = 'paid'. Um pedido com o valor
-- RESERVADO no cartão ('authorized') tem de passar igual (o cliente já fez a parte dele):
--   • agendados_nao_parceiros_despachar — chama o estafeta para um pedido MARCADO de mercado ou
--     restaurante não-parceiro quando chega a hora (era o caso do pedido da Isabel);
--   • fn_orders_encomenda_telefone_porteiro — o porteiro das lojas por telefone.
-- Os outros portões (parceiro marca pronto, despacho do parceiro, edição do pedido) ficam como estão de
-- propósito: nesse ponto o restaurante parceiro já aceitou, e ao aceitar o pedido foi cobrado ('paid').
--
-- Cada função é mudada pelo texto que está NO AR (pg_get_functiondef), só na linha do portão — o resto
-- do corpo fica byte a byte como está em produção. Se a linha não for encontrada, rebenta e nada muda
-- (é sinal de que a função no ar já não é a do repo: ver à mão). Aplicar duas vezes não faz mal.
-- Enquanto o interruptor cartao_reserva_ligado estiver desligado não existe nenhum pedido 'authorized',
-- por isso esta migração não muda o comportamento de ninguém.

DO $mig$
DECLARE
  d text := pg_get_functiondef('public.agendados_nao_parceiros_despachar()'::regprocedure);
  n text;
BEGIN
  IF position($x$payment_status in ('paid', 'authorized')$x$ in d) > 0 THEN
    RAISE NOTICE 'agendados_nao_parceiros_despachar: já aceita reservado';
    RETURN;
  END IF;
  n := replace(d,
    $a$(coalesce(payment_method, 'cash') = 'cash' or payment_status = 'paid')$a$,
    $b$(coalesce(payment_method, 'cash') = 'cash' or payment_status in ('paid', 'authorized'))$b$);
  IF n = d THEN
    RAISE EXCEPTION 'linha do pagamento nao encontrada em agendados_nao_parceiros_despachar; nada foi mudado';
  END IF;
  EXECUTE n;
END
$mig$;

DO $mig$
DECLARE
  d text := pg_get_functiondef('public.fn_orders_encomenda_telefone_porteiro()'::regprocedure);
  n text;
BEGIN
  IF position($x$COALESCE(NEW.payment_status, '') NOT IN ('paid', 'authorized')$x$ in d) > 0 THEN
    RAISE NOTICE 'fn_orders_encomenda_telefone_porteiro: já aceita reservado';
    RETURN;
  END IF;
  n := replace(d,
    $a$AND COALESCE(NEW.payment_status, '') <> 'paid' THEN$a$,
    $b$AND COALESCE(NEW.payment_status, '') NOT IN ('paid', 'authorized') THEN$b$);
  IF n = d THEN
    RAISE EXCEPTION 'linha do pagamento nao encontrada em fn_orders_encomenda_telefone_porteiro; nada foi mudado';
  END IF;
  EXECUTE n;
END
$mig$;
