// Grava o número da versão publicada (liga o aviso "há versão nova" na app).
//
// 26/12/2026: o GitHub guardava uma cópia da chave secreta do servidor só para isto. Quando a
// chave foi trocada (24/12) a cópia ficou velha e o aviso parou, no iPhone e no Android. Agora o
// GitHub não guarda chave nenhuma: em cada corrida pede ao próprio GitHub uma identidade assinada
// (OIDC, válida poucos minutos) e esta função confirma a assinatura, o repositório, o ramo e o
// workflow. verify_jwt=false porque a identidade não é um JWT do Supabase.
//
// Só escreve app_latest_version_code / app_latest_version_code_ios, e só para cima.
import { createClient } from 'npm:@supabase/supabase-js@2.45.0';
import { createRemoteJWKSet, jwtVerify } from 'npm:jose@5.9.6';
import { AUDIENCIA, decidir, EMISSOR, PLATAFORMAS, recusa } from './regras.ts';

const JWKS = createRemoteJWKSet(new URL(`${EMISSOR}/.well-known/jwks`));

function resposta(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), { status, headers: { 'Content-Type': 'application/json' } });
}

Deno.serve(async (req: Request) => {
  if (req.method !== 'POST') return resposta({ ok: false, erro: 'so POST' }, 405);

  const token = (req.headers.get('authorization') ?? '').replace(/^Bearer /i, '');
  let claims: Record<string, unknown>;
  try {
    const v = await jwtVerify(token, JWKS, { issuer: EMISSOR, audience: AUDIENCIA, algorithms: ['RS256'] });
    claims = v.payload as Record<string, unknown>;
  } catch {
    return resposta({ ok: false, erro: 'identidade invalida' }, 401);
  }

  let corpo: { plataforma?: unknown; build?: unknown };
  try {
    corpo = (await req.json()) ?? {};
  } catch {
    return resposta({ ok: false, erro: 'corpo invalido' }, 400);
  }
  const plataforma = String(corpo.plataforma ?? '');
  const motivo = recusa(claims, plataforma);
  if (motivo) return resposta({ ok: false, erro: motivo }, 403);

  const chave = PLATAFORMAS[plataforma].chave;
  const db = createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!, {
    auth: { persistSession: false },
  });
  const lida = await db.from('platform_settings').select('value').eq('key', chave).single();
  const atual = Number(lida.data?.value);
  if (lida.error || !Number.isFinite(atual)) return resposta({ ok: false, erro: 'nao consegui ler' }, 500);

  const d = decidir(atual, corpo.build);
  if (d === 'invalido') return resposta({ ok: false, erro: 'numero invalido', atual }, 400);
  if (d === 'nada') return resposta({ ok: true, mudou: false, atual });

  const g = await db.from('platform_settings')
    .update({ value: corpo.build, updated_at: new Date().toISOString() })
    .eq('key', chave).select('value').single();
  if (g.error || Number(g.data?.value) !== corpo.build) return resposta({ ok: false, erro: 'nao gravou' }, 500);

  await db.from('e2e_log').insert({
    fluxo: 'versao-publicada', passo: plataforma, estado: 'ok',
    detalhe: `${chave}: ${atual} -> ${corpo.build} (corrida ${claims.run_id})`, device: 'ci',
  });
  return resposta({ ok: true, mudou: true, antes: atual, atual: corpo.build });
});
