# B35 Entrega de vizinhos — como aplicar (Claude.ai, por MCP)

Nada disto pede confirmação humana: não há DROP, não há REVOKE sobre objetos que já existem
(os REVOKE são só sobre funções e a tabela NOVAS deste ficheiro), não há ALTER FUNCTION, não se
muda assinatura nenhuma (a `wallet_credit_generic` de 5 parâmetros fica igual; a carteira usa a
função nova `wallet_credit_vizinhos`), e os gatilhos criam-se dentro de `DO $$ … if not exists`.
Interruptor `feature_entrega_vizinhos` nasce desligado. ISTO MEXE EM PAGAMENTO/DINHEIRO
(autorizado pelo Danilo 05/12/2026 10:02 para preparar).

## Ordem

1. `supabase/migrations/PROPOSTA_20261206_nota90_b35_parte1_vizinhos_base.sql`
   sha256 `9a1a4496c3638a9baf087321963a559add802facab84e35934da79a02ff10a5d`
   — tabelas `vizinhos_pares` e `vizinhos_oferta_chamadas`, interruptor + config (com os
   TETOS: 10,00 €/dia, 150,00 €/mês, 1 par por cliente por dia), funções, painel, 2 gatilhos
   AFTER em `orders` (criar par / fechar par e devolver à carteira). Desligado: nada muda.
   Revisão 07/12/2026: o checkout (`vizinhos_oferta_checkout(text, uuid, text)`) só responde
   para uma morada GUARDADA do próprio cliente (`client_addresses.id`), com 10 perguntas por
   hora e 3 moradas diferentes por dia; a forma com coordenadas soltas deixou de existir (nunca
   foi aplicada). Os tetos conferem-se no fecho do par, com o par trancado.
2. `supabase/migrations/PROPOSTA_20261206_nota90_b35_parte2_encaixe_despacho.sql`
   sha256 `5cc3a294a537bbb3c6f0eecfa7a466ac8c90e11e70b45f8033b0d6bb769477ec`
   — **MEXE NO DESPACHO: precisa da Claude.ai/Danilo.** Um gatilho BEFORE novo
   (`trg_zx_vizinhos_mesmo_estafeta`, corre antes do `trg_zy_preassign_to_offer`) que, quando
   um pedido do par fica pronto e o outro já foi aceite há no máximo 5 min, põe
   `preassigned_driver_id` = esse estafeta. Usa o caminho de reserva que já existe; não muda
   nenhuma função de despacho viva. Sem esta parte os pares formam-se, mas só saem juntos se o
   despacho normal calhar dar os dois ao mesmo estafeta.

Conferido na produção a 07/12/2026 (SELECT): não existem `vizinhos_pares` nem
`vizinhos_oferta_chamadas`, nem nenhuma função `*vizinhos*` deste bloco; `client_addresses` tem
`id`, `user_id`, `lat`, `lng` e RLS do próprio dono. A 06/12/2026: a
`wallet_transactions` tem a chave única `idempotency_key` e aceita `kind='adjustment'`;
o único gatilho BEFORE de status entre `trg_v` e `trg_zy` é o próprio `trg_zy_preassign_to_offer`.
md5 do `_preassign_to_offer` vivo: 8b241922d4fb66b2645aacac5ac88191.

## Encaixes que ficam por fazer (precisam de outra sessão / ordem)

- **Checkout do B (metade no checkout)**: no `_create_order_core` (zona de pricing, e ficheiro
  do ramo da fidelidade), depois de calcular a taxa de entrega e antes de gravar o pedido:
  `v_desc := vizinhos_desconto_checkout_cents(restaurant_id, dropoff_lat, dropoff_lng, user_id, service_type, taxa_cents, is_test_order)`;
  baixar `delivery_fee`/totais em `v_desc` (o mesmo valor no `quote_order_pricing` para o ecrã e
  o PaymentIntent bater certo); depois do INSERT, `vizinhos_marcar_desconto_checkout(id, v_desc)`.
  Até lá B paga tudo e recebe a metade de volta à carteira (a conta fica certa, ver DINHEIRO.md).
- **App cliente**: `EntregaVizinhosAviso.checkout(addressId: <id da morada guardada escolhida>, ...)` no `cart_screen.dart` por baixo da taxa
  de entrega, e `EntregaVizinhosAviso.pedido(orderId: …)` no `order_tracking_screen.dart`
  (ficheiros do ramo da fidelidade; widget pronto em `lib/widgets/entrega_vizinhos_aviso.dart`).

## Conferir depois de aplicar (SELECT)

```sql
select key, value from platform_settings where key in ('feature_entrega_vizinhos','entrega_vizinhos_config');
-- feature_entrega_vizinhos = false
select tgname from pg_trigger where tgrelid='public.orders'::regclass and tgname like '%vizinhos%';
-- trg_vizinhos_ao_criar, trg_vizinhos_ao_mudar (+ trg_zx_vizinhos_mesmo_estafeta com a parte 2)
select count(*) from vizinhos_pares;  -- 0 enquanto desligado
```

## Para ligar (depois do Danilo ver o painel)

Painel admin › Dinheiro › Entrega de vizinhos › interruptor. Ou
`select admin_vizinhos_configurar(true, null);` com sessão de admin.

## Prova

`service postgresql start && bash docs/propostas/nota-90-2026-12-05/b35/correr_prova.sh`
(Postgres local). Saída em `saida_prova.txt`: 0 falhas, 86 verificações, tudo em ROLLBACK,
PARTE 1 e PARTE 2 aplicadas duas vezes (idempotentes). Contas em `DINHEIRO.md`.
