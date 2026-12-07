// supabase/functions/bora-mais/logica.ts — contas puras da Edge Function bora-mais (nota-90 B32).
// Sem rede e sem Supabase: dá para testar à parte (logica_test.ts).

export type Plano = 'mensal' | 'anual';

export interface ParamsCheckout {
  plano: Plano;
  precoCents: number;
  diasGratis: number;
  customerId: string | null;
  assinaturaId: string;
  userId: string;
  conta: 'pessoal' | 'empresa';
  urlRegresso: string;
  teste: boolean;
}

/** O plano só pode ser 'mensal' ou 'anual'; tudo o resto é recusado. */
export function planoValido(v: unknown): Plano | null {
  return v === 'mensal' || v === 'anual' ? v : null;
}

/** Junta ?bora_mais=<estado> ao endereço de regresso (sem estragar os parâmetros que já tenha). */
export function urlComEstado(base: string, estado: 'ok' | 'cancelado'): string {
  const sep = base.includes('?') ? '&' : '?';
  return `${base}${sep}bora_mais=${estado}&session_id={CHECKOUT_SESSION_ID}`;
}

/**
 * Parâmetros da sessão de Checkout da Stripe em modo ASSINATURA.
 *   - preço com IVA incluído (tax_behavior 'inclusive'): o cliente paga exatamente o que viu;
 *   - recorrência mensal ou anual, cancelável a qualquer momento (cancel_at_period_end);
 *   - primeiro mês grátis só quando o servidor disse diasGratis > 0 (interruptor do admin);
 *   - metadados com a assinatura da base para a ronda e a confirmação acharem a linha certa.
 */
export function paramsCheckout(p: ParamsCheckout): Record<string, unknown> {
  const meta = {
    kind: 'bora_mais',
    bora_mais_id: p.assinaturaId,
    cliente_id: p.userId, // não 'user_id': o stripe-webhook não deve tratar isto como pedido
    bora_conta: p.conta,
    plano: p.plano,
    teste: p.teste ? '1' : '0',
    source: 'bora-mais',
  };
  const params: Record<string, unknown> = {
    mode: 'subscription',
    locale: 'pt',
    payment_method_types: ['card'],
    client_reference_id: p.assinaturaId,
    line_items: [{
      quantity: 1,
      price_data: {
        currency: 'eur',
        unit_amount: p.precoCents,
        tax_behavior: 'inclusive',
        recurring: { interval: p.plano === 'anual' ? 'year' : 'month' },
        product_data: {
          name: p.plano === 'anual' ? 'Bora+ (anual)' : 'Bora+ (mensal)',
          description:
            'Entrega grátis (taxa base até 4 km) em pedidos a partir de 15 € de restaurantes, mercados e lojas. IVA incluído. Cancela quando quiseres.',
        },
      },
    }],
    subscription_data: {
      metadata: meta,
      ...(p.diasGratis > 0 ? { trial_period_days: p.diasGratis } : {}),
    },
    metadata: meta,
    success_url: urlComEstado(p.urlRegresso, 'ok'),
    cancel_url: urlComEstado(p.urlRegresso, 'cancelado'),
  };
  if (p.customerId) params.customer = p.customerId;
  return params;
}

// deno-lint-ignore no-explicit-any
type Qualquer = any;

/**
 * Revisão 07/12: quanto da fatura voltou ao cliente — reembolsos na Stripe (charge.amount_refunded)
 * mais uma disputa PERDIDA (charge.dispute expandido, status 'lost'). Nunca acima do que foi pago.
 * Devolve null quando a cobrança não veio expandida (a base então não mexe no valor gravado).
 */
export function reembolsadoDaFatura(f: Qualquer): number | null {
  const ch = f?.charge;
  if (!ch || typeof ch !== 'object') return null;
  const pago = Number(f.amount_paid) || 0;
  const reembolso = Number(ch.amount_refunded) || 0;
  const disputa = ch.dispute && typeof ch.dispute === 'object' && ch.dispute.status === 'lost'
    ? Number(ch.dispute.amount) || 0
    : 0;
  return Math.max(0, Math.min(pago, reembolso + disputa));
}

/**
 * O que a base (bora_mais_sincronizar) precisa de saber da assinatura na Stripe.
 * Só entram as faturas PAGAS e com valor > 0 (a do mês grátis vem a 0 € e não é receita).
 */
export function dadosParaBase(
  sub: Qualquer,
  conta: string,
  faturas: Qualquer[],
  sessionId?: string | null,
): Record<string, unknown> {
  const pagas = (faturas ?? [])
    .filter((f) => f && f.status === 'paid' && Number(f.amount_paid) > 0)
    .map((f) => ({
      id: String(f.id),
      valor_cents: Number(f.amount_paid),
      periodo_inicio: f.lines?.data?.[0]?.period?.start ?? f.period_start ?? null,
      periodo_fim: f.lines?.data?.[0]?.period?.end ?? f.period_end ?? null,
      pago_em: f.status_transitions?.paid_at ?? null,
      ...(reembolsadoDaFatura(f) === null ? {} : { reembolsado_cents: reembolsadoDaFatura(f) }),
    }));
  return {
    stripe_account: conta,
    stripe_customer_id: typeof sub?.customer === 'string' ? sub.customer : sub?.customer?.id ?? null,
    stripe_subscription_id: sub?.id ?? null,
    stripe_checkout_session_id: sessionId ?? null,
    status: sub?.status ?? null,
    current_period_start: sub?.current_period_start ?? null,
    current_period_end: sub?.current_period_end ?? null,
    cancel_at_period_end: sub?.cancel_at_period_end === true,
    faturas: pagas,
  };
}

/** O que fazer com um 'por_pagar' que já tem sessão de pagamento na Stripe. */
export type DecisaoSessao =
  | { acao: 'sincronizar'; subId: string } // foi paga: a subscrição existe → copiar para a base
  | { acao: 'expirar' } // ainda aberta: fecha-se (checkout.sessions.expire) antes de abrir outra
  | { acao: 'anular' } // expirou sem ser paga: a linha passa a 'anulada'
  | { acao: 'erro'; motivo: 'sessao_nao_bate' | 'sessao_sem_assinatura' };

/**
 * Revisão 07/12 (assinatura órfã): a decisão sobre a sessão antiga, lida na Stripe.
 * Nunca anula uma linha cuja sessão foi paga ou ainda pode ser paga.
 */
export function decidirSessao(sessao: Qualquer, assinaturaId: string): DecisaoSessao {
  if (!sessao || sessao.metadata?.bora_mais_id !== assinaturaId) {
    return { acao: 'erro', motivo: 'sessao_nao_bate' };
  }
  const sub = typeof sessao.subscription === 'string' ? sessao.subscription : sessao.subscription?.id ?? null;
  if (sub) return { acao: 'sincronizar', subId: String(sub) };
  if (sessao.status === 'open') return { acao: 'expirar' };
  if (sessao.status === 'expired') return { acao: 'anular' };
  // 'complete' sem subscrição não devia acontecer em modo assinatura: não se mexe em nada.
  return { acao: 'erro', motivo: 'sessao_sem_assinatura' };
}
