// cleaning-tempo-extra/regras.ts — parte pura (sem rede) da cobrança do «Precisa de mais tempo?».
// Missão limpeza-extras-2026-11-30 (PROPOSTA). Testes: regras_test.ts (deno test).

// 01/12/2026 (PROPOSTA-6): 'autenticar' (3D Secure no cartão guardado) e 'devolver' (devolução do admin).
export type Acao = 'cobrar' | 'confirmar' | 'autenticar' | 'devolver';
export type Saida = 'succeeded' | 'processing' | 'failed' | 'requires_action';

const ACOES: readonly string[] = ['cobrar', 'confirmar', 'autenticar', 'devolver'];

/** Lê e valida o corpo do pedido da app. */
export function lerPedido(body: unknown): { acao: Acao; pedidoId: string; telefone: string | null } | null {
  // deno-lint-ignore no-explicit-any
  const b = (body ?? {}) as any;
  const acao = b.action;
  const id = typeof b.pedido_id === 'string' ? b.pedido_id : '';
  if (!ACOES.includes(acao)) return null;
  if (!/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(id)) return null;
  const tel = typeof b.phone === 'string' && b.phone.trim() ? b.phone.trim() : null;
  return { acao, pedidoId: id.toLowerCase(), telefone: tel };
}

/** Chave da Stripe: uma por pedido (o banco já a devolve; aqui só se confere a forma). */
export function chaveValida(chave: unknown): chave is string {
  return typeof chave === 'string' && /^cleaning-tempo-extra-[0-9a-f-]{36}$/.test(chave);
}

/** Estado de um PaymentIntent → o que o banco entende. */
export function saidaDoPi(status: string | null | undefined): Saida {
  switch (status) {
    case 'succeeded': return 'succeeded';
    case 'requires_action':
    case 'requires_confirmation': return 'requires_action';
    case 'requires_payment_method':
    case 'canceled': return 'failed';
    default: return 'processing';
  }
}

/** Chave da devolução: uma por pedido (cleaning-tempo-extra-refund-<id>). */
export function chaveDevolucaoValida(chave: unknown): chave is string {
  return typeof chave === 'string' && /^cleaning-tempo-extra-refund-[0-9a-f-]{36}$/.test(chave);
}

/**
 * Ao reler o PaymentIntent de um cartão que pediu autenticação: enquanto o cliente não confirma no
 * telemóvel, o PI fica em 'requires_payment_method' (a tentativa off_session falhou por SCA). Isso
 * NÃO é recusa — continua à espera da confirmação até ao prazo (o cron fecha-o depois).
 */
export function saidaComAutenticacao(status: string | null | undefined, requerAutenticacao: boolean): Saida {
  const s = saidaDoPi(status);
  if (requerAutenticacao && s === 'failed' && status === 'requires_payment_method') return 'requires_action';
  return s;
}

/** Telefone para o MB Way em E.164 (+351 por omissão). */
export function telefoneE164(raw: string): string | null {
  const d = raw.replace(/[^\d+]/g, '');
  if (/^\+\d{9,15}$/.test(d)) return d;
  if (/^00\d{9,15}$/.test(d)) return '+' + d.slice(2);
  if (/^9\d{8}$/.test(d)) return '+351' + d;
  return null;
}

/** "Bora · Limpeza · Tempo extra +1 h". */
export function descricao(horas: number): string {
  return `Bora · Limpeza · Tempo extra +${horas} h`;
}
