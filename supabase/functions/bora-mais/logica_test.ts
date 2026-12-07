// deno test supabase/functions/bora-mais/logica_test.ts
// deno-lint-ignore-file no-explicit-any
import { assertEquals } from 'https://deno.land/std@0.224.0/assert/mod.ts';
import { dadosParaBase, decidirSessao, paramsCheckout, planoValido, reembolsadoDaFatura, urlComEstado } from './logica.ts';

Deno.test('sessão antiga paga (app perdeu o regresso): sincroniza, nunca anula', () => {
  assertEquals(
    decidirSessao({ status: 'complete', subscription: 'sub_9', metadata: { bora_mais_id: 'a1' } }, 'a1'),
    { acao: 'sincronizar', subId: 'sub_9' },
  );
  assertEquals(
    decidirSessao({ status: 'complete', subscription: { id: 'sub_9' }, metadata: { bora_mais_id: 'a1' } }, 'a1'),
    { acao: 'sincronizar', subId: 'sub_9' },
  );
});

Deno.test('sessão antiga aberta: expira antes de abrir outra; expirada: anula', () => {
  assertEquals(decidirSessao({ status: 'open', subscription: null, metadata: { bora_mais_id: 'a1' } }, 'a1'), {
    acao: 'expirar',
  });
  assertEquals(decidirSessao({ status: 'expired', subscription: null, metadata: { bora_mais_id: 'a1' } }, 'a1'), {
    acao: 'anular',
  });
});

Deno.test('sessão de outra assinatura ou completa sem subscrição: não mexe', () => {
  assertEquals(decidirSessao({ status: 'expired', metadata: { bora_mais_id: 'outra' } }, 'a1'), {
    acao: 'erro',
    motivo: 'sessao_nao_bate',
  });
  assertEquals(decidirSessao({ status: 'complete', subscription: null, metadata: { bora_mais_id: 'a1' } }, 'a1'), {
    acao: 'erro',
    motivo: 'sessao_sem_assinatura',
  });
});

Deno.test('plano só mensal ou anual', () => {
  assertEquals(planoValido('mensal'), 'mensal');
  assertEquals(planoValido('anual'), 'anual');
  assertEquals(planoValido('semanal'), null);
  assertEquals(planoValido(undefined), null);
});

Deno.test('checkout mensal 4,99 € com IVA incluído e sem mês grátis', () => {
  const p = paramsCheckout({
    plano: 'mensal', precoCents: 499, diasGratis: 0, customerId: 'cus_1', assinaturaId: 'a1',
    userId: 'u1', conta: 'empresa', urlRegresso: 'https://boraguarda.com/bora-mais', teste: false,
  }) as Record<string, any>;
  assertEquals(p.mode, 'subscription');
  assertEquals(p.customer, 'cus_1');
  assertEquals(p.line_items[0].price_data.unit_amount, 499);
  assertEquals(p.line_items[0].price_data.tax_behavior, 'inclusive');
  assertEquals(p.line_items[0].price_data.recurring.interval, 'month');
  assertEquals(p.subscription_data.trial_period_days, undefined);
  assertEquals(p.metadata.bora_mais_id, 'a1');
  assertEquals(p.metadata.user_id, undefined);
});

Deno.test('checkout anual 49,99 € com 30 dias grátis quando o servidor manda', () => {
  const p = paramsCheckout({
    plano: 'anual', precoCents: 4999, diasGratis: 30, customerId: null, assinaturaId: 'a2',
    userId: 'u2', conta: 'empresa', urlRegresso: 'https://x.pt/b?y=1', teste: true,
  }) as Record<string, any>;
  assertEquals(p.line_items[0].price_data.recurring.interval, 'year');
  assertEquals(p.subscription_data.trial_period_days, 30);
  assertEquals(p.customer, undefined);
  assertEquals(p.success_url, 'https://x.pt/b?y=1&bora_mais=ok&session_id={CHECKOUT_SESSION_ID}');
});

Deno.test('url de regresso', () => {
  assertEquals(
    urlComEstado('https://a.pt/b', 'cancelado'),
    'https://a.pt/b?bora_mais=cancelado&session_id={CHECKOUT_SESSION_ID}',
  );
});

Deno.test('só faturas pagas e com valor entram', () => {
  const d = dadosParaBase(
    { id: 'sub_1', customer: 'cus_1', status: 'active', current_period_start: 1, current_period_end: 2, cancel_at_period_end: true },
    'empresa',
    [
      { id: 'in_0', status: 'paid', amount_paid: 0 },
      { id: 'in_1', status: 'paid', amount_paid: 499, status_transitions: { paid_at: 5 }, lines: { data: [{ period: { start: 1, end: 2 } }] } },
      { id: 'in_2', status: 'open', amount_paid: 0 },
    ],
    'cs_1',
  ) as Record<string, any>;
  assertEquals(d.cancel_at_period_end, true);
  assertEquals(d.faturas.length, 1);
  assertEquals(d.faturas[0], { id: 'in_1', valor_cents: 499, periodo_inicio: 1, periodo_fim: 2, pago_em: 5 });
  assertEquals(d.stripe_checkout_session_id, 'cs_1');
});

Deno.test('revisão 07/12: reembolso e disputa perdida abatem à fatura, nunca acima do pago', () => {
  const base = { id: 'in_1', status: 'paid', amount_paid: 499 };
  assertEquals(reembolsadoDaFatura(base), null); // cobrança não expandida: a base não mexe
  assertEquals(reembolsadoDaFatura({ ...base, charge: 'ch_1' }), null);
  assertEquals(reembolsadoDaFatura({ ...base, charge: { amount_refunded: 0, dispute: null } }), 0);
  assertEquals(reembolsadoDaFatura({ ...base, charge: { amount_refunded: 200 } }), 200);
  assertEquals(reembolsadoDaFatura({ ...base, charge: { amount_refunded: 0, dispute: { status: 'lost', amount: 499 } } }), 499);
  assertEquals(reembolsadoDaFatura({ ...base, charge: { amount_refunded: 0, dispute: { status: 'won', amount: 499 } } }), 0);
  assertEquals(reembolsadoDaFatura({ ...base, charge: { amount_refunded: 499, dispute: { status: 'lost', amount: 499 } } }), 499);
  const d = dadosParaBase({ id: 'sub_1', status: 'active' }, 'empresa', [
    { ...base, charge: { amount_refunded: 499 } },
    { id: 'in_2', status: 'paid', amount_paid: 499, charge: 'ch_2' },
  ]);
  const f = d.faturas as any[];
  assertEquals(f[0].reembolsado_cents, 499);
  assertEquals('reembolsado_cents' in f[1], false);
});
