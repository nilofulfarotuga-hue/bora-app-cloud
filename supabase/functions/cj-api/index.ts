// ============================================================================
// cj-api — Loja Online: lê o catálogo da CJ pela API OFICIAL (developers.cjdropshipping.com)
// ----------------------------------------------------------------------------
// Porquê (04/12/2026): as fichas públicas da CJ (cache.cjdropshipping.com) passaram a vir com
// nome, fotos e descrição cifrados. Não se parte essa proteção: usa-se a API oficial, com a chave
// da conta CJ do Danilo guardada como segredo CJ_API_KEY (ele cria-a e cola-a; eu nunca a vejo).
//
// Quem chama: só o service_role (cron/pg_net com a chave do vault). Responde 202 já e trabalha em
// segundo plano (EdgeRuntime.waitUntil), a 1 pedido por segundo, e grava em public.cj_recolha:
//   { acao: 'estado' }                                  → testa a chave e diz quantos pedidos hoje
//   { acao: 'pesquisar', slug, termos: [..], por_termo } → product/listV2 por termo → tipo 'api_lista'
//   { acao: 'detalhes',  slug, pids: [..] }             → product/query por pid  → tipo 'api_ficha'
//   { acao: 'portes',    slug, itens: [{vid, de}] }     → logistic/freightCalculate para PT → 'api_portes'
//   + fila: [ {acao, slug, ...}, ... ]  → no fim chama a seguinte (um nicho de cada vez)
// Limite da CJ para contas grátis: 1000 pedidos por dia e 1 por segundo (não correr em paralelo).
// Paramos aos 950 (contador em cj_api_estado); depressa demais (1600200) espera e repete.
// Não mexe em produtos, preços nem lojas: só recolhe dados. Quem monta os nichos é o gerar_nicho.py.
// ============================================================================
import { createClient } from 'https://esm.sh/@supabase/supabase-js@2.45.4';
import { chamadaDoServidor } from '../_shared/chaves.ts';

const CJ = 'https://developers.cjdropshipping.com/api2.0/v1';
const SB_URL = Deno.env.get('SUPABASE_URL')!;
const SRK = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!;
const sb = createClient(SB_URL, SRK, { auth: { persistSession: false } });
const LIMITE_DIA = 950;
const PAUSA_MS = 1100;

const dorme = (ms: number) => new Promise((r) => setTimeout(r, ms));
const resp = (s: number, o: unknown) =>
  new Response(JSON.stringify(o), { status: s, headers: { 'Content-Type': 'application/json' } });

type Estado = { access_token: string | null; token_expira: string | null; dia: string | null; pedidos: number };

async function lerEstado(): Promise<Estado> {
  const { data } = await sb.from('cj_api_estado').select('access_token,token_expira,dia,pedidos').eq('id', 1).maybeSingle();
  return (data as Estado) ?? { access_token: null, token_expira: null, dia: null, pedidos: 0 };
}

async function gravarEstado(p: Record<string, unknown>) {
  await sb.from('cj_api_estado').upsert({ id: 1, ...p, atualizado: new Date().toISOString() });
}

async function contarPedido(): Promise<boolean> {
  const hoje = new Date().toISOString().slice(0, 10);
  const e = await lerEstado();
  const n = e.dia === hoje ? e.pedidos : 0;
  if (n >= LIMITE_DIA) return false;
  await gravarEstado({ dia: hoje, pedidos: n + 1 });
  return true;
}

async function token(): Promise<string> {
  const e = await lerEstado();
  if (e.access_token && e.token_expira && new Date(e.token_expira).getTime() - Date.now() > 3600_000) {
    return e.access_token;
  }
  const apiKey = Deno.env.get('CJ_API_KEY');
  if (!apiKey) throw new Error('sem_chave_cj');
  if (!(await contarPedido())) throw new Error('limite_diario');
  const r = await fetch(`${CJ}/authentication/getAccessToken`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ apiKey }),
  });
  const j = await r.json().catch(() => ({}));
  if (!j?.data?.accessToken) throw new Error(`token_recusado:${j?.code ?? r.status}:${String(j?.message ?? '').slice(0, 120)}`);
  const exp = j.data.accessTokenExpiryDate ? new Date(j.data.accessTokenExpiryDate) : new Date(Date.now() + 14 * 86400_000);
  await gravarEstado({ access_token: j.data.accessToken, token_expira: exp.toISOString(), ultimo_erro: null });
  return j.data.accessToken;
}

async function cj(caminho: string, init: RequestInit = {}): Promise<any> {
  const t = await token();
  // A CJ aceita 1 pedido por segundo (código 1600200 = depressa demais): espera e tenta de novo.
  for (let tentativa = 0; ; tentativa++) {
    if (!(await contarPedido())) throw new Error('limite_diario');
    const r = await fetch(`${CJ}${caminho}`, {
      ...init,
      headers: { 'Content-Type': 'application/json', 'CJ-Access-Token': t, ...(init.headers ?? {}) },
    });
    const j = await r.json().catch(() => ({}));
    await dorme(PAUSA_MS);
    if (j?.code === 200 || j?.result === true) return j.data;
    if (j?.code === 1600200 && tentativa < 3) { await dorme(2000); continue; }
    throw new Error(`cj_${j?.code ?? r.status}:${String(j?.message ?? '').slice(0, 160)}`);
  }
}

// Fila: cada chamada trata um nicho e, no fim, chama a seguinte da fila (uma de cada vez,
// para respeitar 1 pedido por segundo e o tempo máximo de cada execução).
async function seguinte(body: any) {
  const fila = Array.isArray(body.fila) ? body.fila : [];
  if (!fila.length) return;
  const [prox, ...resto] = fila;
  await fetch(`${SB_URL}/functions/v1/cj-api`, {
    method: 'POST',
    headers: { Authorization: `Bearer ${SRK}`, 'Content-Type': 'application/json' },
    body: JSON.stringify({ ...prox, fila: resto }),
  }).catch(() => {});
}

async function guardar(slug: string, tipo: string, termo: string | null, dados: unknown) {
  const { error } = await sb.from('cj_recolha').insert({ slug, tipo, termo, dados });
  if (error) throw new Error(`gravar:${error.message}`);
}

const corta = (s: unknown, n: number) => (typeof s === 'string' ? s.slice(0, n) : s ?? null);

function ficha(d: any) {
  return {
    pid: d.pid, sku: d.productSku, nome: d.productNameEn, categoria: d.categoryName,
    img: d.bigImage, imgs: Array.isArray(d.productImageSet) ? d.productImageSet.slice(0, 8) : d.productImageSet,
    preco_usd: d.sellPrice, peso_g: d.productWeight, peso_pacote_g: d.packingWeight,
    material: d.materialNameEn ?? d.materialName, embalagem: d.packingNameEn ?? d.packingName,
    tipo: d.productType, estado: d.status, listados: d.listedNum, entryCode: d.entryCode ?? null,
    descricao: corta(d.description, 4000),
    variantes: (d.variants ?? []).slice(0, 30).map((v: any) => ({
      vid: v.vid, sku: v.variantSku, chave: v.variantKey, nome: v.variantNameEn,
      preco_usd: v.variantSellPrice, peso_g: v.variantWeight, img: v.variantImage,
      stock: (v.inventories ?? []).map((i: any) => [i.countryCode, i.totalInventory, i.verifiedWarehouse ?? null]),
    })),
  };
}

async function trabalhar(body: any) {
  const slug = String(body.slug ?? '');
  const acao = String(body.acao ?? '');
  try {
    if (acao === 'pesquisar') {
      const porTermo = Math.min(Math.max(Number(body.por_termo ?? 20), 1), 50);
      for (const termo of (body.termos ?? []).slice(0, 40)) {
        const q = new URLSearchParams({ keyWord: String(termo), page: '1', size: String(porTermo) });
        const d = await cj(`/product/listV2?${q}`);
        const lista = (d?.content ?? []).flatMap((c: any) => c?.productList ?? []);
        await guardar(slug, 'api_lista', String(termo), { total: d?.totalRecords ?? null, produtos: lista });
      }
    } else if (acao === 'detalhes') {
      let lote: unknown[] = [];
      for (const pid of (body.pids ?? []).slice(0, 120)) {
        const d = await cj(`/product/query?${new URLSearchParams({ pid: String(pid) })}`);
        if (d) lote.push(ficha(d));
        if (lote.length >= 20) { await guardar(slug, 'api_ficha', null, lote); lote = []; }
      }
      if (lote.length) await guardar(slug, 'api_ficha', null, lote);
    } else if (acao === 'portes') {
      const out: unknown[] = [];
      for (const it of (body.itens ?? []).slice(0, 120)) {
        const d = await cj('/logistic/freightCalculate', {
          method: 'POST',
          body: JSON.stringify({ startCountryCode: it.de ?? 'CN', endCountryCode: 'PT', products: [{ quantity: 1, vid: it.vid }] }),
        });
        out.push({ vid: it.vid, de: it.de ?? 'CN', opcoes: (d ?? []).map((o: any) => [o.logisticName, o.logisticPrice, o.logisticAging]) });
      }
      if (out.length) await guardar(slug, 'api_portes', null, out);
    }
    await guardar(slug || 'cj-api', 'api_fim', acao, { ok: true });
  } catch (e) {
    const msg = String((e as Error)?.message ?? e).slice(0, 300);
    await gravarEstado({ ultimo_erro: msg });
    await guardar(slug || 'cj-api', 'api_erro', acao, { erro: msg });
    if (msg.startsWith('limite_diario') || msg.startsWith('sem_chave') || msg.startsWith('token_recusado')) return;
  }
  await seguinte(body);
}

Deno.serve(async (req) => {
  if (req.method !== 'POST') return resp(405, { erro: 'metodo' });
  // 23/12/2026: qualquer chave secreta do servidor (nova ou legada confirmada), não só a "default"
  if (!(await chamadaDoServidor(req))) return resp(403, { erro: 'so_servidor' });
  const body = await req.json().catch(() => ({}));
  const acao = String(body?.acao ?? '');
  if (acao === 'estado') {
    try {
      await token();
      const e = await lerEstado();
      return resp(200, { ok: true, dia: e.dia, pedidos: e.pedidos, token_ate: e.token_expira });
    } catch (e) {
      return resp(200, { ok: false, erro: String((e as Error)?.message ?? e).slice(0, 200) });
    }
  }
  if (!['pesquisar', 'detalhes', 'portes'].includes(acao)) return resp(400, { erro: 'acao' });
  if (!/^[a-z0-9-]{3,40}$/.test(String(body?.slug ?? ''))) return resp(400, { erro: 'slug' });
  // @ts-ignore EdgeRuntime existe no runtime da Supabase
  EdgeRuntime.waitUntil(trabalhar(body));
  return resp(202, { ok: true, acao });
});
