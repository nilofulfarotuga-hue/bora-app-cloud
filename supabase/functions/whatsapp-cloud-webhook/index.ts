// whatsapp-cloud-webhook — o número da Bora pela API oficial da Meta (Cloud API). Fase B, 20/12/2026.
//
// GET  ?hub.mode=subscribe&hub.verify_token=…&hub.challenge=…   → a Meta confirma o endereço (WA_CLOUD_VERIFY_TOKEN)
// POST (aviso da Meta, com X-Hub-Signature-256)                    → guarda cada mensagem em whatsapp_messages
//      (porta 'cloud-api', entrega_estado 'por_responder'); o cérebro do PC (cerebro/cloud_api.py) responde.
//      Estados das nossas (sent/delivered/read/failed) atualizam a linha de saída. Sem assinatura certa: 401.
// POST /enviar {numero, textos[], decisao?, modelo?, teste?}       → só o servidor (chave secreta). Manda pela Meta
//      e grava a saída. Conta as mensagens do mês e avisa o porteiro aos 800 (o grátis é 1000 de serviço).
//
// Segredos (nunca no repo): META_APP_SECRET, WA_CLOUD_VERIFY_TOKEN, WA_CLOUD_TOKEN, WA_CLOUD_PHONE_ID.
// Modelos de marketing são pagos: esta função só manda texto livre dentro da janela de 24 h (serviço, grátis).

import { createClient } from 'https://esm.sh/@supabase/supabase-js@2';
import { secretKey } from '../_shared/keys.ts';
import { chamadaDoServidor } from '../_shared/chaves.ts';
import * as L from './logica.ts';

const GRAPH = 'https://graph.facebook.com/v23.0';
const supabaseUrl = Deno.env.get('SUPABASE_URL') ?? '';

function json(status: number, corpo: unknown) {
  return new Response(JSON.stringify(corpo), { status, headers: { 'Content-Type': 'application/json' } });
}

// deno-lint-ignore no-explicit-any
type Db = any;

async function guardarEntradas(db: Db, msgs: L.MsgEntrada[]) {
  if (!msgs.length) return 0;
  // A Meta repete avisos: o msg_id (wamid) decide se já a temos.
  const { data: ja } = await db.from('whatsapp_messages').select('msg_id').in('msg_id', msgs.map((m) => m.msg_id));
  const vistos = new Set((ja ?? []).map((r: { msg_id: string }) => r.msg_id));
  const novas = msgs.filter((m) => !vistos.has(m.msg_id)).map((m) => ({
    msg_id: m.msg_id, numero: m.numero, direcao: 'entrada', porta: 'cloud-api', tipo: m.tipo, texto: m.texto,
    media_url: m.media_id ? `wa-media:${m.media_id}` : null, ts_whatsapp: m.ts, entrega_estado: 'por_responder',
  }));
  if (novas.length) {
    const { error } = await db.from('whatsapp_messages').insert(novas);
    if (error) throw new Error('guardar entradas: ' + error.message);
  }
  return novas.length;
}

async function atualizarEstados(db: Db, estados: L.EstadoSaida[]) {
  for (const e of estados) {
    const patch: Record<string, unknown> = { entrega_estado: e.estado };
    if (e.estado === 'failed') patch.entrega_erro = (e.erro ?? 'falhou').slice(0, 200);
    await db.from('whatsapp_messages').update(patch).eq('msg_id_saida', e.msg_id).eq('porta', 'cloud-api');
  }
}

async function usoDoMes(db: Db): Promise<number> {
  const inicio = new Date();
  inicio.setUTCDate(1);
  inicio.setUTCHours(0, 0, 0, 0);
  const { count } = await db.from('whatsapp_messages').select('id', { count: 'exact', head: true })
    .eq('porta', 'cloud-api').eq('direcao', 'saida').eq('enviada', true).gte('created_at', inicio.toISOString());
  return count ?? 0;
}

// deno-lint-ignore no-explicit-any
async function enviar(db: Db, d: any) {
  const numero = String(d.numero ?? '').replace(/\D/g, '');
  const textos: string[] = (Array.isArray(d.textos) ? d.textos : [d.texto]).flatMap((t: string) => L.partirTexto(t));
  if (!numero || !textos.length) return json(400, { ok: false, erro: 'falta numero ou texto' });
  const token = Deno.env.get('WA_CLOUD_TOKEN') ?? '';
  const phoneId = Deno.env.get('WA_CLOUD_PHONE_ID') ?? '';
  const teste = !!d.teste || !token || !phoneId;
  const ids: (string | null)[] = [];
  for (const texto of textos) {
    let wamid: string | null = null;
    let erro: string | null = null;
    if (!teste) {
      const r = await fetch(`${GRAPH}/${phoneId}/messages`, {
        method: 'POST', headers: { Authorization: `Bearer ${token}`, 'Content-Type': 'application/json' },
        body: JSON.stringify(L.corpoTexto(numero, texto)),
      });
      const j = await r.json().catch(() => ({}));
      wamid = j?.messages?.[0]?.id ?? null;
      if (!r.ok || !wamid) erro = `${r.status} ${j?.error?.message ?? 'sem id'}`.slice(0, 200);
    }
    ids.push(wamid);
    await db.from('whatsapp_messages').insert({
      numero, direcao: 'saida', porta: teste ? 'prova' : 'cloud-api', tipo: 'texto', texto: texto.slice(0, 4000),
      decisao: d.decisao ?? null, modelo: d.modelo ?? null, enviada: !teste && !erro,
      enviada_em: !teste && !erro ? new Date().toISOString() : null, msg_id_saida: wamid,
      entrega_estado: teste ? 'prova' : erro ? 'falhou' : 'enviada', entrega_erro: erro,
    });
    if (erro) return json(502, { ok: false, erro, ids });
  }
  if (!teste) {
    const n = await usoDoMes(db);
    if (L.alarmeDoContador(n)) {
      await db.from('porteiro_entrada').insert({
        origem: 'whatsapp-cloud', nivel: 'RESULTADO',
        texto: `WhatsApp oficial: já vão ${n} mensagens este mês (as grátis são 1000). Mensagens de marketing são pagas e não saem sem o teu "autorizo".`,
      });
    }
  }
  return json(200, { ok: true, teste, ids });
}

Deno.serve(async (req: Request) => {
  const url = new URL(req.url);
  if (req.method === 'GET') {
    const verify = Deno.env.get('WA_CLOUD_VERIFY_TOKEN') ?? '';
    if (verify && url.searchParams.get('hub.mode') === 'subscribe' && url.searchParams.get('hub.verify_token') === verify) {
      return new Response(url.searchParams.get('hub.challenge') ?? '', { status: 200 });
    }
    return new Response('não', { status: 403 });
  }
  if (req.method !== 'POST') return new Response('método', { status: 405 });
  const db = createClient(supabaseUrl, secretKey(), { auth: { persistSession: false } });

  if (url.pathname.endsWith('/enviar')) {
    if (!(await chamadaDoServidor(req))) return json(401, { ok: false, erro: 'só o servidor' });
    return await enviar(db, await req.json().catch(() => ({})));
  }

  const segredo = Deno.env.get('META_APP_SECRET') ?? '';
  if (!segredo) return json(503, { ok: false, erro: 'META_APP_SECRET por configurar' });   // nunca aceitar sem assinatura
  const corpo = await req.text();
  if (!(await L.assinaturaValida(corpo, req.headers.get('x-hub-signature-256'), segredo))) {
    return json(401, { ok: false, erro: 'assinatura' });
  }
  let aviso: unknown;
  try { aviso = JSON.parse(corpo); } catch { return json(400, { ok: false, erro: 'json' }); }
  const { mensagens, estados } = L.lerAviso(aviso);
  try {
    const novas = await guardarEntradas(db, mensagens);
    await atualizarEstados(db, estados);
    return json(200, { ok: true, novas, estados: estados.length });
  } catch (e) {
    console.error('whatsapp-cloud-webhook', String(e));
    return json(500, { ok: false });            // a Meta volta a tentar; o msg_id evita duplicados
  }
});
