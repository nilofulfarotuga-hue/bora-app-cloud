// espelho-fotos-lote — copia para o nosso Storage as fotos de produtos que ainda
// vivem em servidores de outros (Glovo, Uber, Auchan, Pingo Doce, Mercadona...).
//
// Missão nota-90-2026-12-05, Bloco 2.
//
// PORQUÊ: 35 mil produtos disponíveis mostravam a foto a partir do servidor de
// outra empresa. Quando esse servidor muda ou recusa (o Continente passou a
// responder 403 a 03/12), a app fica sem fotos e cada falha vai ao servidor
// como erro. Com a foto no nosso Storage deixa de depender de terceiros, e a
// web deixa de precisar do desvio /img.
//
// COMO (só o servidor chama: cron `espelho-fotos-lote` pelo pg_net):
//   POST {}                      → um lote: pede as próximas fotos à base
//                                  (`espelho_fotos_proximas`, que respeita o
//                                  interruptor e os domínios permitidos) e,
//                                  para cada uma: descarrega, confirma que é
//                                  mesmo imagem, guarda em
//                                  product-images/espelho/<pasta>/<sha256(url)>,
//                                  LÊ DE VOLTA, e só então troca o endereço do
//                                  produto (`espelho_fotos_trocar`, que guarda o
//                                  antigo na tabela de cópia). O que falha fica
//                                  em `espelho_fotos_falhas` com a razão.
//   POST { provar: ["https://..."] } → só experimenta descarregar (até 12) e
//                                  diz o que veio. Não guarda nem troca nada.
// A foto não muda: guarda-se exatamente o que a origem serviu (nos servidores da Glovo,
// a versão mais leve que eles próprios servem, lado até 800 px).
// O Continente fica de fora (recusa servidores): continua pelo PC, com a
// função `espelho-fotos`.

import { createClient } from 'https://esm.sh/@supabase/supabase-js@2';
import { chamadaDoServidor, chaveSecreta, respostaAoPing } from '../_shared/chaves.ts';

const BUCKET = 'product-images';
const MAX_BYTES = 3 * 1024 * 1024;
const EM_PARALELO = 6;
const TEMPO_DO_LOTE_MS = 45_000;
const TEMPO_POR_FOTO_MS = 15_000;
const UA =
  'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36';
// Sem AVIF: o Flutter não o abre em todos os telemóveis.
const ACEITA = 'image/webp,image/jpeg,image/png;q=0.9,image/*;q=0.5';

function resposta(status: number, corpo: unknown): Response {
  return new Response(JSON.stringify(corpo), { status, headers: { 'Content-Type': 'application/json' } });
}

async function sha256(texto: string): Promise<string> {
  const d = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(texto));
  return Array.from(new Uint8Array(d)).map((b) => b.toString(16).padStart(2, '0')).join('');
}

/** A mesma pasta que a função `espelho-fotos` usa (www.continente.pt → continente). */
export function pastaDoHost(host: string): string {
  return host.toLowerCase().replace(/^www\./, '').replace(/\.pt$/, '').replace(/[^a-z0-9.-]/g, '-');
}

/** O ficheiro é mesmo uma imagem? Vê-se pelos primeiros bytes, não pelo que o servidor diz. */
export function tipoDaImagem(b: Uint8Array): string | null {
  if (b.length > 3 && b[0] === 0xff && b[1] === 0xd8 && b[2] === 0xff) return 'image/jpeg';
  if (b.length > 8 && b[0] === 0x89 && b[1] === 0x50 && b[2] === 0x4e && b[3] === 0x47) return 'image/png';
  if (
    b.length > 12 && b[0] === 0x52 && b[1] === 0x49 && b[2] === 0x46 && b[3] === 0x46 &&
    b[8] === 0x57 && b[9] === 0x45 && b[10] === 0x42 && b[11] === 0x50
  ) return 'image/webp';
  if (b.length > 6 && b[0] === 0x47 && b[1] === 0x49 && b[2] === 0x46 && b[3] === 0x38) return 'image/gif';
  return null;
}

/** Só https, com nome de domínio (nunca IP nem nomes internos). */
export function urlSegura(u: string): URL | null {
  let alvo: URL;
  try {
    alvo = new URL(u);
  } catch {
    return null;
  }
  if (alvo.protocol !== 'https:' || alvo.username || alvo.password) return null;
  const h = alvo.hostname.toLowerCase();
  if (!h.includes('.') || /^[0-9.]+$/.test(h) || h.includes(':')) return null;
  if (h === 'localhost' || h.endsWith('.local') || h.endsWith('.internal')) return null;
  return alvo;
}

type Vinda = { ok: true; bytes: Uint8Array; tipo: string } | { ok: false; motivo: string; http?: number };

async function descarregar(alvo: URL): Promise<Vinda> {
  const corta = new AbortController();
  const relogio = setTimeout(() => corta.abort(), TEMPO_POR_FOTO_MS);
  try {
    const r = await fetch(alvo.toString(), {
      headers: { 'User-Agent': UA, Accept: ACEITA },
      signal: corta.signal,
      redirect: 'follow',
    });
    if (r.status !== 200) {
      await r.body?.cancel();
      return { ok: false, motivo: `http_${r.status}`, http: r.status };
    }
    const anunciado = Number(r.headers.get('content-length') ?? '0');
    if (anunciado > MAX_BYTES) {
      await r.body?.cancel();
      return { ok: false, motivo: 'maior_que_3mb', http: 200 };
    }
    const bytes = new Uint8Array(await r.arrayBuffer());
    if (bytes.byteLength === 0) return { ok: false, motivo: 'vazia', http: 200 };
    if (bytes.byteLength > MAX_BYTES) return { ok: false, motivo: 'maior_que_3mb', http: 200 };
    const tipo = tipoDaImagem(bytes);
    if (!tipo) return { ok: false, motivo: 'nao_e_imagem', http: 200 };
    return { ok: true, bytes, tipo };
  } catch (e) {
    const nome = e instanceof Error ? e.name : '';
    return { ok: false, motivo: nome === 'AbortError' ? 'tempo_esgotado' : 'rede' };
  } finally {
    clearTimeout(relogio);
  }
}

// Servidores de imagens da Glovo: entregam a mesma foto mais leve (lado até 800 px) se
// se pedir a largura. Medido a 05/12/2026: 154 KB → 26 KB e 85 KB → 43 KB; noutra foto,
// mais pequena que 800 px, a versão pedida veio MAIOR (122 KB → 150 KB). Por isso
// pedem-se as duas e fica a mais leve.
const HOSTS_COM_LARGURA = new Set(['glovo.dhmedia.io', 'images.deliveryhero.io']);

export function varianteLeve(alvo: URL): URL | null {
  if (!HOSTS_COM_LARGURA.has(alvo.hostname.toLowerCase()) || alvo.search) return null;
  const v = new URL(alvo.toString());
  v.searchParams.set('width', '800');
  return v;
}

async function melhorVinda(alvo: URL): Promise<Vinda> {
  const leve = varianteLeve(alvo);
  if (!leve) return await descarregar(alvo);
  const [a, b] = await Promise.all([descarregar(alvo), descarregar(leve)]);
  if (a.ok && b.ok) return b.bytes.byteLength < a.bytes.byteLength ? b : a;
  return a.ok ? a : b.ok ? b : a;
}

Deno.serve(async (req) => {
  if (req.method !== 'POST') return resposta(405, { erro: 'so POST' });
  if (!(await chamadaDoServidor(req))) return resposta(403, { erro: 'so o servidor' });
  const ping = await respostaAoPing(req); // vigia diário das chaves
  if (ping) return ping;

  const base = Deno.env.get('SUPABASE_URL') ?? '';
  const sb = createClient(base, chaveSecreta(), { auth: { persistSession: false } });
  const corpo = (await req.json().catch(() => null)) as { provar?: unknown; limite?: unknown } | null;

  // Experiência: o que cada origem responde a um servidor. Não guarda nada.
  if (Array.isArray(corpo?.provar)) {
    const saida: Record<string, unknown>[] = [];
    for (const u of (corpo!.provar as unknown[]).slice(0, 12)) {
      const alvo = urlSegura(String(u));
      if (!alvo) {
        saida.push({ u, erro: 'url_insegura' });
        continue;
      }
      const v = await descarregar(alvo);
      saida.push(v.ok ? { u, ok: true, tipo: v.tipo, bytes: v.bytes.byteLength } : { u, ok: false, motivo: v.motivo });
    }
    return resposta(200, { provar: saida });
  }

  const inicio = Date.now();
  const limite = Number.isFinite(Number(corpo?.limite)) ? Number(corpo?.limite) : null;
  const { data: linhas, error } = await sb.rpc('espelho_fotos_proximas', { p_limite: limite });
  if (error) return resposta(500, { erro: 'consulta', detalhe: error.message });
  const fila: string[] = (linhas ?? []).map((l: { url: string }) => l.url);

  const conta = { pedidas: fila.length, espelhadas: 0, ja_existiam: 0, falhadas: 0, por_tratar: 0, produtos: 0 };
  const motivos: Record<string, number> = {};

  async function falhou(u: string, motivo: string, http?: number) {
    conta.falhadas++;
    motivos[motivo] = (motivos[motivo] ?? 0) + 1;
    const { error: e } = await sb.rpc('espelho_fotos_falhou', { p_url: u, p_motivo: motivo, p_status: http ?? null });
    if (e) console.error('espelho_fotos_falhou', e.message);
  }

  async function tratar(u: string) {
    const alvo = urlSegura(u);
    if (!alvo) return await falhou(u, 'url_insegura');
    const caminho = `espelho/${pastaDoHost(alvo.hostname)}/${await sha256(u)}`;
    const publico = `${base}/storage/v1/object/public/${BUCKET}/${caminho}`;

    // Já lá está (lote anterior, ou o robô dos preços repôs o endereço antigo)?
    let existe = false;
    let tamanho = 0;
    try {
      const h = await fetch(publico, { method: 'HEAD' });
      existe = h.ok;
    } catch {
      existe = false;
    }

    if (!existe) {
      const v = await melhorVinda(alvo);
      if (!v.ok) return await falhou(u, v.motivo, v.http);
      tamanho = v.bytes.byteLength;
      const { error: eUp } = await sb.storage.from(BUCKET).upload(caminho, v.bytes, {
        contentType: v.tipo,
        cacheControl: '31536000',
        upsert: false,
      });
      if (eUp && !/exists|Duplicate/i.test(eUp.message)) return await falhou(u, 'guardar_falhou');
      // Ler de volta: só se troca o endereço de um ficheiro que o Storage serve.
      let lido = false;
      try {
        const h = await fetch(publico, { method: 'HEAD' });
        const anunciado = Number(h.headers.get('content-length') ?? '0');
        lido = h.ok && (anunciado === 0 || eUp != null || anunciado === tamanho);
      } catch {
        lido = false;
      }
      if (!lido) return await falhou(u, 'nao_se_leu_de_volta');
    }

    const { data: n, error: eTroca } = await sb.rpc('espelho_fotos_trocar', { p_antiga: u, p_nova: publico });
    if (eTroca) return await falhou(u, 'troca_falhou');
    conta.produtos += Number(n ?? 0);
    if (existe) conta.ja_existiam++;
    else conta.espelhadas++;
  }

  let proxima = 0;
  async function operario() {
    while (proxima < fila.length && Date.now() - inicio < TEMPO_DO_LOTE_MS) {
      const u = fila[proxima++];
      try {
        await tratar(u);
      } catch (e) {
        await falhou(u, 'erro_inesperado');
        console.error('espelho-fotos-lote', e instanceof Error ? e.message : String(e));
      }
    }
  }
  await Promise.all(Array.from({ length: Math.min(EM_PARALELO, fila.length) }, operario));
  conta.por_tratar = fila.length - proxima;

  return resposta(200, { ...conta, motivos, ms: Date.now() - inicio });
});
