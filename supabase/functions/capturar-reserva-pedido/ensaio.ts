// Prova "segura o valor, cobra só o talão" na Stripe da EMPRESA em MODO DE TESTE (31/12/2026).
// Usa as MESMAS funções do pedido real. Só aceita chave de teste; não toca em pedidos nem em dinheiro.
import { capturarReservaNaStripe, lerPagamento, libertarReservaNaStripe, stripeChamar } from '../_shared/reserva_cartao.ts';

const RESERVADO = 4344;

export async function ensaiarTalao(chave: string): Promise<Record<string, unknown> & { ok: boolean }> {
  if (!chave.startsWith('sk_test_') && !chave.startsWith('rk_test_')) return { ok: false, error: 'chave_de_teste_em_falta' };
  try {
    const cliente = await stripeChamar(chave, 'POST', '/v1/customers', { description: 'Bora: ensaio do talão (modo de teste)' });
    const reservar = async () => {
      const pi = await stripeChamar(chave, 'POST', '/v1/payment_intents', {
        amount: String(RESERVADO), currency: 'eur', customer: cliente.id, payment_method: 'pm_card_visa',
        'automatic_payment_methods[enabled]': 'true', 'automatic_payment_methods[allow_redirects]': 'never',
        'payment_method_options[card][capture_method]': 'manual', setup_future_usage: 'off_session', confirm: 'true',
        'metadata[ensaio]': 'talao',
      });
      return { id: String(pi.id), status: String(pi.status) };
    };
    const ler = async (id: string) => {
      const pi = await lerPagamento(chave, id);
      return { status: pi.status, recebido: pi.amount_received, devolvido: pi.latest_charge?.amount_refunded ?? null };
    };
    // 1) saiu mais barato: cobra 40,67 € dos 43,44 € e o resto solta-se
    const a = await reservar();
    const menos = await capturarReservaNaStripe(chave, a.id, 4067);
    const menosLido = await ler(a.id);
    // repetir não cobra outra vez
    const repetido = await capturarReservaNaStripe(chave, a.id, 4067);
    // 2) sem diferença ou mais caro: cobra tudo o que estava reservado, e a diferença à parte no mesmo cartão
    const b = await reservar();
    const tudo = await capturarReservaNaStripe(chave, b.id, RESERVADO);
    const piB = await lerPagamento(chave, b.id);
    const extra = await stripeChamar(chave, 'POST', '/v1/payment_intents', {
      amount: '250', currency: 'eur', customer: cliente.id, payment_method: String(piB.payment_method), confirm: 'true', off_session: 'true',
      'automatic_payment_methods[enabled]': 'true', 'automatic_payment_methods[allow_redirects]': 'never', 'metadata[ensaio]': 'talao_extra',
    });
    // 3) cancelado antes da compra: solta tudo
    const c = await reservar();
    const solto = await libertarReservaNaStripe(chave, c.id);
    const ok = a.status === 'requires_capture' && menos.acao === 'capturada' && menos.recebidoCents === 4067 &&
      repetido.acao === 'ja_capturada' && repetido.recebidoCents === 4067 && tudo.recebidoCents === RESERVADO &&
      extra.status === 'succeeded' && solto.acao === 'libertada';
    return { ok, menos, menosLido, repetido: repetido.acao, tudo, extra: { status: extra.status, cents: extra.amount_received }, solto };
  } catch (e) {
    return { ok: false, error: e instanceof Error ? e.message : String(e) };
  }
}
