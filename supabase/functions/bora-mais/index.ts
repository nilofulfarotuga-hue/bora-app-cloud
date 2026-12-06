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
import { dadosParaBase, paramsCheckout, planoValido } from './logica.ts';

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
  const faturas = await stripe.invoices.list({ subscription: subId, limit: 24 });
  const { data, error } = await admin.rpc('bora_mais_sincronizar', {
    p_assinatura: linha.id,
    p_dados: dadosParaBase(sub, conta, faturas.data, sessionId),
  });
  if (error) throw new Error(`sincronizar: ${error.message}`);
  return data;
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
        await sincronizar(admin, l, String(l.stripe_subscription_id));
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

      // Se já há uma assinatura com Stripe, primeiro põe a base em dia (pode ter acabado).
      const atual = await daPessoa();
      if (atual?.stripe_subscription_id) await sincronizar(admin, atual, String(atual.stripe_subscription_id));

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
      let subId: string | null = a.stripe_subscription_id ?? null;
      const sessionId: string | null = (typeof corpo?.session_id === 'string' && corpo.session_id) ||
        a.stripe_checkout_session_id || null;
      if (!subId && sessionId) {
        const stripe = stripePara(contaGravada(a.stripe_account));
        const sessao = await stripe.checkout.sessions.retrieve(sessionId);
        // A sessão tem de ser DESTA assinatura (nunca a de outra pessoa).
        if (sessao.metadata?.bora_mais_id !== a.id) return json({ error: 'sessao_nao_bate' }, 409);
        subId = typeof sessao.subscription === 'string' ? sessao.subscription : sessao.subscription?.id ?? null;
      }
      if (!subId) return json({ estado: a.estado, por_pagar: true });
      return json(await sincronizar(admin, a, subId, sessionId));
    }

    if (acao === 'cancelar') {
      const a = await daPessoa();
      if (!a?.stripe_subscription_id) return json({ error: 'sem_assinatura' }, 409);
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
