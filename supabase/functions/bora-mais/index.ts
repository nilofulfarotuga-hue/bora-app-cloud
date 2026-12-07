// supabase/functions/bora-mais/index.ts
// v1 (2026-12-06 — missão nota-90, bloco B32). NÃO PUBLICADA: quem publica é o dono, depois de
// aplicar as PROPOSTA_20261206_nota90_b32_parte1/parte2.
//
// ⚠️ MEXE EM DINHEIRO: cria e cancela a assinatura Bora+ (4,99 €/mês ou 49,99 €/ano, IVA
// incluído) na Stripe, na mesma conta dos pedidos (_shared/stripe_contas.ts).
//
// A base decide tudo (interruptor, preço, mínimo, primeiro mês grátis): esta função só fala com a
// Stripe e copia para a base o que a Stripe diz (bora_mais_sincronizar). Nunca marca nada como pago
// sem ler o estado na Stripe. O stripe-webhook NÃO foi tocado (zona protegida): as renovações e as
// falhas de cobrança entram pela ação 'conferir', que um cron chama com a chave do servidor.
//
// Ações (corpo JSON { acao, ... }):
//   assinar   { plano: 'mensal'|'anual', stripe_contas_v2?: true } → { url, id }   (sessão do cliente)
//   confirmar { session_id? }                                       → estado da base (sessão)
//   cancelar  {}                                                    → { estado, fim_periodo } (sessão)
//   conferir  {}                                                    → { conferidas } (só servidor)

import Stripe from 'https://esm.sh/stripe@14.21.0?target=deno';
import { createClient } from 'https://esm.sh/@supabase/supabase-js@2';
import { corsHeaders } from '../_shared/cors.ts';
import { chamadaDoServidor } from '../_shared/chaves.ts';
import { secretKey } from '../_shared/keys.ts';
import {
  type ContaStripe,
  contaGravada,
  obterOuCriarClienteStripe,
  stripePara,
  stripeParaNovoPagamento,
} from '../_shared/stripe_contas.ts';
import { dadosParaBase, decidirSessao, paramsCheckout, planoValido } from './logica.ts';

const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, 'Content-Type': 'application/json' },
  });

// deno-lint-ignore no-explicit-any
type Cliente = any;
// deno-lint-ignore no-explicit-any
type Linha = Record<string, any>;

/** Lê a assinatura e as faturas na Stripe e grava na base. */
async function sincronizar(admin: Cliente, linha: Linha, subId: string, sessionId?: string | null) {
  const conta: ContaStripe = contaGravada(linha.stripe_account);
  const stripe = stripePara(conta);
  const sub = await stripe.subscriptions.retrieve(subId);
  // Revisão 07/12: a cobrança (e a disputa) vêm expandidas para a base abater reembolsos à receita.
  const faturas = await stripe.invoices.list({ subscription: subId, limit: 24, expand: ['data.charge.dispute'] });
  const { data, error } = await admin.rpc('bora_mais_sincronizar', {
    p_assinatura: linha.id,
    p_dados: dadosParaBase(sub, conta, faturas.data, sessionId),
  });
  if (error) throw new Error(`sincronizar: ${error.message}`);
  return data;
}

/** Grava na base que a sessão de pagamento expirou sem ser paga ('por_pagar' → 'anulada'). */
async function anularSessao(admin: Cliente, linha: Linha, sessionId: string) {
  const { data, error } = await admin.rpc('bora_mais_sincronizar', {
    p_assinatura: linha.id,
    p_dados: { status: 'expired', stripe_checkout_session_id: sessionId },
  });
  if (error) throw new Error(`anular: ${error.message}`);
  return data;
}

/**
 * Revisão 07/12 (assinatura órfã). Um 'por_pagar' com sessão de pagamento NUNCA é anulado sem
 * ler a sessão na Stripe:
 *   - paga (tem subscrição) → sincroniza: o cliente fica com o Bora+ que pagou;
 *   - aberta → com `expirarAberta` (vai abrir-se outra) expira-a na Stripe primeiro, para não
 *     poder ser paga depois; se a Stripe recusar porque entretanto foi paga, sincroniza;
 *   - expirada → anula.
 * Um 'por_pagar' com subscrição 'incomplete' (cartão a pedir confirmação) é cancelado na Stripe
 * antes de se abrir outra. Devolve 'sincronizada' | 'anulada' | 'aberta' | 'nada'.
 */
async function resolverPorPagar(
  admin: Cliente,
  linha: Linha,
  expirarAberta: boolean,
  sessionIdPedido?: string | null,
): Promise<'sincronizada' | 'anulada' | 'aberta' | 'nada'> {
  if (linha.estado !== 'por_pagar') return 'nada';
  const stripe = stripePara(contaGravada(linha.stripe_account));
  if (linha.stripe_subscription_id) {
    const subId = String(linha.stripe_subscription_id);
    const r = await sincronizar(admin, linha, subId);
    if (r?.estado === 'por_pagar' && expirarAberta) {
      await stripe.subscriptions.cancel(subId);
      await sincronizar(admin, linha, subId);
    }
    return 'sincronizada';
  }
  const sessionId = sessionIdPedido || linha.stripe_checkout_session_id || null;
  if (!sessionId) return 'nada'; // nunca chegou à Stripe: o bora_mais_iniciar anula-a
  let sessao = await stripe.checkout.sessions.retrieve(String(sessionId));
  let d = decidirSessao(sessao, String(linha.id));
  if (d.acao === 'expirar') {
    if (!expirarAberta) return 'aberta';
    try {
      sessao = await stripe.checkout.sessions.expire(String(sessionId));
    } catch (_) {
      // Pode ter sido paga no mesmo instante: lê outra vez e decide com o que a Stripe disser.
      sessao = await stripe.checkout.sessions.retrieve(String(sessionId));
    }
    d = decidirSessao(sessao, String(linha.id));
  }
  if (d.acao === 'sincronizar') {
    await sincronizar(admin, linha, d.subId, String(sessionId));
    return 'sincronizada';
  }
  if (d.acao === 'anular') {
    await anularSessao(admin, linha, String(sessionId));
    return 'anulada';
  }
  if (d.acao === 'expirar') throw new Error('sessao_ainda_aberta');
  throw new Error(d.motivo);
}

/** Cancela JÁ uma subscrição com o pagamento em falta e anula as faturas por cobrar. */
async function cancelarEmFalta(admin: Cliente, linha: Linha) {
  const subId = String(linha.stripe_subscription_id);
  const stripe = stripePara(contaGravada(linha.stripe_account));
  // Sem período pago não há "fim do período" a manter: cancela já, para a Stripe parar de cobrar.
  await stripe.subscriptions.cancel(subId);
  const abertas = await stripe.invoices.list({ subscription: subId, status: 'open', limit: 24 });
  for (const f of abertas.data) await stripe.invoices.voidInvoice(f.id);
  return sincronizar(admin, linha, subId);
}

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: corsHeaders });

  const supabaseUrl = Deno.env.get('SUPABASE_URL') ?? '';
  const anonKey = Deno.env.get('SUPABASE_ANON_KEY') ?? '';
  const serviceKey = secretKey() ?? '';
  if (!supabaseUrl || !serviceKey || !anonKey) return json({ error: 'server_misconfigured' }, 500);
  const admin = createClient(supabaseUrl, serviceKey);

  let corpo: Linha;
  try {
    corpo = await req.json();
  } catch (_) {
    return json({ error: 'invalid_body' }, 400);
  }
  const acao = String(corpo?.acao ?? '');

  // Ronda das renovações: só com a chave do servidor.
  if (acao === 'conferir') {
    if (!(await chamadaDoServidor(req))) return json({ error: 'unauthorized' }, 401);
    const { data: linhas, error } = await admin.rpc('bora_mais_por_conferir', { p_limite: 200 });
    if (error) return json({ error: 'ler_falhou' }, 500);
    let ok = 0;
    const falhas: string[] = [];
    for (const l of (linhas ?? []) as Linha[]) {
      try {
        if (l.estado === 'por_pagar') {
          // Pago no navegador sem a app ver: a ronda lê a sessão (não expira as abertas).
          await resolverPorPagar(admin, l, false);
        } else {
          await sincronizar(admin, l, String(l.stripe_subscription_id));
        }
        ok++;
      } catch (e) {
        falhas.push(`${l.id}: ${e instanceof Error ? e.message : String(e)}`);
      }
    }
    if (falhas.length) console.error('[bora-mais] conferir falhas:', falhas.join(' | '));
    return json({ conferidas: ok, falhas: falhas.length });
  }

  // Daqui para baixo: sessão do cliente.
  const token = (req.headers.get('Authorization') ?? '').replace(/^Bearer\s+/i, '').trim();
  if (!token) return json({ error: 'missing_token' }, 401);
  const userClient = createClient(supabaseUrl, anonKey, { global: { headers: { Authorization: `Bearer ${token}` } } });
  const { data: userData, error: authError } = await userClient.auth.getUser();
  const user = userData?.user;
  if (authError || !user) return json({ error: 'unauthorized' }, 401);

  const daPessoa = async (): Promise<Linha | null> => {
    const { data, error } = await admin.rpc('bora_mais_da_pessoa', { p_user: user.id });
    if (error) throw new Error(`da_pessoa: ${error.message}`);
    return (data as Linha | null) ?? null;
  };

  try {
    if (acao === 'assinar') {
      const plano = planoValido(corpo?.plano);
      if (!plano) return json({ error: 'plano_invalido' }, 400);

      // Primeiro põe a base em dia com a Stripe (revisão 07/12, assinatura órfã):
      //   - com subscrição: sincroniza (pode ter acabado, renovado ou falhado);
      //   - 'por_pagar' com sessão: lê a sessão; paga → sincroniza (e o iniciar responde
      //     'ja_assinante'); aberta → expira-a antes de abrir outra; expirada → anula.
      let atual = await daPessoa();
      if (atual?.estado === 'por_pagar') {
        await resolverPorPagar(admin, atual, true);
        atual = await daPessoa();
      } else if (atual?.stripe_subscription_id) {
        await sincronizar(admin, atual, String(atual.stripe_subscription_id));
        atual = await daPessoa();
      }
      // Pagamento em falta: a Stripe ainda tenta cobrar a primeira. Nunca se abre uma segunda.
      if (atual?.estado === 'falhou') return json({ error: 'pagamento_em_falta' }, 409);

      const { data: ini, error: iniErr } = await admin.rpc('bora_mais_iniciar', {
        p_user: user.id,
        p_plano: plano,
        p_teste: Deno.env.get('BORA_STRIPE_MODE') === 'test',
      });
      if (iniErr) return json({ error: 'iniciar_falhou' }, 500);
      if (!ini?.ok) return json({ error: ini?.erro ?? 'recusado' }, 409);

      const { stripe, conta } = await stripeParaNovoPagamento(admin, { body: corpo, origem: 'bora-mais' });
      const customerId = await obterOuCriarClienteStripe(admin, conta, user.id);
      const sessao = await stripe.checkout.sessions.create(
        paramsCheckout({
          plano,
          precoCents: Number(ini.preco_cents),
          diasGratis: Number(ini.dias_gratis ?? 0),
          customerId,
          assinaturaId: String(ini.id),
          userId: user.id,
          conta,
          urlRegresso: String(ini.url_regresso ?? 'https://boraguarda.com/bora-mais'),
          teste: Deno.env.get('BORA_STRIPE_MODE') === 'test',
        }) as unknown as Stripe.Checkout.SessionCreateParams,
        { idempotencyKey: `boramais-${ini.id}` }, // uma assinatura da base = uma sessão
      );
      await admin.rpc('bora_mais_sincronizar', {
        p_assinatura: ini.id,
        p_dados: { stripe_account: conta, stripe_customer_id: customerId, stripe_checkout_session_id: sessao.id },
      });
      return json({ id: ini.id, url: sessao.url, preco_cents: ini.preco_cents, dias_gratis: ini.dias_gratis });
    }

    if (acao === 'confirmar') {
      const a = await daPessoa();
      if (!a) return json({ estado: null });
      if (a.stripe_subscription_id) return json(await sincronizar(admin, a, String(a.stripe_subscription_id)));
      const sessionId: string | null = (typeof corpo?.session_id === 'string' && corpo.session_id) ||
        a.stripe_checkout_session_id || null;
      if (!sessionId) return json({ estado: a.estado, por_pagar: true });
      const stripe = stripePara(contaGravada(a.stripe_account));
      const d = decidirSessao(await stripe.checkout.sessions.retrieve(sessionId), String(a.id));
      // A sessão tem de ser DESTA assinatura (nunca a de outra pessoa).
      if (d.acao === 'erro') return json({ error: d.motivo }, 409);
      if (d.acao === 'sincronizar') return json(await sincronizar(admin, a, d.subId, sessionId));
      if (d.acao === 'anular') return json(await anularSessao(admin, a, sessionId));
      return json({ estado: a.estado, por_pagar: true }); // ainda aberta: o cliente pode estar a pagar
    }

    if (acao === 'cancelar') {
      const a = await daPessoa();
      if (!a?.stripe_subscription_id) return json({ error: 'sem_assinatura' }, 409);
      if (a.estado === 'falhou') {
        // Pagamento em falta (past_due): cancela já e anula as faturas por cobrar.
        const r = await cancelarEmFalta(admin, a);
        return json({ estado: r?.estado, fim_periodo: r?.fim_periodo });
      }
      const stripe = stripePara(contaGravada(a.stripe_account));
      // Cancela no FIM do período já pago: o cliente mantém o Bora+ até lá (como Glovo Prime/Uber One).
      await stripe.subscriptions.update(String(a.stripe_subscription_id), { cancel_at_period_end: true });
      // Fica gravado na linha (cancelar_no_fim, cancelada_em) e aparece no painel.
      const r = await sincronizar(admin, a, String(a.stripe_subscription_id));
      return json({ estado: r?.estado, fim_periodo: r?.fim_periodo });
    }

    return json({ error: 'acao_desconhecida' }, 400);
  } catch (e) {
    console.error(`[bora-mais] ${acao} falhou:`, e instanceof Error ? e.message : String(e));
    return json({ error: `${acao}_falhou` }, 502);
  }
});
