// deno test supabase/functions/charge-tip/servicos_test.ts
import { ehServico, lerServico, metodoDoServico } from './servicos.ts';

function igual(a: unknown, b: unknown, m = '') {
  if (JSON.stringify(a) !== JSON.stringify(b)) throw new Error(`${m}: ${JSON.stringify(a)} != ${JSON.stringify(b)}`);
}

// Base de brincar: from(tabela).select(colunas).eq('id', x).maybeSingle()
function base(tabelas: Record<string, Record<string, Record<string, unknown>>>, erro?: string) {
  return { from: (t: string) => ({ select: () => ({ eq: (_c: string, id: string) => ({
    maybeSingle: () => Promise.resolve(erro ? { data: null, error: { message: erro } } : { data: tabelas[t]?.[id] ?? null, error: null }),
  }) }) }) };
}

Deno.test('só as três categorias são serviço', () => {
  for (const c of ['lavagem', 'limpeza', 'casa']) igual(ehServico(c), true, c);
  for (const c of ['order', 'tvde', 'toString', '', null, 3]) igual(ehServico(c), false, String(c));
});

Deno.test('o cliente escolhe o meio; sem escolha vale o do serviço', () => {
  igual(metodoDoServico('mbway', 'cash'), 'mbway');
  igual(metodoDoServico('card', 'mbway'), 'card');
  igual(metodoDoServico(undefined, 'mbway'), 'mbway');
  igual(metodoDoServico('cash', 'cash'), 'cash', 'dinheiro segue e é recusado à frente');
});

Deno.test('lê cada categoria com o utilizador do profissional e só acabada', async () => {
  const s = { client_user_id: 'c', payment_method: 'cash', stripe_payment_intent_id: null, stripe_account: 'pessoal' };
  const b = base({
    carwash_bookings: { a: { ...s, status: 'delivered', washer_id: 'p' }, b: { ...s, status: 'in_progress', washer_id: 'p' } },
    cleaning_bookings: { a: { ...s, status: 'completed', cleaner_id: 'p' } },
    casa_pedidos: { a: { ...s, estado: 'confirmado', profissional_id: 'p' }, b: { ...s, estado: 'cancelado', profissional_id: null } },
    washers: { p: { user_id: 'u1' } }, cleaners: { p: { user_id: 'u2' } }, casa_profissionais: { p: { user_id: 'u3' } },
  });
  const l = async (c: 'lavagem' | 'limpeza' | 'casa', id: string) => { const r = await lerServico(b, c, id); return r && [r.prestador, r.acabado]; };
  igual(await l('lavagem', 'a'), ['u1', true]);
  igual(await l('lavagem', 'b'), ['u1', false]);
  igual(await l('limpeza', 'a'), ['u2', true]);
  igual(await l('casa', 'a'), ['u3', true]);
  igual(await l('casa', 'b'), [null, false]);
  igual(await l('casa', 'x'), null);
});

Deno.test('erro de leitura não passa por "não existe"', async () => {
  let deu = '';
  try { await lerServico(base({}, 'timeout'), 'casa', 'a'); } catch (e) { deu = String(e); }
  igual(deu.includes('timeout'), true);
});
