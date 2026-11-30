// deno test --allow-env supabase/functions/_shared/reserva_gorjeta_test.ts
// Missão cancelar-escolha-reserva-2026-11-30 (B2): a gorjeta do carrinho que ia no mesmo pagamento de um
// cartão só RESERVADO nunca foi cobrada. Num cancelamento não pode ser "devolvida" (nem ao cartão, nem ao
// saldo Bora): morre com a reserva. Prova que o código que já existe (_shared/gorjeta_devolver.ts, sem
// mudar) faz isso quando a gorjeta está 'pending' — é assim que o _shared/reserva_cartao.ts a deixa.
// Stripe e banco de brincar.
import { devolverGorjetasDoPedido } from './gorjeta_devolver.ts';
import { gorjetaNoPagamento } from './cobranca_stripe.ts';

function igual(a: unknown, b: unknown, msg: string) {
  if (JSON.stringify(a) !== JSON.stringify(b)) throw new Error(`${msg}: ${JSON.stringify(a)} != ${JSON.stringify(b)}`);
}

// deno-lint-ignore no-explicit-any
type Linha = Record<string, any>;
function bancoFalso(tips: Linha[]) {
  const rpcs: string[] = [];
  const from = (_t: string) => {
    let patch: Linha | null = null;
    const filtros: ((r: Linha) => boolean)[] = [];
    const linhas = () => tips.filter((r) => filtros.every((f) => f(r)));
    // deno-lint-ignore no-explicit-any
    const q: any = {
      select: () => q,
      update: (p: Linha) => { patch = p; return q; },
      eq: (c: string, v: unknown) => { filtros.push((r) => r[c] === v); return q; },
      in: (c: string, vs: unknown[]) => { filtros.push((r) => vs.includes(r[c])); return q; },
      // deno-lint-ignore no-explicit-any
      then: (ok: (v: any) => unknown) => {
        const alvo = linhas();
        if (patch) for (const r of alvo) Object.assign(r, patch);
        return ok({ data: alvo.map((r) => ({ ...r })), error: null });
      },
    };
    return q;
  };
  const rpc = (nome: string) => { rpcs.push(nome); return Promise.resolve({ data: {}, error: null }); };
  return { from, rpc, rpcs };
}

function stripeFalsa(estadoDoPi: string): string[] {
  const chamadas: string[] = [];
  globalThis.fetch = ((url: string | URL | Request, init?: RequestInit) => {
    const u = new URL(String(url));
    chamadas.push(`${String(init?.method ?? 'GET')} ${u.pathname}`);
    return Promise.resolve(new Response(JSON.stringify({ id: 'pi_reserva', status: estadoDoPi, amount_received: 0 }),
      { status: 200, headers: { 'Content-Type': 'application/json' } }));
  }) as typeof fetch;
  return chamadas;
}

const gorjeta = (): Linha => ({
  id: 't1', order_id: 'ped1', tvde_ride_id: null, client_user_id: 'u1', amount_cents: 200, method: 'card',
  moment: 'checkout', status: 'pending', stripe_payment_intent_id: 'pi_reserva', cobrada_junto: true,
  failure_reason: null, devolucao_tentativas: 0, stripe_account: null,
});

for (const destino of ['carteira', 'meio'] as const) {
  for (const estado of ['requires_capture', 'canceled']) {
    Deno.test(`reserva por cobrar (${estado}), cancelamento para "${destino}": a gorjeta é cancelada, nada é devolvido`, async () => {
      const chamadas = stripeFalsa(estado);
      const tips = [gorjeta()];
      const b = bancoFalso(tips);
      const r = await devolverGorjetasDoPedido(b, 'sk_x', 'ped1', destino, 'cancelado pelo cliente', 'u1');
      igual(r.devolvidaCents, 0, 'nada devolvido');
      igual(r.carteiraCents, 0, 'nada no saldo');
      igual(r.erros, 0, 'sem erros');
      igual(tips[0].status, 'cancelled', 'gorjeta cancelada');
      igual(b.rpcs, [], 'o saldo Bora não é creditado com dinheiro que não entrou');
      igual(chamadas.some((c) => c.includes('/refunds')), false, 'nenhum reembolso pedido à Stripe');
    });
  }
}

Deno.test('enquanto está só reservada, a gorjeta continua fora das contas da compra', () => {
  // (o cobranca_stripe v3 conta a gorjeta por pagar quando já leva o pagamento do pedido)
  igual(gorjetaNoPagamento([{ amount_cents: 200, status: 'pending', stripe_payment_intent_id: 'pi_reserva', devolvida_para: null }], 'pi_reserva'),
    { total: 200, porDevolverNaStripe: 200 }, 'pendente no mesmo pagamento');
});
