// supabase/functions/_shared/reserva_cartao.ts — missão cancelar-escolha-reserva-2026-11-30 (B2)
// Autorização do Danilo: 30/11/2026 05:09 ("faz do jeito que a Uber faz") e "eu autorizo" às 05:33.
//
// RESERVAR E COBRAR DEPOIS, só no cartão. O pagamento do pedido de entrega deixa de ser cobrado ao
// confirmar: o banco do cliente só RESERVA o valor (PaymentIntent em `requires_capture`) e a Bora
// cobra (captura) quando o pedido avança — o restaurante parceiro aceita, ou o estafeta aceita. Se o
// cliente cancelar antes disso, a reserva é libertada e ninguém paga taxa nenhuma.
//
//   orders.payment_status = 'authorized'  → reservado, por cobrar (para as apps conta como pago)
//   orders.payment_status = 'paid'        → cobrado (a partir daqui tudo é igual a antes desta missão)
//   orders.payment_status = 'cancelled_no_charge' → a reserva foi libertada, nada foi cobrado
//
// Tudo atrás do interruptor platform_settings.cartao_reserva_ligado (nasce DESLIGADO). Ler a
// configuração a falhar conta como DESLIGADO: nunca se reserva por engano.
//
// Este ficheiro não importa nada de fora (nem a biblioteca da Stripe): fala com a Stripe por `fetch`,
// para os testes correrem com a Stripe simulada (reserva_cartao_test.ts). Quem chama dá a chave da
// conta onde o pedido foi pago (_shared/stripe_contas.ts).
//
// A gorjeta do carrinho que vai no mesmo pagamento (tips.cobrada_junto) acompanha: fica 'pending'
// enquanto o valor está só reservado e passa a 'succeeded' na cobrança. Assim o código que já existe
// (_shared/gorjeta_devolver.ts, _shared/cobranca_stripe.ts v3) trata-a sem mudar: reserva libertada =
// gorjeta cancelada, nunca "devolvida" de um dinheiro que não entrou.

// deno-lint-ignore no-explicit-any
type Cliente = any;

export const PAGAMENTO_RESERVADO = 'authorized';

// ───────────────────────────── configuração ─────────────────────────────

export interface ConfigReserva {
  /** interruptor geral: desligado = cobra-se logo, como sempre */
  ligado: boolean;
  /** tipos de pedido que reservam (os outros cobram logo) */
  servicos: string[];
  /** pedido marcado para mais longe do que isto cobra logo (a reserva do cartão não dura para sempre) */
  maxDiasMarcado: number;
  /** cobra-se sozinho quando faltar menos do que isto para a reserva caducar */
  margemHorasExpira: number;
  /**
   * Ensaio: com contas aqui (ids de utilizador), SÓ essas reservam; os outros clientes cobram logo.
   * Vazio = todos. Serve para o Danilo provar com a conta dele antes de abrir a toda a gente.
   */
  piloto: string[];
  /**
   * 31/12/2026 (ordem do Danilo): na loja onde o ESTAFETA compra (não-parceira) só se cobra depois do
   * talão, e só o valor certo. Desligado = cobra o reservado inteiro quando o estafeta aceita.
   */
  cobraNoTalao: boolean;
}

export const CONFIG_RESERVA_DESLIGADA: ConfigReserva = {
  ligado: false,
  servicos: ['restaurant', 'storeShopping'],
  maxDiasMarcado: 4,
  margemHorasExpira: 12,
  piloto: [],
  // não conseguir ler a configuração = esperar pelo talão (nunca cobrar cedo demais por engano)
  cobraNoTalao: true,
};

/** platform_settings.value é jsonb: pode vir true, "true", 4, "4"… */
function texto(v: unknown): string {
  if (v === null || v === undefined) return '';
  return String(v).replace(/^"|"$/g, '').trim();
}

/** Lê os seis settings. Qualquer erro = DESLIGADO (nunca abre a reserva por engano). */
export async function lerConfigReserva(admin: Cliente): Promise<ConfigReserva> {
  try {
    const { data, error } = await admin.from('platform_settings').select('key, value').in('key', [
      'cartao_reserva_ligado', 'cartao_reserva_servicos',
      'cartao_reserva_max_dias_marcado', 'cartao_reserva_margem_horas', 'cartao_reserva_piloto', 'cartao_reserva_cobra_no_talao',
    ]);
    if (error || !Array.isArray(data)) return CONFIG_RESERVA_DESLIGADA;
    const m: Record<string, string> = {};
    for (const r of data) m[String(r.key)] = texto(r.value);
    const servicos = (m['cartao_reserva_servicos'] ?? '').split(',').map((s) => s.trim()).filter(Boolean);
    const dias = Number(m['cartao_reserva_max_dias_marcado']);
    const horas = Number(m['cartao_reserva_margem_horas']);
    return {
      ligado: m['cartao_reserva_ligado'] === 'true',
      servicos: servicos.length > 0 ? servicos : CONFIG_RESERVA_DESLIGADA.servicos,
      maxDiasMarcado: Number.isFinite(dias) && dias >= 0 ? dias : CONFIG_RESERVA_DESLIGADA.maxDiasMarcado,
      margemHorasExpira: Number.isFinite(horas) && horas > 0 ? horas : CONFIG_RESERVA_DESLIGADA.margemHorasExpira,
      piloto: (m['cartao_reserva_piloto'] ?? '').split(',').map((s) => s.trim().toLowerCase()).filter(Boolean),
      cobraNoTalao: m['cartao_reserva_cobra_no_talao'] !== 'false',
    };
  } catch (_) {
    return CONFIG_RESERVA_DESLIGADA;
  }
}

/**
 * Este pagamento de cartão é só reservado? Só quando o interruptor está ligado, o cliente está no
 * ensaio (se houver ensaio), o tipo de pedido está na lista e o pedido não está marcado para longe
 * demais (a reserva caducava antes da hora).
 */
export function deveReservarNoCartao(c: {
  config: ConfigReserva; serviceType: unknown; scheduledFor?: unknown; agora?: Date; userId?: unknown;
}): { reservar: boolean; motivo: string } {
  if (!c.config.ligado) return { reservar: false, motivo: 'interruptor_desligado' };
  if (c.config.piloto.length > 0 && !c.config.piloto.includes(String(c.userId ?? '').toLowerCase())) {
    return { reservar: false, motivo: 'fora_do_ensaio' };
  }
  const servico = String(c.serviceType ?? '');
  if (!c.config.servicos.includes(servico)) return { reservar: false, motivo: `servico_fora_da_lista:${servico || 'vazio'}` };
  const marcado = c.scheduledFor === null || c.scheduledFor === undefined ? '' : String(c.scheduledFor).trim();
  if (marcado) {
    const quando = Date.parse(marcado);
    if (!Number.isFinite(quando)) return { reservar: false, motivo: 'hora_marcada_ilegivel' };
    const agora = (c.agora ?? new Date()).getTime();
    if (quando - agora > c.config.maxDiasMarcado * 86_400_000) return { reservar: false, motivo: 'marcado_longe_demais' };
  }
  return { reservar: true, motivo: 'reservar' };
}

// ───────────────────────────── Stripe (por fetch) ─────────────────────────────

export class ErroStripe extends Error {
  status: number | null;
  code: string | null;
  /** repetir pode resolver (rede, limite de chamadas, erro da Stripe); senão é definitivo */
  transitorio: boolean;
  constructor(msg: string, status: number | null, code: string | null) {
    super(msg);
    this.status = status;
    this.code = code;
    this.transitorio = erroTransitorio(status, code);
  }
}

/** Sem resposta (rede/tempo), 409 (a Stripe está a mexer no mesmo objeto), 429 ou 5xx: vale a pena repetir. */
export function erroTransitorio(status: number | null, code?: string | null): boolean {
  if (status === null) return true;
  if (status === 409 || status === 429 || status >= 500) return true;
  return code === 'lock_timeout' || code === 'rate_limit';
}

// deno-lint-ignore no-explicit-any
export async function stripeChamar(key: string, metodo: 'GET' | 'POST', caminho: string, campos?: Record<string, string>, idem?: string): Promise<any> {
  if (!key) throw new ErroStripe('stripe_key_em_falta', 401, 'sem_chave');
  const headers: Record<string, string> = { Authorization: `Bearer ${key}` };
  let body: string | undefined;
  if (metodo === 'POST') {
    headers['Content-Type'] = 'application/x-www-form-urlencoded';
    if (idem) headers['Idempotency-Key'] = idem;
    body = new URLSearchParams(campos ?? {}).toString();
  }
  let res: Response;
  try {
    res = await fetch(`https://api.stripe.com${caminho}`, { method: metodo, headers, body, signal: AbortSignal.timeout(15000) });
  } catch (e) {
    throw new ErroStripe(`stripe_sem_resposta: ${e instanceof Error ? e.message : String(e)}`.slice(0, 200), null, null);
  }
  const j = await res.json().catch(() => ({}));
  if (!res.ok) {
    throw new ErroStripe(`stripe_${res.status}: ${String(j?.error?.message ?? '').slice(0, 200)}`, res.status, j?.error?.code ?? null);
  }
  return j;
}

const pid = (piId: string) => encodeURIComponent(piId);

/** O que a reserva vale e até quando dura (a Stripe diz a hora-limite em capture_before). */
// deno-lint-ignore no-explicit-any
export function dadosDaReserva(pi: any): { cents: number; expiraEm: string | null } {
  const cents = Math.max(0, Number(pi?.amount_capturable ?? 0));
  const antes = Number(pi?.latest_charge?.payment_method_details?.card?.capture_before ?? 0);
  return { cents, expiraEm: antes > 0 ? new Date(antes * 1000).toISOString() : null };
}

// deno-lint-ignore no-explicit-any
export async function lerPagamento(key: string, piId: string): Promise<any> {
  return await stripeChamar(key, 'GET', `/v1/payment_intents/${pid(piId)}?expand[]=latest_charge`);
}

export interface ResultadoLibertar {
  /** libertada agora · já estava libertada · já tinha sido cobrada (não se liberta) · não era reserva */
  acao: 'libertada' | 'ja_libertada' | 'ja_cobrada' | 'nao_reservada';
  piStatus: string;
  /** libertada: o valor que estava reservado; ja_cobrada: o que a Stripe recebeu */
  cents: number;
}

/** Liberta a reserva na Stripe (cancela o PaymentIntent por cobrar). Custa zero. Pode repetir-se. */
export async function libertarReservaNaStripe(key: string, piId: string): Promise<ResultadoLibertar> {
  const pi = await stripeChamar(key, 'GET', `/v1/payment_intents/${pid(piId)}`);
  const st = String(pi.status ?? '');
  if (st === 'canceled') return { acao: 'ja_libertada', piStatus: st, cents: 0 };
  if (st === 'succeeded') return { acao: 'ja_cobrada', piStatus: st, cents: Math.max(0, Number(pi.amount_received ?? 0)) };
  if (st !== 'requires_capture') return { acao: 'nao_reservada', piStatus: st, cents: 0 };
  const reservado = Math.max(0, Number(pi.amount_capturable ?? 0));
  try {
    const c = await stripeChamar(key, 'POST', `/v1/payment_intents/${pid(piId)}/cancel`,
      { cancellation_reason: 'requested_by_customer' }, `libertar-reserva-${piId}`);
    if (String(c.status) === 'canceled') return { acao: 'libertada', piStatus: 'canceled', cents: reservado };
    throw new ErroStripe(`cancelar devolveu ${c.status}`, 409, null);
  } catch (e) {
    // Entre ler e cancelar, a cobrança pode ter entrado (ou outro processo libertou): pergunta-se de novo.
    const depois = await stripeChamar(key, 'GET', `/v1/payment_intents/${pid(piId)}`).catch(() => null);
    if (depois && String(depois.status) === 'canceled') return { acao: 'ja_libertada', piStatus: 'canceled', cents: 0 };
    if (depois && String(depois.status) === 'succeeded') {
      return { acao: 'ja_cobrada', piStatus: 'succeeded', cents: Math.max(0, Number(depois.amount_received ?? 0)) };
    }
    throw e;
  }
}

export interface ResultadoCapturar {
  /** cobrada agora · já estava cobrada · a reserva caiu (cancelada/caducada) · não era reserva */
  acao: 'capturada' | 'ja_capturada' | 'perdida' | 'nao_reservada';
  piStatus: string;
  recebidoCents: number;
}

/**
 * Cobra o valor reservado. Sem `centsACobrar` cobra tudo; com um valor MENOR cobra só esse e a Stripe
 * liberta o resto. Nunca cobra acima do reservado (acima disso é o fluxo de extra que já existe).
 */
export async function capturarReservaNaStripe(key: string, piId: string, centsACobrar?: number | null): Promise<ResultadoCapturar> {
  const pi = await stripeChamar(key, 'GET', `/v1/payment_intents/${pid(piId)}`);
  const st = String(pi.status ?? '');
  if (st === 'succeeded') return { acao: 'ja_capturada', piStatus: st, recebidoCents: Math.max(0, Number(pi.amount_received ?? 0)) };
  if (st === 'canceled') return { acao: 'perdida', piStatus: st, recebidoCents: 0 };
  if (st !== 'requires_capture') return { acao: 'nao_reservada', piStatus: st, recebidoCents: 0 };
  const reservado = Math.max(0, Number(pi.amount_capturable ?? 0));
  const pedido = Math.round(Number(centsACobrar ?? 0));
  const parcial = Number.isFinite(pedido) && pedido > 0 && pedido < reservado;
  const campos: Record<string, string> = parcial ? { amount_to_capture: String(pedido) } : {};
  try {
    const c = await stripeChamar(key, 'POST', `/v1/payment_intents/${pid(piId)}/capture`, campos,
      `capturar-reserva-${piId}-${parcial ? pedido : 'tudo'}`);
    if (String(c.status) === 'succeeded') {
      return { acao: 'capturada', piStatus: 'succeeded', recebidoCents: Math.max(0, Number(c.amount_received ?? 0)) };
    }
    throw new ErroStripe(`capturar devolveu ${c.status}`, 409, null);
  } catch (e) {
    const depois = await stripeChamar(key, 'GET', `/v1/payment_intents/${pid(piId)}`).catch(() => null);
    if (depois && String(depois.status) === 'succeeded') {
      return { acao: 'ja_capturada', piStatus: 'succeeded', recebidoCents: Math.max(0, Number(depois.amount_received ?? 0)) };
    }
    if (depois && String(depois.status) === 'canceled') return { acao: 'perdida', piStatus: 'canceled', recebidoCents: 0 };
    throw e;
  }
}

// ───────────────────────────── pedido (banco + Stripe) ─────────────────────────────

/**
 * O estafeta é que compra (loja não-parceira) e o talão ainda não fechou: a cobrança espera pelo valor
 * certo. Entregue sem talão deixa de esperar (rede de segurança: ninguém fica por cobrar).
 * Igual a public._reserva_espera_talao no banco.
 */
export function esperaPeloTalao(
  o: { status?: unknown; is_partner_store?: unknown; service_type?: unknown; is_purchase_finalized?: unknown },
  cobraNoTalao: boolean,
): boolean {
  return cobraNoTalao && o.is_partner_store !== true && ['restaurant', 'storeShopping'].includes(String(o.service_type ?? '')) &&
    o.is_purchase_finalized !== true && String(o.status ?? '') !== 'delivered';
}

/** O pedido já avançou o bastante para se cobrar? (igual ao gatilho trg_zz_reserva_cartao_avanca) */
export function pedidoAvancouParaCobrar(
  o: { status?: unknown; is_partner_store?: unknown; service_type?: unknown; is_purchase_finalized?: unknown },
  cobraNoTalao = false,
): boolean {
  if (esperaPeloTalao(o, cobraNoTalao)) return false;
  const st = String(o.status ?? '');
  if (['driverAccepted', 'pickedUp', 'onTheWay', 'readyForPickup', 'delivered'].includes(st)) return true;
  // restaurante parceiro: aceitou e começou a preparar (a partir daqui pode editar o pedido, e isso mexe em dinheiro)
  return st === 'preparing' && o.is_partner_store === true && ['restaurant', 'takeaway'].includes(String(o.service_type ?? ''));
}

export function pedidoMorreu(o: { status?: unknown }): boolean {
  return ['cancelled', 'rejected'].includes(String(o.status ?? ''));
}

/**
 * Este pedido tem uma reserva por tratar (nem cobrada nem libertada)? Vale o estado 'authorized' OU as
 * colunas da reserva: outra função pode ter mudado o payment_status do pedido (ex.: um cancelamento
 * antigo grava 'cancelled_no_charge') antes de a reserva ser libertada — e a reserva tem de se libertar.
 */
export function temReservaPorTratar(o: {
  payment_status?: unknown; payment_intent_id?: unknown; reserva_cents?: unknown;
  reserva_capturada_em?: unknown; reserva_libertada_em?: unknown;
}): boolean {
  if (!o.payment_intent_id) return false;
  if (String(o.payment_status ?? '') === PAGAMENTO_RESERVADO) return true;
  return Number(o.reserva_cents ?? 0) > 0 && !o.reserva_capturada_em && !o.reserva_libertada_em;
}

/** Filtro PostgREST equivalente a temReservaPorTratar (para a ronda). */
export const FILTRO_RESERVA_POR_TRATAR =
  `payment_status.eq.${PAGAMENTO_RESERVADO},and(reserva_cents.gt.0,reserva_capturada_em.is.null,reserva_libertada_em.is.null)`;

const COLUNAS_PEDIDO =
  'id, user_id, status, payment_status, payment_method, payment_intent_id, wallet_applied_cents, is_partner_store, service_type, cancellation_initiator, assigned_driver_id, restaurant_id, reserva_cents, reserva_expira_em, reserva_capturada_em, reserva_libertada_em, reserva_tentativas, reserva_alertada_em, reserva_a_cobrar_cents, is_purchase_finalized, stripe_account, created_at';

// deno-lint-ignore no-explicit-any
export async function lerPedidoDaReserva(admin: Cliente, orderId: string): Promise<any | null> {
  const { data, error } = await admin.from('orders').select(COLUNAS_PEDIDO).eq('id', orderId).maybeSingle();
  if (error) throw new Error(`pedido_nao_lido: ${error.message}`);
  return data ?? null;
}

/**
 * finalize-order-from-intent: o pedido acabou de nascer (create_order marca-o 'paid') mas o cartão só
 * tem o valor reservado → passa a 'authorized', guarda quanto e até quando, e a gorjeta do carrinho que
 * ia no mesmo pagamento volta a 'pending' (ainda não foi cobrada). Devolve true se marcou.
 */
// deno-lint-ignore no-explicit-any
export async function registarReservaDoPedido(admin: Cliente, orderId: string, pi: any): Promise<boolean> {
  const piId = String(pi?.id ?? '');
  if (!orderId || !piId || String(pi?.status) !== 'requires_capture') return false;
  const { cents, expiraEm } = dadosDaReserva(pi);
  const { data, error } = await admin.from('orders')
    .update({ payment_status: PAGAMENTO_RESERVADO, reserva_cents: cents, reserva_expira_em: expiraEm })
    .eq('id', orderId).eq('payment_intent_id', piId).in('payment_status', ['paid', PAGAMENTO_RESERVADO])
    .select('id');
  if (error) throw new Error(`reserva_nao_gravada: ${error.message}`);
  if (!data || data.length === 0) return false;
  const { error: tErr } = await admin.from('tips')
    .update({ status: 'pending', paid_at: null })
    .eq('order_id', orderId).eq('cobrada_junto', true).eq('stripe_payment_intent_id', piId).eq('status', 'succeeded');
  if (tErr) console.error('[reserva_cartao] gorjeta do carrinho não ficou pendente:', tErr.message, orderId);
  return true;
}

export interface LibertacaoDoPedido {
  acao: 'libertada' | 'ja_libertada' | 'ja_cobrada' | 'nao_reservada' | 'sem_pagamento' | 'pedido_nao_encontrado';
  /** valor que estava reservado e deixou de estar */
  reservadoCents: number;
  piStatus: string | null;
}

/**
 * Liberta a reserva de um pedido que morreu (cancelado/rejeitado) ou está a ser cancelado. Chamar ANTES
 * de ler o que foi pago: se a cobrança entrou entretanto ('ja_cobrada'), o pedido passa a 'paid' e quem
 * chamou segue o reembolso normal. Pode chamar-se várias vezes (cada passo confirma o estado antes).
 */
export async function libertarReservaDoPedido(admin: Cliente, key: string, orderId: string): Promise<LibertacaoDoPedido> {
  const o = await lerPedidoDaReserva(admin, orderId);
  if (!o) return { acao: 'pedido_nao_encontrado', reservadoCents: 0, piStatus: null };
  if (!o.payment_intent_id) return { acao: 'sem_pagamento', reservadoCents: 0, piStatus: null };
  if (!temReservaPorTratar(o)) return { acao: 'nao_reservada', reservadoCents: 0, piStatus: null };
  const piId = String(o.payment_intent_id);
  const r = await libertarReservaNaStripe(key, piId);
  if (r.acao === 'ja_cobrada') {
    await marcarCobrado(admin, orderId, piId, r.cents);
    return { acao: 'ja_cobrada', reservadoCents: 0, piStatus: r.piStatus };
  }
  if (r.acao === 'nao_reservada') return { acao: 'nao_reservada', reservadoCents: 0, piStatus: r.piStatus };
  const agora = new Date().toISOString();
  const { error } = await admin.from('orders')
    .update({ reserva_libertada_em: agora, reserva_erro: null })
    .eq('id', orderId).is('reserva_libertada_em', null);
  if (error) console.error('[reserva_cartao] pedido não ficou marcado como libertado:', error.message, orderId);
  const { error: e2 } = await admin.from('orders')
    .update({ payment_status: 'cancelled_no_charge' })
    .eq('id', orderId).eq('payment_status', PAGAMENTO_RESERVADO);
  if (e2) console.error('[reserva_cartao] payment_status não passou a cancelled_no_charge:', e2.message, orderId);
  const { error: tErr } = await admin.from('tips')
    .update({ status: 'cancelled', failure_reason: 'reserva do cartão libertada antes de cobrar' })
    .eq('order_id', orderId).eq('cobrada_junto', true).eq('stripe_payment_intent_id', piId)
    .in('status', ['pending', 'requires_action']);
  if (tErr) console.error('[reserva_cartao] gorjeta do carrinho não ficou cancelada:', tErr.message, orderId);
  const reservado = r.acao === 'libertada' ? r.cents : Math.max(0, Number(o.reserva_cents ?? 0));
  return { acao: r.acao, reservadoCents: reservado, piStatus: r.piStatus };
}

/**
 * A Stripe cobrou: o pedido fica 'paid', grava-se o valor cobrado e a gorjeta do carrinho fica paga.
 * Pode repetir-se (o webhook pode chamá-la como rede de segurança quando chega o payment_intent.succeeded).
 */
export async function marcarCobrado(admin: Cliente, orderId: string, piId: string, recebidoCents: number): Promise<void> {
  const { error } = await admin.from('orders')
    .update({ payment_status: 'paid', reserva_capturada_em: new Date().toISOString(), reserva_erro: null })
    .eq('id', orderId).in('payment_status', [PAGAMENTO_RESERVADO, 'paid']).is('reserva_capturada_em', null);
  if (error) throw new Error(`pedido_nao_marcado_pago: ${error.message}`);
  if (recebidoCents > 0) {
    const { error: cErr } = await admin.rpc('registar_cobranca_stripe', {
      p_order_id: orderId, p_payment_intent_id: piId, p_cents: recebidoCents,
    });
    if (cErr) console.error('[reserva_cartao] cobrança não gravada (a conferência grava depois):', cErr.message, orderId);
  }
  const { error: tErr } = await admin.from('tips')
    .update({ status: 'succeeded', paid_at: new Date().toISOString(), failure_reason: null })
    .eq('order_id', orderId).eq('cobrada_junto', true).eq('stripe_payment_intent_id', piId)
    .in('status', ['pending', 'requires_action']);
  if (tErr) console.error('[reserva_cartao] gorjeta do carrinho não ficou paga:', tErr.message, orderId);
}

export interface CapturaDoPedido {
  acao:
    | 'capturada' | 'ja_capturada'          // dinheiro cobrado, pedido 'paid'
    | 'libertada'                            // o pedido já tinha morrido: libertou-se em vez de cobrar
    | 'nao_reservada' | 'pedido_nao_encontrado'
    | 'falhou_tentar_de_novo'                // erro passageiro: fica 'authorized', a ronda volta a tentar
    | 'falhou_definitivo';                   // a reserva caiu: não há dinheiro; o pedido NÃO pode seguir
  recebidoCents: number;
  tentativas: number;
  erro: string | null;
  // deno-lint-ignore no-explicit-any
  pedido: any | null;
}

/**
 * Cobra a reserva de um pedido que avançou. Não decide o que fazer ao pedido quando falha de vez:
 * devolve 'falhou_definitivo' e quem chama (capturar-reserva-pedido) cancela, avisa e alerta.
 */
export async function capturarReservaDoPedido(admin: Cliente, key: string, orderId: string): Promise<CapturaDoPedido> {
  const o = await lerPedidoDaReserva(admin, orderId);
  const base = { recebidoCents: 0, tentativas: Number(o?.reserva_tentativas ?? 0), erro: null as string | null, pedido: o };
  if (!o) return { ...base, acao: 'pedido_nao_encontrado' };
  if (!temReservaPorTratar(o)) return { ...base, acao: 'nao_reservada' };
  if (pedidoMorreu(o)) {
    const l = await libertarReservaDoPedido(admin, key, orderId);
    return { ...base, acao: l.acao === 'ja_cobrada' ? 'ja_capturada' : 'libertada' };
  }
  const piId = String(o.payment_intent_id);
  let erro: string;
  let definitivo: boolean;
  let reservaCaiu = false;
  try {
    // depois do talão: só o valor certo (a Stripe solta o resto); sem talão: tudo o que está reservado
    const r = await capturarReservaNaStripe(key, piId, o.reserva_a_cobrar_cents);
    if (r.acao === 'capturada' || r.acao === 'ja_capturada') {
      await marcarCobrado(admin, orderId, piId, r.recebidoCents);
      return { ...base, acao: r.acao, recebidoCents: r.recebidoCents };
    }
    erro = r.acao === 'perdida' ? 'a reserva no cartão caiu antes de ser cobrada (cancelada ou caducada)' : `pagamento em estado ${r.piStatus}`;
    definitivo = r.acao === 'perdida';
    reservaCaiu = r.acao === 'perdida';
  } catch (e) {
    erro = e instanceof Error ? e.message : String(e);
    definitivo = e instanceof ErroStripe ? !e.transitorio : false;
  }
  const tentativas = base.tentativas + 1;
  const { error: uErr } = await admin.from('orders')
    .update({ reserva_tentativas: tentativas, reserva_erro: erro.slice(0, 300) }).eq('id', orderId);
  if (uErr) console.error('[reserva_cartao] falha da cobrança não gravada:', uErr.message, orderId);
  if (definitivo) {
    const { error: fErr } = await admin.from('orders').update({ payment_status: 'failed' })
      .eq('id', orderId).eq('payment_status', PAGAMENTO_RESERVADO);
    if (fErr) console.error('[reserva_cartao] payment_status não passou a failed:', fErr.message, orderId);
    if (reservaCaiu) {
      // já não há reserva nenhuma na Stripe: deixa de estar "por tratar" (a ronda não volta a pegar nela)
      await admin.from('orders').update({ reserva_libertada_em: new Date().toISOString() })
        .eq('id', orderId).is('reserva_libertada_em', null);
    }
  }
  return { ...base, acao: definitivo ? 'falhou_definitivo' : 'falhou_tentar_de_novo', tentativas, erro };
}

/**
 * O cliente cancela DEPOIS de o estafeta aceitar e há taxa de cancelamento: a reserva cobra-se antes,
 * para o reembolso menos a taxa seguir como sempre (o estafeta recebe a parte dele). Sem isto, libertar
 * a reserva deixava a taxa por cobrar. true = cobrado; lança se a Stripe não respondeu (quem chama pára
 * antes de cancelar e o cliente tenta outra vez).
 */
export async function cobrarReservaAntesDeCancelar(admin: Cliente, key: string, orderId: string): Promise<boolean> {
  const r = await capturarReservaDoPedido(admin, key, orderId);
  if (r.acao === 'capturada' || r.acao === 'ja_capturada') return true;
  if (r.acao === 'falhou_tentar_de_novo') throw new Error(r.erro ?? 'cobranca_falhou');
  return false; // não havia reserva viva: segue como até aqui
}

/** Ronda: a reserva está quase a caducar e o pedido ainda vive → cobra-se já (como antes desta missão). */
export function reservaQuaseACaducar(o: { reserva_expira_em?: unknown; created_at?: unknown }, config: ConfigReserva, agora = new Date()): boolean {
  const margem = config.margemHorasExpira * 3_600_000;
  const expira = o.reserva_expira_em ? Date.parse(String(o.reserva_expira_em)) : NaN;
  if (Number.isFinite(expira)) return expira - agora.getTime() <= margem;
  // sem hora-limite gravada: conta-se pelo dia em que nasceu (a rede mais curta dá 4 dias e 18 horas)
  const nasceu = o.created_at ? Date.parse(String(o.created_at)) : NaN;
  if (!Number.isFinite(nasceu)) return false;
  return agora.getTime() - nasceu >= 4 * 86_400_000 + 18 * 3_600_000 - margem;
}
