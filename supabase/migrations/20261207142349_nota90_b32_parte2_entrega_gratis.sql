-- Aplicada em produção a 2026-12-07; ficheiro recuperado de supabase_migrations.schema_migrations pela missão fecho-tudo-2026-12-07
-- Origem: supabase/migrations/PROPOSTA_20261206_nota90_b32_parte2_entrega_gratis.sql (igual ao de produção ignorando comentários e espaços).
-- =============================================================================
-- PROPOSTA (NÃO aplicada em produção) — nota-90 B32, 06/12/2026 — PARTE 2 de 2
-- BORA+ : a entrega grátis entra no preço do pedido (carrinho e criação do pedido).
--
-- ISTO MEXE EM PAGAMENTO/DINHEIRO (o cliente com Bora+ paga menos taxa de entrega).
-- Autorização do Danilo: 05/12/2026 10:02 ("Eu autorizo fazer o que mexe com o dinheiro aí"),
-- valores do prompt nota-90 B32. Aplicar só DEPOIS da PARTE 1.
--
-- Sem DROP, sem REVOKE, sem mudar assinaturas. O que faz:
--   1. Cópia de segurança dos dois corpos vivos em bkp_b32_funcoes_20261206.
--   2. UMA troca de texto em cada função viva (lida com pg_get_functiondef no momento de
--      aplicar), com guarda: o texto procurado tem de aparecer EXATAMENTE 1 vez, senão a
--      migração pára com erro e nada fica aplicado. Se a função já tiver 'bora_mais', salta
--      (aplicar 2 vezes = igual). Texto procurado (contado na produção a 06/12/2026 por
--      SELECT: 1 vez no quote_order_pricing e 1 vez no _create_order_core):
--        v_free1 := public.entrega_gratis_1o_pedido(v_user_id, v_pricing.delivery_fee);
--      Fica a seguir a ele:
--        v_free1 := v_free1 + public.bora_mais_desconto_entrega(v_user_id,
--                     v_pricing.delivery_fee - v_free1, v_subtotal_server, v_distance_km,
--                     v_service_type, v_apartment_delivery, <false no quote | true no create>);
--      e o resto do bloco que JÁ existe faz o mesmo que faz hoje para a entrega grátis do
--      1.º pedido: tira o valor a delivery_fee, a customer_total e a platform_commission.
--      driver_earnings NÃO é tocado: o estafeta recebe o mesmo (o desconto é custo da Bora).
--   3. Gatilho orders_zz_bora_mais_beneficio (AFTER INSERT, criado só se não existir): escreve
--      a linha em bora_mais_beneficios quando o _create_order_core deixou a marca. Nunca faz
--      falhar o pedido.
--
-- Com feature_bora_mais = false (como nasce), bora_mais_desconto_entrega devolve 0 e os dois
-- preços dão EXATAMENTE o mesmo de hoje.
--
-- O que NÃO muda: pricing_calculate, pricing_calculate_loja, pricing_service.dart, despacho,
-- finalizePurchase, bora_tokens, stripe-webhook, RLS de orders/wallets/ledger,
-- post_order_to_ledger, apply_order_financial_split (estas duas leem as colunas do pedido;
-- a entrega grátis do 1.º pedido já passa por este mesmo caminho desde 11/2026).
--
-- md5 de pg_get_functiondef na produção a 06/12/2026 (só para conferir; a guarda é o texto):
--   quote_order_pricing(jsonb)  313e160fd3aaa7e322535a2f5d369c96 (19866 caracteres)
--   _create_order_core(jsonb)   776999505b5a8236e21f040def0d3531 (39124 caracteres)
--
-- REVERTER (em comentário, não se corre): desligar feature_bora_mais no painel (desconto 0
-- logo a seguir). Para tirar o código: EXECUTE da definição guardada em
-- bkp_b32_funcoes_20261206 para cada função; o gatilho sem marca não faz nada.
-- =============================================================================

CREATE TABLE IF NOT EXISTS public.bkp_b32_funcoes_20261206 (
  funcao text PRIMARY KEY,
  definicao text NOT NULL,
  guardada_em timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE public.bkp_b32_funcoes_20261206 ENABLE ROW LEVEL SECURITY;

DO $b32$
DECLARE
  v_procura constant text := 'v_free1 := public.entrega_gratis_1o_pedido(v_user_id, v_pricing.delivery_fee);';
  v_fn      text;
  v_marcar  text;
  v_def     text;
  v_n       int;
BEGIN
  FOR v_fn, v_marcar IN
    SELECT * FROM (VALUES ('public.quote_order_pricing(jsonb)', 'false'),
                          ('public._create_order_core(jsonb)', 'true')) t(f, m)
  LOOP
    v_def := pg_get_functiondef(v_fn::regprocedure);
    IF strpos(v_def, 'bora_mais') > 0 THEN
      RAISE NOTICE 'B32: % já tem bora_mais, salto', v_fn;
      CONTINUE;
    END IF;
    v_n := (length(v_def) - length(replace(v_def, v_procura, ''))) / length(v_procura);
    IF v_n <> 1 THEN
      RAISE EXCEPTION 'B32: em % o texto "%" aparece % vezes (esperava 1). Nada aplicado.', v_fn, v_procura, v_n;
    END IF;
    INSERT INTO public.bkp_b32_funcoes_20261206 (funcao, definicao) VALUES (v_fn, v_def)
    ON CONFLICT (funcao) DO NOTHING;
    v_def := replace(v_def, v_procura,
      v_procura
      || E'\n      -- nota-90 B32 Bora+: a taxa base (4 km) sai para quem assina, em pedidos a partir do mínimo.'
      || E'\n      -- O estafeta recebe o mesmo; com feature_bora_mais desligado isto dá 0.'
      || E'\n      v_free1 := v_free1 + public.bora_mais_desconto_entrega(v_user_id, v_pricing.delivery_fee - v_free1,'
      || E'\n                   v_subtotal_server, v_distance_km, v_service_type, v_apartment_delivery, ' || v_marcar || ');');
    EXECUTE v_def;
    RAISE NOTICE 'B32: % atualizada', v_fn;
  END LOOP;
END
$b32$;

-- Gatilho do registo do benefício (só se ainda não existir; nada é apagado).
DO $trg$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_trigger
                  WHERE tgrelid = 'public.orders'::regclass AND tgname = 'orders_zz_bora_mais_beneficio') THEN
    CREATE TRIGGER orders_zz_bora_mais_beneficio
      AFTER INSERT ON public.orders
      FOR EACH ROW EXECUTE FUNCTION public.bora_mais_registar_beneficio();
  END IF;
END
$trg$;
