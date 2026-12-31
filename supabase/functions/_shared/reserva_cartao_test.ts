// deno test supabase/functions/_shared/reserva_cartao_test.ts
// Missão cancelar-escolha-reserva-2026-11-30 (B2): reservar no cartão e cobrar depois.
// Stripe e banco de brincar — nada sai da máquina, nenhum pagamento real.
import {
  capturarReservaDoPedido, capturarReservaNaStripe, CONFIG_RESERVA_DESLIGADA, dadosDaReserva,
  deveReservarNoCartao, erroTransitorio, lerConfigReserva, libertarReservaDoPedido,
  pedidoAvancouParaCobrar, registarReservaDoPedido, reservaQuaseACaducar, temReservaPorTratar,
  type ConfigReserva,
} from './reserva_cartao.ts';

function igual(a: unknown, b: unknown, msg: string) {
  if (JSON.stringify(a) !== JSON.stringify(b)) throw new Error(`${msg}: ${JSON.stringify(a)} != ${JSON.stringify(b)}`);
}
function certo(c: unknown, msg: string) {
  if (!c) throw new Error(msg);
}

// ── Stripe de brincar ────────────────────────────────────────────────────────
// deno-lint-ignore no-explicit-any
type Pi = Record<string, any>;
interface StripeFalsa { pis: Record<string, Pi>; chamadas: string[]; falhar: { capture?: number | 'rede'; cancel?: number | 'rede'; get?: 'rede' } }

function ligarStripeFalsa(pis: Record<string, Pi>): StripeFalsa {
  const s: StripeFalsa = { pis, chamadas: [], falhar: {} };
  globalThis.fetch = ((url: string | URL | Request, init?: RequestInit) => {
    const u = new URL(String(url));
    const metodo = String(init?.method ?? 'GET');
    const partes = u.pathname.split('/'); // ['', 'v1', 'payment_intents', id, acao?]
    const id = decodeURIComponent(partes[3] ?? '');
    const acao = partes[4] ?? '';
    s.chamadas.push(`${metodo} ${partes[2]}/${id}${acao ? '/' + acao : ''}`);
    const resposta = (status: number, corpo: unknown) =>
      Promise.resolve(new Response(JSON.stringify(corpo), { status, headers: { 'Content-Type': 'application/json' } }));
    const pi = s.pis[id];
    if (!pi) return resposta(404, { error: { message: 'No such payment_intent', code: 'resource_missing' } });
    if (metodo === 'GET') {
      if (s.falhar.get === 'rede') return Promise.reject(new Error('rede em baixo'));
      return resposta(200, pi);
    }
    const corpo = new URLSearchParams(String(init?.body ?? ''));
    if (acao === 'capture') {
      if (s.falhar.capture === 'rede') return Promise.reject(new Error('rede em baixo'));
      if (typeof s.falhar.capture === 'number') return resposta(s.falhar.capture, { error: { message: 'erro da Stripe' } });
      if (pi.status !== 'requires_capture') return resposta(400, { error: { message: 'not capturable', code: 'payment_intent_unexpected_state' } });
      const pedido = Number(corpo.get('amount_to_capture') ?? pi.amount_capturable);
      pi.status = 'succeeded'; pi.amount_received = pedido; pi.amount_capturable = 0;
      return resposta(200, pi);
    }
    if (acao === 'cancel') {
      if (s.falhar.cancel === 'rede') return Promise.reject(new Error('rede em baixo'));
      if (typeof s.falhar.cancel === 'number') return resposta(s.falhar.cancel, { error: { message: 'erro da Stripe' } });
      if (pi.status === 'succeeded') return resposta(400, { error: { message: 'already succeeded', code: 'payment_intent_unexpected_state' } });
      pi.status = 'canceled'; pi.amount_capturable = 0;
      return resposta(200, pi);
    }
    return resposta(400, { error: { message: 'pedido desconhecido' } });
  }) as typeof fetch;
  return s;
}

// ── banco de brincar (só o que o módulo usa) ─────────────────────────────────
// deno-lint-ignore no-explicit-any
type Linha = Record<string, any>;
function bancoFalso(tabelas: Record<string, Linha[]>) {
  const rpcs: { nome: string; args: Linha }[] = [];
  const from = (t: string) => {
    let patch: Linha | null = null;
    const filtros: ((r: Linha) => boolean)[] = [];
    const linhas = () => (tabelas[t] ?? []).filter((r) => filtros.every((f) => f(r)));
    const correr = () => {
      const alvo = linhas();
      if (patch) for (const r of alvo) Object.assign(r, patch);
      return { data: alvo.map((r) => ({ ...r })), error: null };
    };
    // deno-lint-ignore no-explicit-any
    const q: any = {
      select: () => q,
      update: (p: Linha) => { patch = p; return q; },
      eq: (c: string, v: unknown) => { filtros.push((r) => r[c] === v); return q; },
      in: (c: string, vs: unknown[]) => { filtros.push((r) => vs.includes(r[c])); return q; },
      is: (c: string, v: unknown) => { filtros.push((r) => (r[c] ?? null) === v); return q; },
      maybeSingle: () => Promise.resolve({ data: linhas()[0] ? { ...linhas()[0] } : null, error: null }),
      // deno-lint-ignore no-explicit-any
      then: (ok: (v: any) => unknown) => ok(correr()),
    };
    return q;
  };
  const rpc = (nome: string, args: Linha) => {
    rpcs.push({ nome, args });
    if (nome === 'registar_cobranca_stripe') {
      const o = (tabelas.orders ?? []).find((r) => r.id === args.p_order_id);
      if (o && !o.stripe_charge_cents) o.stripe_charge_cents = args.p_cents;
    }
    return Promise.resolve({ data: true, error: null });
  };
  return { from, rpc, rpcs, tabelas };
}

const PI = 'pi_reserva';
const pedido = (extra: Linha = {}): Linha => ({
  id: 'ped1', user_id: 'u1', status: 'callingDriver', payment_status: 'authorized', payment_method: 'card',
  payment_intent_id: PI, wallet_applied_cents: 0, is_partner_store: false, service_type: 'storeShopping',
  reserva_cents: 2310, reserva_expira_em: null, reserva_capturada_em: null, reserva_libertada_em: null,
  reserva_tentativas: 0, stripe_charge_cents: 0, created_at: '2026-11-30T05:00:00Z', ...extra,
});
const piReservado = (): Pi => ({ id: PI, status: 'requires_capture', amount: 2310, amount_capturable: 2310, amount_received: 0 });
const ligado: ConfigReserva = { ...CONFIG_RESERVA_DESLIGADA, ligado: true };

// ── decidir se reserva ───────────────────────────────────────────────────────
Deno.test('interruptor desligado: nunca reserva (cobra logo, como sempre)', () => {
  igual(deveReservarNoCartao({ config: CONFIG_RESERVA_DESLIGADA, serviceType: 'restaurant' }).reservar, false, 'desligado');
});

Deno.test('ligado: restaurante e mercado reservam; Favores e outros cobram logo', () => {
  igual(deveReservarNoCartao({ config: ligado, serviceType: 'restaurant' }).reservar, true, 'restaurante');
  igual(deveReservarNoCartao({ config: ligado, serviceType: 'storeShopping' }).reservar, true, 'mercado');
  igual(deveReservarNoCartao({ config: ligado, serviceType: 'errand' }).reservar, false, 'favor');
  igual(deveReservarNoCartao({ config: ligado, serviceType: undefined }).reservar, false, 'sem tipo');
});

Deno.test('pedido marcado: perto reserva, longe demais cobra logo (a reserva caducava)', () => {
  const agora = new Date('2026-11-30T08:00:00Z');
  igual(deveReservarNoCartao({ config: ligado, serviceType: 'storeShopping', scheduledFor: '2026-12-02T08:00:00Z', agora }).reservar, true, '2 dias');
  const longe = deveReservarNoCartao({ config: ligado, serviceType: 'storeShopping', scheduledFor: '2026-12-06T08:00:00Z', agora });
  igual(longe, { reservar: false, motivo: 'marcado_longe_demais' }, '6 dias');
  igual(deveReservarNoCartao({ config: ligado, serviceType: 'storeShopping', scheduledFor: 'amanhã', agora }).reservar, false, 'hora ilegível');
});

Deno.test('ler a configuração a falhar conta como desligado', async () => {
  const partido = { from: () => ({ select: () => ({ in: () => Promise.resolve({ data: null, error: { message: 'sem rede' } }) }) }) };
  igual((await lerConfigReserva(partido)).ligado, false, 'erro');
  const lancou = { from: () => { throw new Error('boom'); } };
  igual((await lerConfigReserva(lancou)).ligado, false, 'exceção');
  const bom = { from: () => ({ select: () => ({ in: () => Promise.resolve({ data: [
    { key: 'cartao_reserva_ligado', value: true }, { key: 'cartao_reserva_servicos', value: 'restaurant, storeShopping' },
    { key: 'cartao_reserva_max_dias_marcado', value: '3' },
  ], error: null }) }) }) };
  igual(await lerConfigReserva(bom), { ligado: true, servicos: ['restaurant', 'storeShopping'], maxDiasMarcado: 3, margemHorasExpira: 12, piloto: [], cobraNoTalao: true }, 'lido');
});

Deno.test('ensaio: com contas na lista, só essas reservam; lista vazia = todos', () => {
  const ensaio: ConfigReserva = { ...ligado, piloto: ['aaaa-1111'] };
  igual(deveReservarNoCartao({ config: ensaio, serviceType: 'restaurant', userId: 'AAAA-1111' }).reservar, true, 'conta do ensaio');
  igual(deveReservarNoCartao({ config: ensaio, serviceType: 'restaurant', userId: 'bbbb-2222' }), { reservar: false, motivo: 'fora_do_ensaio' }, 'outro cliente');
  igual(deveReservarNoCartao({ config: ensaio, serviceType: 'restaurant' }).reservar, false, 'sem conta');
  igual(deveReservarNoCartao({ config: ligado, serviceType: 'restaurant', userId: 'bbbb-2222' }).reservar, true, 'sem ensaio: todos');
});

// ── quando se cobra ──────────────────────────────────────────────────────────
Deno.test('cobra-se quando o estafeta aceita, ou quando o restaurante PARCEIRO aceita', () => {
  igual(pedidoAvancouParaCobrar({ status: 'callingDriver' }), false, 'a chamar estafeta');
  igual(pedidoAvancouParaCobrar({ status: 'driverAccepted' }), true, 'estafeta aceitou');
  igual(pedidoAvancouParaCobrar({ status: 'preparing', is_partner_store: false, service_type: 'storeShopping' }), false, 'mercado a preparar');
  igual(pedidoAvancouParaCobrar({ status: 'preparing', is_partner_store: true, service_type: 'restaurant' }), true, 'parceiro aceitou');
  igual(pedidoAvancouParaCobrar({ status: 'created', is_partner_store: true, service_type: 'restaurant' }), false, 'parceiro ainda não aceitou');
});

Deno.test('espera pelo talão só na loja onde o estafeta compra; entregue sem talão cobra na mesma', () => {
  const mercado = { is_partner_store: false, service_type: 'storeShopping' };
  igual(pedidoAvancouParaCobrar({ ...mercado, status: 'driverAccepted' }, true), false, 'a comprar');
  igual(pedidoAvancouParaCobrar({ ...mercado, status: 'onTheWay', is_purchase_finalized: true }, true), true, 'talão fechado');
  igual(pedidoAvancouParaCobrar({ ...mercado, status: 'delivered' }, true), true, 'entregue sem talão');
  igual(pedidoAvancouParaCobrar({ status: 'driverAccepted', is_partner_store: true, service_type: 'restaurant' }, true), true, 'parceiro como sempre');
});

Deno.test('cobrar: o pedido fica pago, o valor cobrado fica gravado e a gorjeta do carrinho fica paga', async () => {
  const stripe = ligarStripeFalsa({ [PI]: piReservado() });
  const b = bancoFalso({
    orders: [pedido({ status: 'driverAccepted' })],
    tips: [{ id: 't1', order_id: 'ped1', cobrada_junto: true, stripe_payment_intent_id: PI, status: 'pending' }],
  });
  const r = await capturarReservaDoPedido(b, 'sk_x', 'ped1');
  igual(r.acao, 'capturada', 'ação');
  igual(r.recebidoCents, 2310, 'recebido');
  igual(b.tabelas.orders[0].payment_status, 'paid', 'pago');
  certo(b.tabelas.orders[0].reserva_capturada_em, 'hora da cobrança gravada');
  igual(b.tabelas.orders[0].stripe_charge_cents, 2310, 'cobrança gravada');
  igual(b.tabelas.tips[0].status, 'succeeded', 'gorjeta paga');
  igual(stripe.chamadas.filter((c) => c.endsWith('/capture')).length, 1, 'uma cobrança');
});

Deno.test('cobrar duas vezes: a segunda não cobra outra vez', async () => {
  const stripe = ligarStripeFalsa({ [PI]: piReservado() });
  const b = bancoFalso({ orders: [pedido({ status: 'driverAccepted' })], tips: [] });
  await capturarReservaDoPedido(b, 'sk_x', 'ped1');
  const r2 = await capturarReservaDoPedido(b, 'sk_x', 'ped1');
  igual(r2.acao, 'nao_reservada', 'segunda');
  igual(stripe.chamadas.filter((c) => c.endsWith('/capture')).length, 1, 'uma cobrança só');
});

Deno.test('cobrar com a reserva já caída: falha de vez e o pedido fica sem pagamento', async () => {
  ligarStripeFalsa({ [PI]: { ...piReservado(), status: 'canceled', amount_capturable: 0 } });
  const b = bancoFalso({ orders: [pedido({ status: 'driverAccepted' })], tips: [] });
  const r = await capturarReservaDoPedido(b, 'sk_x', 'ped1');
  igual(r.acao, 'falhou_definitivo', 'ação');
  igual(b.tabelas.orders[0].payment_status, 'failed', 'failed');
  igual(b.tabelas.orders[0].reserva_tentativas, 1, 'tentativa contada');
  // já não há reserva na Stripe: deixa de estar "por tratar" (a ronda não volta a pegar nela)
  certo(b.tabelas.orders[0].reserva_libertada_em, 'reserva dada como caída');
  igual(temReservaPorTratar(b.tabelas.orders[0]), false, 'fora da ronda');
});

Deno.test('cobrar com a Stripe em baixo: fica reservado para a ronda tentar outra vez', async () => {
  const stripe = ligarStripeFalsa({ [PI]: piReservado() });
  stripe.falhar.capture = 'rede';
  const b = bancoFalso({ orders: [pedido({ status: 'driverAccepted' })], tips: [] });
  const r = await capturarReservaDoPedido(b, 'sk_x', 'ped1');
  igual(r.acao, 'falhou_tentar_de_novo', 'ação');
  igual(b.tabelas.orders[0].payment_status, 'authorized', 'continua reservado');
  igual(r.tentativas, 1, 'tentativas');
  stripe.falhar.capture = undefined;
  igual((await capturarReservaDoPedido(b, 'sk_x', 'ped1')).acao, 'capturada', 'à segunda cobra');
});

Deno.test('erro 500 da Stripe é passageiro; cartão recusado (402) e pedido mal feito (400) são definitivos', () => {
  igual([erroTransitorio(null), erroTransitorio(500), erroTransitorio(429), erroTransitorio(409)], [true, true, true, true], 'passageiros');
  igual([erroTransitorio(400), erroTransitorio(402), erroTransitorio(404)], [false, false, false], 'definitivos');
});

Deno.test('cobrar menos do que o reservado: manda o valor e a Stripe liberta o resto', async () => {
  const stripe = ligarStripeFalsa({ [PI]: piReservado() });
  const r = await capturarReservaNaStripe('sk_x', PI, 2000);
  igual(r, { acao: 'capturada', piStatus: 'succeeded', recebidoCents: 2000 }, 'parcial');
  igual(stripe.pis[PI].amount_received, 2000, 'recebido');
  // acima do reservado nunca: cobra o reservado inteiro (o resto é o fluxo de extra que já existe)
  ligarStripeFalsa({ [PI]: piReservado() });
  igual((await capturarReservaNaStripe('sk_x', PI, 9999)).recebidoCents, 2310, 'tecto = reservado');
});

Deno.test('pedido cancelado que chega à cobrança: liberta em vez de cobrar', async () => {
  const stripe = ligarStripeFalsa({ [PI]: piReservado() });
  const b = bancoFalso({ orders: [pedido({ status: 'cancelled' })], tips: [] });
  const r = await capturarReservaDoPedido(b, 'sk_x', 'ped1');
  igual(r.acao, 'libertada', 'ação');
  igual(stripe.pis[PI].status, 'canceled', 'reserva libertada');
  igual(stripe.chamadas.filter((c) => c.endsWith('/capture')).length, 0, 'nenhuma cobrança');
});

// ── libertar ─────────────────────────────────────────────────────────────────
Deno.test('cancelar antes de cobrar: liberta a reserva, sem reembolso nenhum, e a gorjeta cai', async () => {
  const stripe = ligarStripeFalsa({ [PI]: piReservado() });
  const b = bancoFalso({
    orders: [pedido({ status: 'cancelled' })],
    tips: [{ id: 't1', order_id: 'ped1', cobrada_junto: true, stripe_payment_intent_id: PI, status: 'pending' }],
  });
  const r = await libertarReservaDoPedido(b, 'sk_x', 'ped1');
  igual(r, { acao: 'libertada', reservadoCents: 2310, piStatus: 'canceled' }, 'resultado');
  igual(b.tabelas.orders[0].payment_status, 'cancelled_no_charge', 'sem cobrança');
  certo(b.tabelas.orders[0].reserva_libertada_em, 'hora gravada');
  igual(b.tabelas.tips[0].status, 'cancelled', 'gorjeta cancelada (nunca foi cobrada)');
  igual(stripe.chamadas.some((c) => c.includes('refunds')), false, 'nenhum reembolso');
  igual(b.rpcs.length, 0, 'nada creditado em lado nenhum');
});

Deno.test('libertar duas vezes: a segunda não faz nada', async () => {
  const stripe = ligarStripeFalsa({ [PI]: piReservado() });
  const b = bancoFalso({ orders: [pedido({ status: 'cancelled' })], tips: [] });
  await libertarReservaDoPedido(b, 'sk_x', 'ped1');
  const r2 = await libertarReservaDoPedido(b, 'sk_x', 'ped1');
  igual(r2.acao, 'nao_reservada', 'segunda');
  igual(stripe.chamadas.filter((c) => c.endsWith('/cancel')).length, 1, 'um cancelamento só');
});

Deno.test('outra função já mudou o estado do pagamento: a reserva liberta-se na mesma', async () => {
  const stripe = ligarStripeFalsa({ [PI]: piReservado() });
  const b = bancoFalso({ orders: [pedido({ status: 'cancelled', payment_status: 'cancelled_no_charge' })], tips: [] });
  certo(temReservaPorTratar(b.tabelas.orders[0]), 'ainda há reserva por tratar');
  const r = await libertarReservaDoPedido(b, 'sk_x', 'ped1');
  igual(r.acao, 'libertada', 'ação');
  igual(stripe.pis[PI].status, 'canceled', 'libertada na Stripe');
});

Deno.test('a cobrança entrou mesmo antes do cancelamento: não se liberta, o pedido fica pago', async () => {
  ligarStripeFalsa({ [PI]: { ...piReservado(), status: 'succeeded', amount_capturable: 0, amount_received: 2310 } });
  const b = bancoFalso({ orders: [pedido({ status: 'cancelled' })], tips: [] });
  const r = await libertarReservaDoPedido(b, 'sk_x', 'ped1');
  igual(r.acao, 'ja_cobrada', 'ação');
  igual(b.tabelas.orders[0].payment_status, 'paid', 'pago: segue o reembolso normal');
  igual(b.tabelas.orders[0].stripe_charge_cents, 2310, 'cobrança gravada');
});

Deno.test('pedido pago normal (sem reserva): libertar não lhe toca', async () => {
  const stripe = ligarStripeFalsa({ [PI]: { ...piReservado(), status: 'succeeded' } });
  const b = bancoFalso({ orders: [pedido({ payment_status: 'paid', reserva_cents: null })], tips: [] });
  igual((await libertarReservaDoPedido(b, 'sk_x', 'ped1')).acao, 'nao_reservada', 'ação');
  igual(stripe.chamadas.length, 0, 'nem se fala com a Stripe');
});

// ── nascer reservado ─────────────────────────────────────────────────────────
Deno.test('pedido nasce pago e passa a reservado; a gorjeta do carrinho volta a pendente', async () => {
  const b = bancoFalso({
    orders: [pedido({ payment_status: 'paid', reserva_cents: null })],
    tips: [{ id: 't1', order_id: 'ped1', cobrada_junto: true, stripe_payment_intent_id: PI, status: 'succeeded', paid_at: 'x' }],
  });
  const pi = { ...piReservado(), latest_charge: { payment_method_details: { card: { capture_before: 1796000000 } } } };
  igual(await registarReservaDoPedido(b, 'ped1', pi), true, 'marcou');
  igual(b.tabelas.orders[0].payment_status, 'authorized', 'reservado');
  igual(b.tabelas.orders[0].reserva_cents, 2310, 'valor');
  igual(b.tabelas.orders[0].reserva_expira_em, new Date(1796000000 * 1000).toISOString(), 'hora-limite da Stripe');
  igual(b.tabelas.tips[0].status, 'pending', 'gorjeta pendente');
  // pagamento já cobrado nunca vira reserva
  igual(await registarReservaDoPedido(b, 'ped1', { ...pi, status: 'succeeded' }), false, 'cobrado não é reserva');
  igual(dadosDaReserva({ amount_capturable: 500 }), { cents: 500, expiraEm: null }, 'sem hora-limite');
});

Deno.test('reserva quase a caducar: cobra-se antes de se perder', () => {
  const agora = new Date('2026-12-04T12:00:00Z');
  igual(reservaQuaseACaducar({ reserva_expira_em: '2026-12-04T20:00:00Z' }, ligado, agora), true, 'faltam 8 h');
  igual(reservaQuaseACaducar({ reserva_expira_em: '2026-12-06T20:00:00Z' }, ligado, agora), false, 'faltam 2 dias');
  igual(reservaQuaseACaducar({ created_at: '2026-11-30T05:00:00Z' }, ligado, agora), true, 'sem hora-limite, 4 dias e 7 h');
  igual(reservaQuaseACaducar({ created_at: '2026-12-03T05:00:00Z' }, ligado, agora), false, 'sem hora-limite, 1 dia');
});
