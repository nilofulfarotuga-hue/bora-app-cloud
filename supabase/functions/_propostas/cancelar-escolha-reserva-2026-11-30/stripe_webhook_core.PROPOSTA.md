# PROPOSTA — `supabase/functions/_shared/stripe_webhook_core.ts` v39 (reserva no cartão)

> **08/12/2026 (missão cartao-reserva-terminar):** as três inserções JÁ ESTÃO aplicadas em
> `supabase/functions/_shared/stripe_webhook_core.ts` (v39), com teste `_shared/stripe_webhook_core_reserva_test.ts`.
> Para publicar: ver `docs/missoes/cartao-reserva-terminar-2026-12-08.md` (passo 4). Este ficheiro fica só de histórico.

Missão cancelar-escolha-reserva-2026-11-30. Autorização do Danilo: 30/11/2026 05:09 e "eu autorizo" às 05:33.

O classificador do modo automático recusou a edição deste ficheiro na sessão da nuvem (zona protegida: o
webhook da Stripe). Não se contornou. Ficam aqui as três inserções, para a Claude.ai aplicar no ficheiro e
publicar as DUAS funções que o usam: `stripe-webhook` (conta pessoal) e `stripe-webhook-empresa`.

Nada do que já existe é apagado nem mudado. São só acrescentos.

**Sem esta proposta aplicada, o interruptor `cartao_reserva_ligado` tem de ficar DESLIGADO**: um cartão com o
valor reservado não dispara o `payment_intent.succeeded`, por isso o pedido nunca nasceria.

## Antes: a Stripe tem de mandar o evento novo

Nos dois destinos do webhook (conta da empresa e conta pessoal), acrescentar o evento
`payment_intent.amount_capturable_updated` à lista de eventos escutados. Os outros ficam como estão.

## Inserção 1 — import (junto dos outros imports, depois da linha do `stripe_contas.ts`)

```ts
import { marcarCobrado } from './reserva_cartao.ts'; // v39 (30/11/2026): reservar no cartão e cobrar depois
```

## Inserção 2 — rede de segurança no `payment_intent.succeeded`, ramo `draft_id`

Logo a seguir a esta linha que já existe:

```ts
          if (res.ok && finalOrderId) await registarCobranca(finalOrderId, intent);
```

acrescentar:

```ts
          // v39 (b) — pagamento que esteve só reservado e acabou de ser cobrado: se o pedido ainda
          // estiver 'authorized' (a função que cobra caiu a meio), passa a 'paid'. Pode repetir-se.
          if (res.ok && finalOrderId && intent.metadata?.bora_reserva === '1') {
            try {
              await marcarCobrado(supabase, finalOrderId, intent.id, Number(intent.amount_received ?? 0));
            } catch (e) {
              falha(`reserva: pedido não ficou pago depois da cobrança (${finalOrderId}): ${e instanceof Error ? e.message : String(e)}`);
            }
          }
```

Porquê: quem cobra é a função `capturar-reserva-pedido`, que já marca o pedido como pago. Isto só cobre o caso
de ela cair entre a cobrança na Stripe e a gravação no banco. `marcarCobrado` só mexe em pedidos que ainda
não têm a cobrança gravada.

## Inserção 3 — evento novo, antes do `case 'payment_intent.processing':`

```ts
    // ── v39 (a) — cartão com o valor RESERVADO (por cobrar) ────────────────────────────────
    // Só pedidos de entrega criados com reserva pelo create-payment-intent (bora_reserva='1' +
    // draft_id). O finalize cria o pedido em 'authorized'; a cobrança é feita mais tarde pela
    // capturar-reserva-pedido, quando o pedido avança. Falha do finalize = 500 (a Stripe repete).
    case 'payment_intent.amount_capturable_updated': {
      const intent = event.data.object as Stripe.PaymentIntent;
      const draftReserva = intent.metadata?.draft_id;
      if (intent.metadata?.bora_reserva !== '1' || !draftReserva) {
        console.log('[stripe-webhook] reserva de outro fluxo (limpeza/lavagem/casa) — nada a fazer aqui:', intent.id);
        break;
      }
      const finalizeUrl = `${Deno.env.get('SUPABASE_URL')}/functions/v1/finalize-order-from-intent`;
      const res = await fetch(finalizeUrl, {
        method: 'POST',
        headers: serverHeaders,
        body: JSON.stringify({ payment_intent_id: intent.id }),
      });
      const resBody = await res.text();
      console.log('[stripe-webhook] finalize (reserva) invoked:', intent.id, 'draft=', draftReserva,
        'status:', res.status, 'body:', resBody);
      // 409 também é falha aqui: quer dizer que o finalize no ar ainda não conhece a reserva
      // (pi_not_succeeded) — o cliente tem o valor preso e não tem pedido. A Stripe repete.
      if (res.status >= 500 || res.status === 401 || res.status === 403 || res.status === 409) {
        falha(`finalize-order-from-intent (reserva) ${res.status}: ${resBody.slice(0, 300)}`);
      }
      break;
    }
```

Porquê o filtro `bora_reserva`: a limpeza, a lavagem e a Casa também reservam no cartão e recebem este mesmo
evento. Elas têm o caminho delas (o `mark_held` da app e o webhook no `succeeded` para o MB Way). Sem o filtro,
este ramo ia tentar criar um pedido de entrega a partir de um pagamento de limpeza.

## Como conferir depois de publicar

1. Enviar da Stripe um evento de teste `payment_intent.amount_capturable_updated` sem `bora_reserva`: resposta 200
   e no registo a linha "reserva de outro fluxo".
2. Com o interruptor ligado e a app de teste: pagar um pedido de mercado com cartão. Em `stripe_webhook_events`
   aparece o evento com `processed_at` preenchido e o pedido nasce com `payment_status = 'authorized'`.
