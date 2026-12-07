# B35 Entrega de vizinhos — como aplicar (Claude.ai, por MCP)

Nada disto pede confirmação humana: não há DROP, não há REVOKE sobre objetos que já existem
(os REVOKE são só sobre funções e a tabela NOVAS deste ficheiro), não há ALTER FUNCTION, não se
muda assinatura nenhuma (a `wallet_credit_generic` de 5 parâmetros fica igual; a carteira usa a
função nova `wallet_credit_vizinhos`), e os gatilhos criam-se dentro de `DO $$ … if not exists`.
Interruptor `feature_entrega_vizinhos` nasce desligado. ISTO MEXE EM PAGAMENTO/DINHEIRO
(autorizado pelo Danilo 05/12/2026 10:02 para preparar).

## Ordem

1. `supabase/migrations/PROPOSTA_20261206_nota90_b35_parte1_vizinhos_base.sql`
   sha256 `c55a1892b10432e6e3224c3d28f99e03d3f785d9abb25347240ea7166711413e`
   — tabelas `vizinhos_pares` e `vizinhos_oferta_chamadas`, interruptor + config (com os
   TETOS: 10,00 €/dia, 150,00 €/mês, 1 par por cliente por dia), funções, painel, 2 gatilhos
   AFTER em `orders` (criar par / fechar par e devolver à carteira). Desligado: nada muda.
   Revisão 07/12/2026: o checkout (`vizinhos_oferta_checkout(text, uuid, text)`) só responde
   para uma morada GUARDADA do próprio cliente (`client_addresses.id`), com 10 perguntas por
   hora e 3 moradas diferentes por dia; a forma com coordenadas soltas deixou de existir (nunca
   foi aplicada). Os tetos conferem-se no fecho do par, com o par trancado.
   Revisão 07/12/2026 (2.ª): o gatilho `_vizinhos_ao_mudar` fecha o par dentro de
   `BEGIN … EXCEPTION` (se a carteira rebentar, o pedido muda de estado na mesma e o par fica
   `proposto`, sem dinheiro a meio: S16); `readyForPickup` conta como "ainda na loja" (S15).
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
  **Atenção no encaixe:** o desconto só se pode dar se o par EXISTIR depois do INSERT. Se
  `vizinhos_marcar_desconto_checkout` devolver `ok=false` (o A mudou de estado entretanto e o par
  não se formou), o desconto fica sem rasto em `vizinhos_pares` e sem teto. O encaixe tem de
  fazer uma de duas: repor a taxa cheia antes de cobrar, ou registar o desconto noutro sítio.
- **App cliente**: `EntregaVizinhosAviso.checkout(addressId: <id da morada guardada escolhida>, ...)` no `cart_screen.dart` por baixo da taxa
  de entrega, e `EntregaVizinhosAviso.pedido(orderId: …)` no `order_tracking_screen.dart`
  (ficheiros do ramo da fidelidade; widget pronto em `lib/widgets/entrega_vizinhos_aviso.dart`).
  **Ordem obrigatória:** o `EntregaVizinhosAviso.checkout` só se liga no `cart_screen` DEPOIS do
  encaixe do checkout no `_create_order_core`. Antes disso, o texto "Pagas só metade da taxa de
  entrega" promete o que o servidor só cumpre se os dois saírem com o mesmo estafeta (sem a
  parte 2, ou se o estafeta recusar, o cliente paga a taxa toda e não recebe nada). O
  `EntregaVizinhosAviso.pedido` (depois da devolução) pode ligar-se já.

## Fica para o Danilo decidir (não está no código)

- **Cancelamento/reembolso depois de o par fechar "juntos"**: o reembolso (Carteira 100% ou
  estorno total) devolve a taxa inteira e a metade já devolvida pelos vizinhos fica com o
  cliente, ou seja o Bora paga essa metade duas vezes (ex.: 1,25 € a mais em S1). Ou se
  acrescenta um estorno (linha negativa com chave `vizinhos-estorno:<par>:<pedido>`) no caminho
  de reembolso (zona de dinheiro), ou fica escrito que o Bora assume. Hoje: o Bora assume.
- **Valores sem dono**: `fator_estrada` 1,3, `prontos_diferenca_min` 5 min, tipos
  `['restaurant','storeShopping']`, limites do painel (janela 1–60 min, raio 50–2000 m, fator
  1–3), tetos (10 €/dia, 150 €/mês, 1 par por cliente por dia). O pedido só fixou 10 min e 400 m.
- **Arredondamento**: com taxa ímpar o cliente paga o meio cêntimo a mais (148 em vez de 147,5).
- **Contabilidade**: as devoluções ficam em `wallet_transactions` (`kind='adjustment'`, chave
  `vizinhos:<par>:<pedido>`), não em `ledger_entries`; o fecho mensal tem de as descontar
  pelo prefixo da chave (o `adjustment` é partilhado com o cartão-presente).
- **Parte 2 e `readyForPickup`**: o gatilho do despacho só reserva quando o outro pedido está
  em `driverAccepted`; não se mudou porque mexe no despacho.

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
(Postgres local). Saída em `saida_prova.txt`: 0 falhas, 91 verificações, tudo em ROLLBACK,
PARTE 1 e PARTE 2 aplicadas duas vezes (idempotentes). Contas em `DINHEIRO.md`.
