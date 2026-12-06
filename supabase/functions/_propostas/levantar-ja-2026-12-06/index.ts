// =============================================================================
// PROPOSTA (NÃO PUBLICADA) · levantar-ja — nota-90 B30 "Levantar já", via Stripe Connect.
//
// ISTO MEXE EM PAGAMENTO/DINHEIRO: faz uma transferência Stripe para a conta Connect do
// estafeta. Autorização do Danilo: 05/12/2026 10:02. Só se publica DEPOIS das 3 partes SQL
// (supabase/migrations/PROPOSTA_20261206_nota90_b30_parte*.sql) e com
// levantar_ja_stripe_ligado = true; até lá todos os levantamentos vão para a fila do painel e
// esta função nunca é chamada.
//
// Publicar como supabase/functions/levantar-ja/index.ts (verify_jwt = true).
//
// Fluxo: a app chama levantar_ja_pedir() → se via = 'stripe' (estado 'a_transferir'), chama
// esta função com { id }. Aqui:
//   1. confirma que quem chama é o dono do levantamento (JWT do estafeta);
//   2. levantar_ja_stripe_preparar(id) (service_role) devolve valor, conta e a chave de
//      idempotência 'levantar_ja:<id>' (repetir nunca transfere duas vezes);
//   3. stripe.transfers.create na conta da plataforma onde a conta Connect nasceu
//      (stripe_account_owner: pessoal/empresa — M7, 08/11/2026);
//   4. levantar_ja_stripe_resultado(id, ok, transfer_id, erro). Falhou → vai para a fila do
//      painel (prazo de 24 h), o estafeta recebe na mesma.
// "Sem taxa" para o estafeta: o custo da transferência/payout da Stripe fica com a Bora.
// =============================================================================

import { createClient } from 'https://esm.sh/@supabase/supabase-js@2';
import { secretKey } from '../_shared/keys.ts';
import { stripeDaLinhaConnect } from '../_shared/connect_conta.ts';

const corsHeaders = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
};
const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, 'Content-Type': 'application/json' },
  });

const SUPABASE_URL = Deno.env.get('SUPABASE_URL') ?? '';
const SERVICE_KEY = secretKey() ?? '';
const ANON_KEY = Deno.env.get('SUPABASE_ANON_KEY') ?? '';
const admin = createClient(SUPABASE_URL, SERVICE_KEY);

Deno.serve(async (req: Request) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: corsHeaders });
  try {
    const userClient = createClient(SUPABASE_URL, ANON_KEY, {
      global: { headers: { Authorization: req.headers.get('Authorization') ?? '' } },
    });
    const { data: userData } = await userClient.auth.getUser();
    const user = userData?.user;
    if (!user) return json({ ok: false, erro: 'sem_sessao' }, 401);

    const body = await req.json().catch(() => ({}));
    const id = String(body.id ?? '');
    if (!/^[0-9a-f-]{36}$/i.test(id)) return json({ ok: false, erro: 'id_invalido' }, 400);

    const { data: prep, error: prepErr } = await admin.rpc('levantar_ja_stripe_preparar', { p_id: id });
    if (prepErr) return json({ ok: false, erro: 'preparar_falhou' }, 500);
    if (!prep?.ok) return json({ ok: false, erro: prep?.erro ?? 'nao_preparado' }, 409);
    if (prep.driver_id !== user.id) return json({ ok: false, erro: 'nao_e_teu' }, 403);

    const { stripe } = stripeDaLinhaConnect({
      id: prep.driver_id,
      stripe_account_id: prep.stripe_account_id,
      stripe_account_owner: prep.stripe_account_owner,
    });

    let transferId: string | null = null;
    let erro: string | null = null;
    try {
      const t = await stripe.transfers.create(
        {
          amount: prep.valor_cents,
          currency: 'eur',
          destination: prep.stripe_account_id,
          description: 'Bora · Levantar já',
          metadata: { levantamento_id: id, driver_id: prep.driver_id, origem: 'levantar_ja' },
        },
        { idempotencyKey: prep.idempotency_key },
      );
      transferId = t.id;
    } catch (e) {
      erro = e instanceof Error ? e.message : String(e);
    }

    const { data: res, error: resErr } = await admin.rpc('levantar_ja_stripe_resultado', {
      p_id: id,
      p_ok: transferId != null,
      p_transfer_id: transferId,
      p_erro: erro,
    });
    if (resErr) {
      // A transferência pode ter ido; repetir esta chamada usa a mesma chave de idempotência.
      return json({ ok: false, erro: 'resultado_por_gravar', transfer_id: transferId }, 500);
    }
    return json({ ok: transferId != null, estado: res?.estado ?? null });
  } catch (e) {
    return json({ ok: false, erro: e instanceof Error ? e.message : String(e) }, 500);
  }
});
