// supabase/functions/capturar-reserva-pedido/index.ts — v1
// Missão cancelar-escolha-reserva-2026-11-30 (B2). Autorização do Danilo: 30/11/2026 05:09 e
// "eu autorizo" às 05:33 (reservar no cartão e cobrar depois, padrão Uber). verify_jwt = true.
//
// Só o servidor (gatilho trg_zz_reserva_cartao_avanca, a ronda do cron) ou um admin (botões do painel).
// Corpo: { acao: 'capturar' | 'libertar', order_id }  ou  { acao: 'varrer' }.
//
//   capturar → o pedido avançou (o estafeta aceitou, ou o restaurante parceiro aceitou): cobra o valor
//              que estava reservado. O pedido passa de 'authorized' a 'paid' e daí em diante é tudo
//              igual a um pedido cobrado à cabeça.
//   libertar → o pedido morreu antes de ser cobrado: cancela a reserva na Stripe. Custa zero, não há
//              reembolso nem taxa. Se foi o SISTEMA a cancelar, a parte paga com saldo volta ao saldo
//              (os cancelamentos do cliente e do admin já tratam do saldo eles próprios).
//   Loja onde o ESTAFETA compra (31/12/2026, ordem do Danilo): só se cobra depois do talão e só o valor
//   certo (orders.reserva_a_cobrar_cents, escrito por finalizar_talao_nao_parceiro).
//   ensaio   → prova na Stripe da empresa em MODO DE TESTE (ensaio.ts); não toca em pedidos nem dinheiro.
//   varrer   → ronda de 2 em 2 minutos: apanha o que o gatilho não conseguiu (rede, Stripe em baixo) e
//              cobra as reservas quase a caducar.
//
// Cobrança que falha de vez (a reserva caiu): o pedido NÃO segue — é cancelado pelo sistema, o cliente,
// o estafeta e a loja são avisados e o admin recebe alerta urgente (painel + Telegram). Falha passageira:
// fica reservado, a ronda repete, e à 3.ª falha o admin é avisado.
//
// Esta função não lê o interruptor cartao_reserva_ligado de propósito: uma reserva que já existe tem
// sempre de ser cobrada ou libertada, mesmo que o interruptor tenha sido desligado entretanto.
//
// A lógica toda está em ./logica.ts (sem nada de fora, provada em ./logica_test.ts com a Stripe simulada).

import { createClient } from 'https://esm.sh/@supabase/supabase-js@2';
import { corsHeaders } from '../_shared/cors.ts';
import { chamadaDeAdmin, chamadaDoServidor } from '../_shared/chaves.ts';
import { secretKey } from '../_shared/keys.ts';
import { chamarFuncao } from '../_shared/chamadas.ts';
import { chaveSecreta, contaGravada } from '../_shared/stripe_contas.ts';
import { ensaiarTalao } from './ensaio.ts';
import { capturar, type Deps, libertar, varrer } from './logica.ts';

const json = (b: unknown, s = 200) =>
  new Response(JSON.stringify(b), { status: s, headers: { ...corsHeaders, 'Content-Type': 'application/json' } });

Deno.serve(async (req: Request) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: corsHeaders });
  const servidor = await chamadaDoServidor(req);
  if (!servidor && !(await chamadaDeAdmin(req))) return json({ ok: false, error: 'forbidden' }, 403);

  let acao = ''; let orderId = '';
  try {
    const b = await req.json();
    acao = String(b?.acao ?? '');
    orderId = String(b?.order_id ?? '').trim();
  } catch (_) { return json({ ok: false, error: 'invalid_body' }, 400); }

  const admin = createClient(Deno.env.get('SUPABASE_URL') ?? '', secretKey() ?? '');
  const deps: Deps = {
    admin,
    // duas contas Stripe: a chave é a da conta onde o pedido foi pago (orders.stripe_account)
    chaveDoPedido: (o) => chaveSecreta(contaGravada(o.stripe_account)),
    chamarFuncao: (destino, corpo) => chamarFuncao(admin, 'capturar-reserva-pedido', destino, corpo),
  };
  try {
    if (acao === 'varrer') return json({ ok: true, ...(await varrer(deps)) });
    if (acao === 'ensaio') {
      const r = await ensaiarTalao((Deno.env.get('STRIPE_TEST_SECRET_KEY_EMPRESA') ?? '').trim());
      await admin.from('e2e_log').insert({
        fluxo: 'reserva_cartao', passo: 'ensaio_talao', estado: r.ok ? 'ok' : 'erro', detalhe: JSON.stringify(r).slice(0, 1000), device: 'edge',
      });
      return json(r);
    }
    if (!orderId) return json({ ok: false, error: 'order_id required' }, 400);
    if (acao === 'capturar') return json({ ok: true, ...(await capturar(deps, orderId, servidor ? 'gatilho' : 'admin')) });
    if (acao === 'libertar') return json({ ok: true, ...(await libertar(deps, orderId)) });
    return json({ ok: false, error: 'acao deve ser capturar, libertar ou varrer' }, 400);
  } catch (e) {
    const erro = e instanceof Error ? e.message : String(e);
    console.error('[capturar-reserva]', acao, orderId, erro);
    try {
      if (orderId) {
        await admin.from('e2e_log').insert({
          fluxo: 'reserva_cartao', passo: orderId, estado: 'erro', detalhe: JSON.stringify({ acao, erro }).slice(0, 1000), device: 'edge',
        });
      }
    } catch (_) { /* o registo é melhor-esforço */ }
    return json({ ok: false, error: erro }, 500);
  }
});
