// whatsapp-cloud-webhook/logica.ts — partes puras (sem rede nem base), testadas em logica_test.ts.
// Fase B (20/12/2026): o número da Bora passa para a API oficial da Meta (Cloud API), ligação direta e grátis.

export interface MsgEntrada {
  msg_id: string;
  numero: string;
  tipo: string;
  texto: string;
  ts: string | null;
  nome: string | null;
  media_id: string | null;
}

export interface EstadoSaida {
  msg_id: string;
  estado: string;
  erro: string | null;
}

const enc = new TextEncoder();

function hex(b: ArrayBuffer): string {
  return [...new Uint8Array(b)].map((x) => x.toString(16).padStart(2, '0')).join('');
}

/** X-Hub-Signature-256 = "sha256=" + HMAC-SHA256(corpo cru, segredo da app). Sem segredo ou sem cabeçalho: falso. */
export async function assinaturaValida(corpo: string, cabecalho: string | null, segredo: string): Promise<boolean> {
  if (!segredo || !cabecalho || !cabecalho.startsWith('sha256=')) return false;
  const chave = await crypto.subtle.importKey('raw', enc.encode(segredo), { name: 'HMAC', hash: 'SHA-256' }, false, ['sign']);
  const esperado = hex(await crypto.subtle.sign('HMAC', chave, enc.encode(corpo)));
  const recebido = cabecalho.slice(7).toLowerCase();
  if (recebido.length !== esperado.length) return false;
  let dif = 0;
  for (let i = 0; i < esperado.length; i++) dif |= esperado.charCodeAt(i) ^ recebido.charCodeAt(i);
  return dif === 0;
}

/** O texto que o cérebro lê. As marcas entre [ ] são as mesmas da extensão do PC (o cérebro já as conhece). */
// deno-lint-ignore no-explicit-any
export function textoDaMensagem(m: any): { tipo: string; texto: string; media_id: string | null } {
  const t = String(m?.type ?? '');
  if (t === 'text') return { tipo: 'texto', texto: String(m.text?.body ?? ''), media_id: null };
  if (t === 'interactive') {
    const r = m.interactive?.button_reply ?? m.interactive?.list_reply ?? {};
    return { tipo: 'texto', texto: String(r.title ?? r.id ?? ''), media_id: null };
  }
  if (t === 'button') return { tipo: 'texto', texto: String(m.button?.text ?? m.button?.payload ?? ''), media_id: null };
  if (t === 'audio') return { tipo: 'audio', texto: '[a pessoa mandou uma nota de voz]', media_id: m.audio?.id ?? null };
  if (t === 'location') {
    const l = m.location ?? {};
    return { tipo: 'texto', texto: `[localização: ${l.latitude}, ${l.longitude}${l.address ? ' — ' + l.address : ''}]`, media_id: null };
  }
  if (t === 'image' || t === 'video' || t === 'document' || t === 'sticker') {
    const legenda = m[t]?.caption;
    return { tipo: t === 'image' ? 'imagem' : t, texto: legenda ? String(legenda) : `[mensagem sem texto: ${t}]`, media_id: m[t]?.id ?? null };
  }
  return { tipo: 'desconhecido', texto: `[mensagem sem texto: ${t || 'desconhecida'}]`, media_id: null };
}

/** Mensagens recebidas e estados das nossas (sent/delivered/read/failed) de um aviso da Meta. Grupos: fora. */
// deno-lint-ignore no-explicit-any
export function lerAviso(aviso: any): { mensagens: MsgEntrada[]; estados: EstadoSaida[] } {
  const mensagens: MsgEntrada[] = [];
  const estados: EstadoSaida[] = [];
  if (aviso?.object !== 'whatsapp_business_account') return { mensagens, estados };
  for (const entry of aviso.entry ?? []) {
    for (const ch of entry.changes ?? []) {
      if (ch.field !== 'messages') continue;
      const v = ch.value ?? {};
      const nomes = new Map<string, string>();
      for (const c of v.contacts ?? []) if (c?.wa_id) nomes.set(String(c.wa_id), String(c.profile?.name ?? ''));
      for (const m of v.messages ?? []) {
        if (!m?.id || !m?.from || m.group_id) continue;          // regra: nunca responder em grupos
        const { tipo, texto, media_id } = textoDaMensagem(m);
        const ts = m.timestamp ? new Date(Number(m.timestamp) * 1000).toISOString() : null;
        mensagens.push({ msg_id: String(m.id), numero: String(m.from).replace(/\D/g, ''), tipo, texto: texto.slice(0, 2000), ts, nome: nomes.get(String(m.from)) || null, media_id });
      }
      for (const s of v.statuses ?? []) {
        if (!s?.id || !s?.status) continue;
        const e = s.errors?.[0];
        estados.push({ msg_id: String(s.id), estado: String(s.status), erro: e ? `${e.code ?? ''} ${e.title ?? e.message ?? ''}`.trim() : null });
      }
    }
  }
  return { mensagens, estados };
}

/** A Meta aceita até 4096 caracteres por texto; partimos nas mudanças de parágrafo. */
export function partirTexto(t: string, max = 4000): string[] {
  const s = String(t ?? '').trim();
  if (!s) return [];
  if (s.length <= max) return [s];
  const out: string[] = [];
  let resto = s;
  while (resto.length > max) {
    let corte = resto.lastIndexOf('\n', max);
    if (corte < max / 2) corte = resto.lastIndexOf(' ', max);
    if (corte < max / 2) corte = max;
    out.push(resto.slice(0, corte).trim());
    resto = resto.slice(corte).trim();
  }
  if (resto) out.push(resto);
  return out;
}

export function corpoTexto(numero: string, texto: string) {
  return { messaging_product: 'whatsapp', recipient_type: 'individual', to: numero.replace(/\D/g, ''), type: 'text', text: { preview_url: true, body: texto } };
}

/** Alarme do contador (ADENDO 19:45): 1000 mensagens de serviço por mês; avisa aos 800 e depois de 50 em 50. */
export function alarmeDoContador(n: number): boolean {
  return n >= 800 && (n - 800) % 50 === 0;
}
