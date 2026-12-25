// Gorjeta na Lavagem, na Limpeza e na Casa (25/12/2026). O alvo é SEMPRE lido no servidor.
// CATEGORIA NOVA = mais uma linha em SERVICOS (e no CHECK de tips.target).

export type CategoriaServico = 'lavagem' | 'limpeza' | 'casa';

interface Origem { tabela: string; estado: string; pro: string; tabelaPro: string; acabados: string[] }

const SERVICOS: Record<CategoriaServico, Origem> = {
  lavagem: { tabela: 'carwash_bookings', estado: 'status', pro: 'washer_id', tabelaPro: 'washers', acabados: ['delivered', 'completed'] },
  limpeza: { tabela: 'cleaning_bookings', estado: 'status', pro: 'cleaner_id', tabelaPro: 'cleaners', acabados: ['done', 'completed'] },
  casa: { tabela: 'casa_pedidos', estado: 'estado', pro: 'profissional_id', tabelaPro: 'casa_profissionais', acabados: ['concluido', 'confirmado'] },
};

export function ehServico(t: unknown): t is CategoriaServico {
  return typeof t === 'string' && Object.hasOwn(SERVICOS, t);
}

/** O meio que o cliente escolheu; sem escolha, o mesmo do serviço. Em dinheiro dá 'cash' (recusado). */
export function metodoDoServico(pedido: unknown, doServico: string): string {
  return pedido === 'card' || pedido === 'mbway' ? pedido : doServico;
}

export interface ServicoLido {
  cliente: string; prestador: string | null; acabado: boolean; metodo: string; pi: string | null; conta: string | null;
}

// deno-lint-ignore no-explicit-any
export async function lerServico(admin: any, categoria: CategoriaServico, id: string): Promise<ServicoLido | null> {
  const o = SERVICOS[categoria];
  const { data: s, error } = await admin.from(o.tabela)
    .select(`client_user_id, ${o.estado}, ${o.pro}, payment_method, stripe_payment_intent_id, stripe_account`)
    .eq('id', id).maybeSingle();
  if (error) throw new Error(`servico_read_failed: ${error.message}`);
  if (!s) return null;
  let prestador: string | null = null;
  if (s[o.pro]) {
    const { data: p, error: pe } = await admin.from(o.tabelaPro).select('user_id').eq('id', s[o.pro]).maybeSingle();
    if (pe) throw new Error(`prestador_read_failed: ${pe.message}`);
    prestador = p?.user_id ?? null;
  }
  return {
    cliente: s.client_user_id, prestador, acabado: o.acabados.includes(String(s[o.estado])),
    metodo: String(s.payment_method ?? ''), pi: s.stripe_payment_intent_id ?? null, conta: s.stripe_account ?? null,
  };
}

/**
 * Antes de cobrar de novo: a tentativa anterior deste serviço está mesmo morta?
 * CANCELA-SE PRIMEIRO na Stripe e só depois se liberta a linha; ao contrário,
 * uma aprovação tardia no telemóvel cobrava duas vezes.
 * 'livre' = pode cobrar; 'already_tipped' = afinal foi paga; 'tip_in_progress' = ainda se decide.
 */
export async function libertarTentativaAnterior(
  // deno-lint-ignore no-explicit-any
  admin: any, categoria: CategoriaServico, id: string, cliente: string,
  // deno-lint-ignore no-explicit-any
  stripeDe: (tip: any) => any, gravar: (tipId: string, pi: any) => Promise<string>,
): Promise<'livre' | 'already_tipped' | 'tip_in_progress'> {
  const { data: tip, error } = await admin.from('tips')
    .select('id, status, stripe_payment_intent_id, stripe_account, created_at, method')
    .eq('target', categoria).eq('servico_id', id).eq('client_user_id', cliente)
    .not('status', 'in', '(failed,cancelled)').maybeSingle();
  if (error) throw new Error(`tip_read_failed: ${error.message}`);
  if (!tip) return 'livre';
  if (tip.status !== 'pending' && tip.status !== 'requires_action') return 'already_tipped';
  if (!tip.stripe_payment_intent_id) {
    // Outra chamada está a criar o pagamento agora; passada uma hora já não há aprovação possível.
    if (Date.now() - new Date(tip.created_at).getTime() < 3600_000) return 'tip_in_progress';
  } else {
    const stripe = stripeDe(tip);
    let pi = await stripe.paymentIntents.retrieve(tip.stripe_payment_intent_id);
    if (pi.status !== 'canceled' && pi.status !== 'succeeded') {
      try {
        pi = await stripe.paymentIntents.cancel(tip.stripe_payment_intent_id);
      } catch (_) { // já não se deixa cancelar: ou acabou de ser paga ou está a ser processada
        pi = await stripe.paymentIntents.retrieve(tip.stripe_payment_intent_id);
      }
    }
    if (pi.status === 'succeeded') {
      await gravar(tip.id, pi);
      return 'already_tipped';
    }
    if (pi.status !== 'canceled') return 'tip_in_progress';
  }
  const { data: libertada, error: ue } = await admin.from('tips')
    .update({ status: 'failed', failure_reason: 'tentativa não concluída pelo cliente' })
    .eq('id', tip.id).in('status', ['pending', 'requires_action', 'failed']).select('id');
  if (ue) throw new Error(`tip_release_failed: ${ue.message}`);
  return libertada?.length ? 'livre' : 'already_tipped';
}
