// espelho-fotos — fotos do Continente servidas a partir do nosso Storage.
//
// Missão app-leve-sem-fechar (03/12/2026), Bloco 4.
//
// PORQUÊ: www.continente.pt passou a responder 403 (desafio Cloudflare) ao
// cliente de rede da app (Dart), qualquer que seja o cabeçalho — é a
// impressão digital da ligação que é recusada. 12 299 produtos do Continente
// ficaram sem foto no Android e no iPhone, e cada foto falhada ia ao
// servidor como erro. O /img do site (Cloudflare Pages) também falha (502) e
// esta própria função, a correr na Supabase, também leva o 403 (provado a
// 03/12). Só um computador normal (o PC) consegue descarregar as fotos.
//
// COMO:
//   GET  ?u=<foto>            → se já está espelhada, 302 para o Storage
//                               (senão 404: a origem recusa servidores).
//   GET  ?listar=1&depois=<id>  (licença) → até 500 fotos do Continente ainda
//                               por espelhar, por ordem de id do produto.
//   POST ?u=<foto>  (licença, corpo = a imagem tal como veio da origem)
//                             → guarda em product-images/espelho/continente/
//                               <sha256 da url>. Não reescreve o que já lá está.
// A licença vem no cabeçalho x-espelho-licenca e tem de existir, válida, em
// public.espelho_fotos_licencas (criada pelo conector, validade curta).
// A foto não muda: guarda-se exatamente o que a origem serviu.

import { createClient } from 'https://esm.sh/@supabase/supabase-js@2';

const DOMINIOS = new Set(['www.continente.pt']);
const BUCKET = 'product-images';
const MAX_BYTES = 3 * 1024 * 1024;

const cors = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Methods': 'GET, POST, OPTIONS',
  'Access-Control-Allow-Headers': 'content-type, x-espelho-licenca',
};

function resposta(status: number, corpo: unknown): Response {
  return new Response(JSON.stringify(corpo), {
    status,
    headers: { ...cors, 'Content-Type': 'application/json' },
  });
}

async function sha256(texto: string): Promise<string> {
  const d = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(texto));
  return Array.from(new Uint8Array(d)).map((b) => b.toString(16).padStart(2, '0')).join('');
}

function caminhoNoStorage(host: string, hash: string): string {
  const pasta = host.replace(/^www\./, '').replace(/\.pt$/, '');
  return `espelho/${pasta}/${hash}`;
}

// deno-lint-ignore no-explicit-any
async function licencaValida(sb: any, req: Request): Promise<boolean> {
  const l = req.headers.get('x-espelho-licenca') ?? '';
  if (l.length < 24) return false;
  const { data } = await sb.from('espelho_fotos_licencas')
    .select('licenca').eq('licenca', l).gt('expira_em', new Date().toISOString()).limit(1);
  return !!data && data.length > 0;
}

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: cors });
  if (req.method !== 'GET' && req.method !== 'POST') return resposta(405, { erro: 'metodo' });

  const base = Deno.env.get('SUPABASE_URL')!;
  const params = new URL(req.url).searchParams;
  const sb = createClient(base, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!, {
    auth: { persistSession: false },
  });

  // Lista do que falta espelhar (só com licença).
  if (req.method === 'GET' && params.get('listar') === '1') {
    if (!(await licencaValida(sb, req))) return resposta(401, { erro: 'licenca' });
    const depois = params.get('depois') ?? '';
    const { data, error } = await sb.from('products')
      .select('id, photo_url')
      .like('photo_url', 'https://www.continente.pt/%')
      .gt('id', depois)
      .order('id', { ascending: true })
      .limit(500);
    if (error) return resposta(500, { erro: 'consulta', detalhe: error.message });
    return resposta(200, { linhas: data ?? [] });
  }

  const u = params.get('u') ?? '';
  let alvo: URL;
  try {
    alvo = new URL(u);
  } catch {
    return resposta(400, { erro: 'url invalida' });
  }
  if (alvo.protocol !== 'https:' || !DOMINIOS.has(alvo.hostname)) {
    return resposta(403, { erro: 'dominio nao permitido' });
  }
  const caminho = caminhoNoStorage(alvo.hostname, await sha256(u));
  const publico = `${base}/storage/v1/object/public/${BUCKET}/${caminho}`;

  if (req.method === 'POST') {
    if (!(await licencaValida(sb, req))) return resposta(401, { erro: 'licenca' });
    const { data: prod } = await sb.from('products').select('id').eq('photo_url', u).limit(1);
    if (!prod || prod.length === 0) return resposta(404, { erro: 'foto de nenhum produto' });
    const tipo = req.headers.get('content-type') ?? '';
    if (!tipo.startsWith('image/')) return resposta(415, { erro: 'nao e imagem', tipo });
    const bytes = new Uint8Array(await req.arrayBuffer());
    if (bytes.byteLength === 0 || bytes.byteLength > MAX_BYTES) {
      return resposta(413, { erro: 'tamanho', bytes: bytes.byteLength });
    }
    const { error } = await sb.storage.from(BUCKET).upload(caminho, bytes, {
      contentType: tipo,
      cacheControl: '31536000',
      upsert: false,
    });
    if (error && !/exists|Duplicate/i.test(error.message)) {
      return resposta(500, { erro: 'upload', detalhe: error.message });
    }
    return resposta(200, { ok: true, caminho, ja_existia: !!error, publico });
  }

  // GET ?u= → já espelhada? o Storage serve.
  const existe = await fetch(publico, { method: 'HEAD' });
  if (existe.ok) {
    return new Response(null, {
      status: 302,
      headers: { ...cors, Location: publico, 'Cache-Control': 'public, max-age=86400' },
    });
  }
  return resposta(404, { erro: 'ainda nao espelhada', caminho });
});
