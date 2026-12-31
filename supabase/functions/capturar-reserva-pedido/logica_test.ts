// deno test supabase/functions/capturar-reserva-pedido/logica_test.ts
// Missão cancelar-escolha-reserva-2026-11-30 (B2): o que a função faz quando cobra, liberta e faz a ronda.
// Stripe e banco de brincar — nada sai da máquina, nenhum pagamento real.
import { capturar, type Deps, libertar, varrer } from './logica.ts';

function igual(a: unknown, b: unknown, msg: string) {
  if (JSON.stringify(a) !== JSON.stringify(b)) throw new Error(`${msg}: ${JSON.stringify(a)} != ${JSON.stringify(b)}`);
}
function certo(c: unknown, msg: string) {
  if (!c) throw new Error(msg);
}

// ── Stripe de brincar ────────────────────────────────────────────────────────
// deno-lint-ignore no-explicit-any
type Pi = Record<string, any>;
interface StripeFalsa { pis: Record<string, Pi>; chamadas: string[]; capturaEmBaixo: boolean }
function ligarStripeFalsa(pis: Record<string, Pi>): StripeFalsa {
  const s: StripeFalsa = { pis, chamadas: [], capturaEmBaixo: false };
  globalThis.fetch = ((url: string | URL | Request, init?: RequestInit) => {
    const u = new URL(String(url));
    const metodo = String(init?.method ?? 'GET');
    const partes = u.pathname.split('/');
    const resposta = (status: number, corpo: unknown) =>
      Promise.resolve(new Response(JSON.stringify(corpo), { status, headers: { 'Content-Type': 'application/json' } }));
    if (partes[2] === 'refunds') {
      const campos = new URLSearchParams(String(init?.body ?? ''));
      const pi = s.pis[campos.get('payment_intent') ?? ''];
      s.chamadas.push(`POST refunds/${pi?.id}${campos.get('amount') ? ':' + campos.get('amount') : ''}`);
      return resposta(200, { id: 're_1', amount: Number(campos.get('amount') ?? pi?.amount_received ?? 0) });
    }
    const id = decodeURIComponent(partes[3] ?? '');
    const acao = partes[4] ?? '';
    s.chamadas.push(`${metodo} ${id}${acao ? '/' + acao : ''}`);
    const pi = s.pis[id];
    if (!pi) return resposta(404, { error: { message: 'No such payment_intent' } });
    if (metodo === 'GET') return resposta(200, pi);
    if (acao === 'capture') {
      if (s.capturaEmBaixo) return Promise.reject(new Error('rede em baixo'));
      if (pi.status !== 'requires_capture') return resposta(400, { error: { message: 'not capturable' } });
      const quanto = new URLSearchParams(String(init?.body ?? '')).get('amount_to_capture');
      pi.status = 'succeeded'; pi.amount_received = quanto ? Number(quanto) : pi.amount_capturable; pi.amount_capturable = 0;
      return resposta(200, pi);
    }
    if (acao === 'cancel') {
      if (pi.status === 'succeeded') return resposta(400, { error: { message: 'already succeeded' } });
      pi.status = 'canceled'; pi.amount_capturable = 0;
      return resposta(200, pi);
    }
    return resposta(400, { error: { message: 'pedido desconhecido' } });
  }) as typeof fetch;
  return s;
}

// ── banco de brincar ─────────────────────────────────────────────────────────
// deno-lint-ignore no-explicit-any
type Linha = Record<string, any>;
function mundo(orders: Linha[], settings: Linha[] = []) {
  const tabelas: Record<string, Linha[]> = { orders, tips: [], e2e_log: [], platform_settings: settings };
  const rpcs: { nome: string; args: Linha }[] = [];
  const avisos: { destino: string; corpo: Linha }[] = [];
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
      insert: (row: Linha) => { (tabelas[t] ??= []).push(row); return Promise.resolve({ data: null, error: null }); },
      update: (p: Linha) => { patch = p; return q; },
      eq: (c: string, v: unknown) => { filtros.push((r) => r[c] === v); return q; },
      in: (c: string, vs: unknown[]) => { filtros.push((r) => vs.includes(r[c])); return q; },
      is: (c: string, v: unknown) => { filtros.push((r) => (r[c] ?? null) === v); return q; },
      not: (c: string, _op: string, lista: string) => {
        const fora = lista.replace(/[()"]/g, '').split(',');
        filtros.push((r) => !fora.includes(String(r[c])));
        return q;
      },
      // o único .or() usado é o filtro "reserva por tratar"
      or: () => {
        filtros.push((r) => r.payment_status === 'authorized' ||
          (Number(r.reserva_cents ?? 0) > 0 && !r.reserva_capturada_em && !r.reserva_libertada_em));
        return q;
      },
      gte: (c: string, v: string) => { filtros.push((r) => String(r[c]) >= v); return q; },
      order: () => q,
      limit: () => q,
      maybeSingle: () => Promise.resolve({ data: linhas()[0] ? { ...linhas()[0] } : null, error: null }),
      // deno-lint-ignore no-explicit-any
      then: (ok: (v: any) => unknown) => ok(correr()),
    };
    return q;
  };
  const rpc = (nome: string, args: Linha) => {
    rpcs.push({ nome, args });
    if (nome === 'registar_cobranca_stripe') {
      const o = orders.find((r) => r.id === args.p_order_id);
      if (o && !o.stripe_charge_cents) o.stripe_charge_cents = args.p_cents;
    }
    return Promise.resolve({ data: {}, error: null });
  };
  const deps: Deps = {
    admin: { from, rpc },
    chaveDoPedido: () => 'sk_x',
    chamarFuncao: (destino, corpo) => { avisos.push({ destino, corpo: corpo as Linha }); return Promise.resolve({ ok: true }); },
  };
  const alertas = () => rpcs.filter((r) => r.nome === 'notify_admin_urgent_push').map((r) => String(r.args.p_event_type));
  const saldo = () => rpcs.filter((r) => r.nome === 'wallet_credit_refund_split');
  return { deps, tabelas, rpcs, avisos, alertas, saldo };
}

const pedido = (extra: Linha = {}): Linha => ({
  id: 'ped1', user_id: 'u1', status: 'driverAccepted', payment_status: 'authorized', payment_method: 'card',
  payment_intent_id: 'pi_1', wallet_applied_cents: 0, is_partner_store: false, service_type: 'storeShopping',
  cancellation_initiator: null, assigned_driver_id: 'd1', restaurant_id: 'r1',
  reserva_cents: 2310, reserva_expira_em: null, reserva_capturada_em: null, reserva_libertada_em: null,
  reserva_tentativas: 0, reserva_alertada_em: null, stripe_charge_cents: 0, stripe_account: 'empresa',
  created_at: new Date().toISOString(), ...extra,
});
const reservado = (id = 'pi_1'): Pi => ({ id, status: 'requires_capture', amount: 2310, amount_capturable: 2310, amount_received: 0 });

Deno.test('o estafeta aceitou: cobra, o pedido fica pago, fica registado e ninguém é alarmado', async () => {
  ligarStripeFalsa({ pi_1: reservado() });
  const m = mundo([pedido()]);
  const r = await capturar(m.deps, 'ped1', 'gatilho');
  igual([r.acao, r.cents], ['capturada', 2310], 'resultado');
  igual(m.tabelas.orders[0].payment_status, 'paid', 'pago');
  igual(m.tabelas.e2e_log.map((l) => l.estado), ['ok'], 'registo');
  igual(m.alertas(), [], 'sem alertas');
  igual(m.avisos, [], 'sem avisos a ninguém');
});

Deno.test('a reserva caiu: o pedido é cancelado pelo sistema, o saldo volta, cliente e estafeta são avisados, o admin recebe alerta', async () => {
  ligarStripeFalsa({ pi_1: { ...reservado(), status: 'canceled', amount_capturable: 0 } });
  const m = mundo([pedido({ wallet_applied_cents: 500 })]);
  const r = await capturar(m.deps, 'ped1', 'gatilho');
  igual(r.acao, 'falhou_definitivo', 'ação');
  const o = m.tabelas.orders[0];
  igual([o.status, o.cancellation_initiator, o.cancel_reason, o.payment_status],
    ['cancelled', 'system', 'payment_capture_failed', 'failed'], 'o estafeta não vai comprar: pedido cancelado');
  igual(m.saldo().map((s) => [s.args.p_total_cents, s.args.p_idempotency_key]), [[500, 'ped1']], 'saldo de volta, uma vez, com chave');
  igual(m.avisos.map((a) => a.destino), ['notify-client', 'notify-driver'], 'avisos');
  certo(String(m.avisos[0].corpo.body).includes('Não te foi cobrado nada'), 'o cliente sabe que não pagou');
  certo(String(m.avisos[1].corpo.vendorName).includes('Não compres'), 'o estafeta sabe que não compra');
  igual(m.alertas(), ['reserva_cartao_falhou'], 'alerta ao admin');
});

Deno.test('a reserva caiu num pedido já entregue: não se cancela, alerta uma vez só', async () => {
  ligarStripeFalsa({ pi_1: { ...reservado(), status: 'canceled', amount_capturable: 0 } });
  const m = mundo([pedido({ status: 'delivered' })]);
  await capturar(m.deps, 'ped1', 'ronda');
  igual(m.tabelas.orders[0].status, 'delivered', 'não se cancela um pedido entregue');
  igual(m.alertas(), ['reserva_cartao_falhou'], 'alerta');
  igual((await capturar(m.deps, 'ped1', 'ronda')).acao, 'nao_reservada', 'a ronda não volta a pegar nele');
  igual(m.alertas().length, 1, 'não repete o alerta');
});

Deno.test('Stripe em baixo: fica reservado, não se cancela nada, e à 3.ª falha o admin é avisado uma vez', async () => {
  const s = ligarStripeFalsa({ pi_1: reservado() });
  s.capturaEmBaixo = true;
  const m = mundo([pedido()]);
  for (let i = 0; i < 4; i++) igual((await capturar(m.deps, 'ped1', 'ronda')).acao, 'falhou_tentar_de_novo', `tentativa ${i + 1}`);
  igual([m.tabelas.orders[0].status, m.tabelas.orders[0].payment_status, m.tabelas.orders[0].reserva_tentativas],
    ['driverAccepted', 'authorized', 4], 'continua vivo e reservado');
  igual(m.alertas(), ['reserva_cartao_a_falhar'], 'um alerta, à 3.ª');
  s.capturaEmBaixo = false;
  igual((await capturar(m.deps, 'ped1', 'ronda')).acao, 'capturada', 'quando a Stripe volta, cobra');
});

Deno.test('cancelado pelo SISTEMA antes de cobrar: liberta a reserva e o saldo usado volta sozinho (regra de 07/10)', async () => {
  const s = ligarStripeFalsa({ pi_1: reservado() });
  const m = mundo([pedido({ status: 'cancelled', cancellation_initiator: 'system', wallet_applied_cents: 300 })]);
  const r = await libertar(m.deps, 'ped1');
  igual([r.acao, r.reservado_cents, r.saldo_cents], ['libertada', 2310, 300], 'resultado');
  igual(s.pis.pi_1.status, 'canceled', 'reserva libertada');
  igual(s.chamadas.some((c) => c.includes('refunds')), false, 'nenhum reembolso (não houve cobrança)');
});

Deno.test('cancelado pelo CLIENTE: liberta a reserva mas não mexe no saldo (a função de cancelar trata, com a escolha dele)', async () => {
  ligarStripeFalsa({ pi_1: reservado() });
  const m = mundo([pedido({ status: 'cancelled', cancellation_initiator: 'client', wallet_applied_cents: 300 })]);
  igual((await libertar(m.deps, 'ped1')).acao, 'libertada', 'ação');
  igual(m.saldo(), [], 'saldo não tocado aqui');
});

Deno.test('pedido vivo nunca se liberta (ficava sem pagamento)', async () => {
  const s = ligarStripeFalsa({ pi_1: reservado() });
  const m = mundo([pedido({ status: 'callingDriver' })]);
  igual((await libertar(m.deps, 'ped1')).acao, 'pedido_vivo_nao_se_liberta', 'ação');
  igual(s.chamadas, [], 'nem se fala com a Stripe');
});

Deno.test('cobrado no instante do cancelamento pelo CLIENTE: não devolve aqui (evita devolver duas vezes), só alerta', async () => {
  const s = ligarStripeFalsa({ pi_1: { ...reservado(), status: 'succeeded', amount_capturable: 0, amount_received: 2310 } });
  const m = mundo([pedido({ status: 'cancelled', cancellation_initiator: 'client' })]);
  const r = await libertar(m.deps, 'ped1');
  igual([r.acao, r.so_alerta], ['cobrado_em_pedido_morto', true], 'resultado');
  igual(s.chamadas.some((c) => c.includes('refunds')), false, 'nenhum reembolso feito aqui');
  igual(m.alertas(), ['reserva_cobrada_pedido_cancelado'], 'o admin confere');
});

Deno.test('cobrado no instante do cancelamento pelo SISTEMA: devolve tudo ao cartão, uma vez', async () => {
  const s = ligarStripeFalsa({ pi_1: { ...reservado(), status: 'succeeded', amount_capturable: 0, amount_received: 2310 } });
  const m = mundo([pedido({ status: 'cancelled', cancellation_initiator: 'system' })]);
  const r = await libertar(m.deps, 'ped1');
  igual([r.acao, r.cents], ['cobrado_em_pedido_morto', 2310], 'resultado');
  igual(s.chamadas.filter((c) => c.includes('refunds')).length, 1, 'um reembolso');
  igual([m.tabelas.orders[0].payment_status, m.tabelas.orders[0].refund_method, m.tabelas.orders[0].refund_amount],
    ['refunded', 'stripe', 23.1], 'gravado');
});

// ── 31/12/2026: a loja onde o estafeta compra só cobra depois do talão ──────
Deno.test('talão mais barato: cobra só o valor certo e a Stripe solta o resto, sem reembolso', async () => {
  const s = ligarStripeFalsa({ pi_1: reservado() });
  const m = mundo([pedido({ status: 'onTheWay', is_purchase_finalized: true, reserva_a_cobrar_cents: 2033 })]);
  const r = await capturar(m.deps, 'ped1', 'gatilho');
  igual([r.acao, r.cents, r.devolvido_cents], ['capturada', 2033, undefined], 'resultado');
  igual([m.tabelas.orders[0].payment_status, m.tabelas.orders[0].stripe_charge_cents], ['paid', 2033], 'pedido pago pelo valor certo');
  igual(s.chamadas.some((c) => c.includes('refunds')), false, 'nenhum reembolso');
  igual(m.saldo(), [], 'nada no saldo');
});

Deno.test('a ronda e o talão cruzaram-se e cobrou-se tudo: o que foi a mais volta ao cartão', async () => {
  const s = ligarStripeFalsa({ pi_1: { ...reservado(), status: 'succeeded', amount_capturable: 0, amount_received: 2310 } });
  const m = mundo([pedido({ status: 'onTheWay', is_purchase_finalized: true, reserva_a_cobrar_cents: 2033 })]);
  const r = await capturar(m.deps, 'ped1', 'gatilho');
  igual([r.acao, r.devolvido_cents], ['ja_capturada', 277], 'resultado');
  igual(s.chamadas.filter((c) => c.includes('refunds')), ['POST refunds/pi_1:277'], 'um reembolso, só da diferença');
});

Deno.test('compra feita e o cartão não deixa cobrar: o pedido NÃO se cancela, o admin é avisado uma vez', async () => {
  ligarStripeFalsa({ pi_1: { ...reservado(), status: 'canceled', amount_capturable: 0 } });
  const m = mundo([pedido({ status: 'onTheWay', is_purchase_finalized: true, reserva_a_cobrar_cents: 2033 })]);
  igual((await capturar(m.deps, 'ped1', 'gatilho')).cancelado, false, 'não cancela');
  igual([m.tabelas.orders[0].status, m.alertas(), m.avisos.length], ['onTheWay', ['reserva_cartao_falhou'], 0], 'segue, com alerta');
});

Deno.test('a ronda não cobra enquanto o estafeta compra; com o interruptor desligado cobra como antes', async () => {
  const s = ligarStripeFalsa({ pi_1: reservado() });
  igual((await varrer(mundo([pedido()]).deps)).a_espera, 1, 'à espera do talão');
  igual(s.pis.pi_1.status, 'requires_capture', 'por cobrar');
  await varrer(mundo([pedido()], [{ key: 'cartao_reserva_cobra_no_talao', value: false }]).deps);
  igual(s.pis.pi_1.status, 'succeeded', 'desligado = quando o estafeta aceita');
});

Deno.test('a ronda: liberta os mortos, cobra os que avançaram e os quase a caducar, deixa os outros à espera', async () => {
  const agora = new Date('2026-12-04T12:00:00Z');
  const s = ligarStripeFalsa({ pi_a: reservado('pi_a'), pi_b: reservado('pi_b'), pi_c: reservado('pi_c'), pi_d: reservado('pi_d') });
  const m = mundo([
    pedido({ id: 'a', payment_intent_id: 'pi_a', status: 'cancelled', cancellation_initiator: 'client', created_at: '2026-12-04T10:00:00Z' }),
    pedido({ id: 'b', payment_intent_id: 'pi_b', status: 'driverAccepted', is_purchase_finalized: true, created_at: '2026-12-04T10:05:00Z' }),
    pedido({ id: 'c', payment_intent_id: 'pi_c', status: 'callingDriver', created_at: '2026-12-04T11:00:00Z', reserva_expira_em: '2026-12-09T11:00:00Z' }),
    pedido({ id: 'd', payment_intent_id: 'pi_d', status: 'callingDriver', created_at: '2026-11-30T05:00:00Z', reserva_expira_em: '2026-12-04T20:00:00Z' }),
    pedido({ id: 'e', payment_intent_id: 'pi_e', status: 'driverAccepted', payment_status: 'paid', reserva_cents: null, created_at: '2026-12-04T11:30:00Z' }),
  ]);
  const r = await varrer(m.deps, agora);
  igual([r.vistos, r.a_espera], [4, 1], 'pedido pago normal nem entra na ronda');
  igual([s.pis.pi_a.status, s.pis.pi_b.status, s.pis.pi_c.status, s.pis.pi_d.status],
    ['canceled', 'succeeded', 'requires_capture', 'succeeded'], 'o que a Stripe ficou a ter');
  igual(m.tabelas.orders.map((o) => o.payment_status), ['cancelled_no_charge', 'paid', 'authorized', 'paid', 'paid'], 'pedidos');
});
