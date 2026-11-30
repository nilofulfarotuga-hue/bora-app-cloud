// Missão cancelar-escolha-reserva-2026-11-30 (B1 b), ordem do Danilo de 30/11/2026 05:09.
// Num cancelamento pedido ao suporte, o cliente escolhe SEMPRE para onde vai o dinheiro. O robô manda a
// escolha no campo refund_destination da proposta ('carteira' = saldo Bora, 'meio' = cartão ou MB Way).
// Enquanto alguma versão do playbook ainda só escrever a escolha no motivo ("DINHEIRO PARA: SALDO BORA" /
// "DINHEIRO PARA: CARTAO", skill CANCEL_PRE_PURCHASE v2), lê-se de lá. Sem escolha nenhuma fica vazio e o
// painel decide (por defeito, o meio original — regra de 10/10/2026).

export type DestinoReembolso = 'carteira' | 'meio';

const PARA_CARTEIRA = new Set(['carteira', 'saldo', 'saldo bora', 'saldo_bora', 'wallet', 'carteira bora']);
const PARA_MEIO = new Set(['meio', 'cartao', 'cartão', 'card', 'mbway', 'mb way', 'stripe', 'meio original', 'conta']);

function semAcentos(s: string): string {
  return s.normalize('NFD').replace(/[̀-ͯ]/g, '');
}

/** Um valor solto ('SALDO BORA', 'cartão', 'wallet'…) → 'carteira' | 'meio' | null. */
export function lerDestino(valor: unknown): DestinoReembolso | null {
  if (typeof valor !== 'string') return null;
  const v = valor.trim().toLowerCase();
  if (v === '') return null;
  if (PARA_CARTEIRA.has(v) || PARA_CARTEIRA.has(semAcentos(v))) return 'carteira';
  if (PARA_MEIO.has(v) || PARA_MEIO.has(semAcentos(v))) return 'meio';
  return null;
}

/** "… DINHEIRO PARA: SALDO BORA …" no motivo → 'carteira'; "… DINHEIRO PARA: CARTAO" → 'meio'. */
export function destinoNoMotivo(motivo: unknown): DestinoReembolso | null {
  if (typeof motivo !== 'string') return null;
  const m = semAcentos(motivo).toUpperCase().match(/DINHEIRO\s+PARA\s*:\s*([A-Z ]+)/);
  if (!m) return null;
  const alvo = m[1].trim();
  if (alvo.startsWith('SALDO') || alvo.startsWith('CARTEIRA')) return 'carteira';
  if (alvo.startsWith('CARTAO') || alvo.startsWith('MB') || alvo.startsWith('MEIO')) return 'meio';
  return null;
}

/**
 * A proposta de cancelamento tal como fica gravada: com refund_destination preenchido quando o robô o
 * mandou (campo próprio) ou, à falta dele, quando o escreveu no motivo. Um valor estranho no campo
 * nunca passa para o painel: é trocado pelo que estiver no motivo, ou tirado.
 */
export function comDestinoDoReembolso(payload: Record<string, unknown>): Record<string, unknown> {
  const destino = lerDestino(payload.refund_destination) ?? destinoNoMotivo(payload.reason);
  const out: Record<string, unknown> = { ...payload };
  if (destino) out.refund_destination = destino;
  else delete out.refund_destination;
  return out;
}

export const ACOES_DE_CANCELAMENTO = new Set(['CANCEL_PRE_PURCHASE', 'CANCEL_DURING_PURCHASE']);
