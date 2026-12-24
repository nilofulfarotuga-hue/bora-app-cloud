// redes-bora (22/12/2026): o robô do Facebook e do Instagram da Bora a correr no servidor, sem PC nem VPS.
// Lê pela API da Meta (só a NOSSA página e o NOSSO Instagram), pergunta ao cérebro voz-cerebro (canal "facebook") e responde.
// Mesma tabela do painel (redes_bora_mensagens) e mesmas definições (voz_redes_*) do ferramentas/robo-facebook.
// Comentários em GRUPOS não passam por aqui (a Meta fechou essa API em 2024): continuam na extensão do PC.
// Só o servidor a chama (chave secreta no cabeçalho apikey).
// POST {acao:'ver'} só lê: permissões e o que cada canal consegue. POST {acao:'ronda'} lê e responde. {acao:'ronda', ensaio:true} não publica.
// Nunca devolve nem regista a chave da Meta.
const GRAPH = 'https://graph.facebook.com/v23.0';
const PAGINA = '1230974540107256';           // Bora App Guarda
const INSTAGRAM = '17841436418223926';       // boraappbora
const IG_NOME = 'boraappbora';
const FLUXO = 'redes-bora';
const TABELA = 'redes_bora_mensagens';
const PORTA = 'api-vps';                     // a tabela só conhece api-vps, navegador-pc e painel: esta é a porta da API
const RESPONDE_ATE_H = 12;                   // mais velho do que isto fica como histórico
const MAX_RONDA = 4;
const LIMITE = [4, 17, 32, 613, 80001, 80006];
const PERMISSAO = [3, 10, 200, 230, 551];
// deno-lint-ignore no-explicit-any
type J = any;
export type Item = { canal: string; id_externo: string; fio: string; autor?: string; autor_id?: string; texto: string; link?: string; publicacao?: string; recebido_em?: string; detalhe?: J };

const URL_SB = Deno.env.get('SUPABASE_URL') ?? '';
function chaves(): string[] {
  let c: string[] = [];
  try { c = ((d) => [d['backend_2026_12_23'], ...Object.values(d)])(JSON.parse(Deno.env.get('SUPABASE_SECRET_KEYS') ?? '{}') as Record<string, string>); /* chave de servidor nova primeiro (24/12/2026) */ } catch { /* fica vazio */ }
  c.push(Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') ?? '');
  return c.filter((v) => typeof v === 'string' && v.length > 20);
}
function json(status: number, corpo: unknown) {
  return new Response(JSON.stringify(corpo), { status, headers: { 'Content-Type': 'application/json' } });
}
async function resumo(t: string) { return new Uint8Array(await crypto.subtle.digest('SHA-256', new TextEncoder().encode(t))); }
async function iguais(a: string, b: string) {
  if (!a || !b) return false;
  const [x, y] = await Promise.all([resumo(a), resumo(b)]);
  let dif = 0;
  for (let i = 0; i < x.length; i++) dif |= x[i] ^ y[i];
  return dif === 0;
}
async function sb(metodo: string, caminho: string, corpo?: unknown, prefer = 'return=representation', ms = 20000): Promise<J> {
  const k = chaves()[0];
  const r = await fetch(URL_SB + caminho, {
    method: metodo, headers: { apikey: k, Authorization: `Bearer ${k}`, 'Content-Type': 'application/json', Prefer: prefer },
    body: corpo === undefined ? undefined : JSON.stringify(corpo), signal: AbortSignal.timeout(ms),
  });
  const t = await r.text();
  if (!r.ok) throw new Error(`${metodo} ${caminho.split('?')[0]} ${r.status} ${t.slice(0, 200)}`);
  return t ? JSON.parse(t) : null;
}
const registo = (passo: string, estado: string, detalhe: string) =>
  sb('POST', '/rest/v1/e2e_log', { fluxo: FLUXO, passo, estado, detalhe: detalhe.slice(0, 3000), device: 'edge' }, 'return=minimal').catch(() => {});
const avisar = (texto: string) =>
  sb('POST', '/rest/v1/porteiro_entrada', { origem: 'robo-facebook', nivel: 'URGENTE', texto: texto.slice(0, 3900) }, 'return=minimal').catch(() => {});

class ErroMeta extends Error {
  constructor(public estado: number, public codigo: number, m: string) { super(`Meta ${estado} código ${codigo}: ${m}`.slice(0, 300)); }
}
async function meta(token: string, metodo: string, caminho: string, params: Record<string, string> = {}): Promise<J> {
  const p = new URLSearchParams(params);
  const r = await fetch(`${GRAPH}/${caminho}${metodo === 'GET' && p.size ? `?${p}` : ''}`, {
    method: metodo, headers: { Authorization: `Bearer ${token}` }, body: metodo === 'GET' ? undefined : p, signal: AbortSignal.timeout(20000),
  });
  const j = await r.json().catch(() => ({}));
  if (!r.ok || j?.error) throw new ErroMeta(r.status, Number(j?.error?.code ?? 0), String(j?.error?.message ?? 'sem resposta'));
  return j;
}

// ---------------------------------------------------------------- leitura
export function deConversas(j: J, canal: string): Item[] {
  const nossos = [PAGINA, INSTAGRAM];
  const nossa = (m: J) => nossos.includes(String(m?.from?.id ?? '')) || m?.from?.username === IG_NOME;
  const fora: Item[] = [];
  for (const c of j?.data ?? []) {
    const ms: J[] = c?.messages?.data ?? [];       // a mais recente primeiro
    if (!ms.length || nossa(ms[0])) continue;       // já respondida (à mão ou pelo robô)
    const n = ms.findIndex(nossa);
    const seguidas = (n < 0 ? ms : ms.slice(0, n)).reverse();
    const texto = seguidas.map((m) => String(m.message ?? '').trim() || (m.attachments?.data?.length ? '[a pessoa enviou uma imagem, áudio ou ficheiro que não consegues abrir]' : '')).filter(Boolean).join('\n');
    const de = ms[0].from ?? {};
    const antes = (n < 0 ? [] : ms.slice(n)).reverse().map((m: J) => [nossa(m) ? 'assistant' : 'user', String(m.message ?? '').trim()]).filter((x: string[]) => x[1]);
    fora.push({
      canal, id_externo: String(ms[0].id), autor: de.name ?? de.username, autor_id: de.id, texto,
      link: String(c.link ?? '').startsWith('/') ? `https://business.facebook.com${c.link}` : c.link, recebido_em: ms[0].created_time,
      fio: `${canal}:${c.id}`, detalhe: { conversa_meta: c.id, psid: de.id, antes },
    });
  }
  return fora;
}
export function deComentariosPagina(j: J): Item[] {
  const fora: Item[] = [];
  for (const p of j?.data ?? []) for (const c of p?.comments?.data ?? []) {
    if (c?.from?.id === PAGINA) continue;
    if ((c?.comments?.data ?? []).some((x: J) => x?.from?.id === PAGINA)) continue;
    fora.push({ canal: 'facebook_comentario', id_externo: c.id, autor: c.from?.name, autor_id: c.from?.id, texto: c.message ?? '', link: c.permalink_url ?? p.permalink_url,
      publicacao: String(p.message ?? '').slice(0, 500), recebido_em: c.created_time, fio: `facebook_comentario:${p.id}:${String(c.from?.id ?? c.id).slice(0, 80)}` });
  }
  return fora;
}
export function deComentariosInstagram(j: J): Item[] {
  const fora: Item[] = [];
  for (const p of j?.data ?? []) for (const c of p?.comments?.data ?? []) {
    if (c?.username === IG_NOME || (c?.replies?.data ?? []).some((x: J) => x?.username === IG_NOME)) continue;
    fora.push({ canal: 'instagram_comentario', id_externo: c.id, autor: c.username, autor_id: c.from?.id, texto: c.text ?? '', link: p.permalink,
      publicacao: String(p.caption ?? '').slice(0, 500), recebido_em: c.timestamp, fio: `instagram_comentario:${p.id}:${String(c.username ?? c.id).slice(0, 80)}` });
  }
  return fora;
}
const MSG = 'id,link,updated_time,messages.limit(12){id,from,message,created_time,attachments}';
const LER: Record<string, (t: string) => Promise<Item[]>> = {
  facebook_messenger: async (t) => deConversas(await meta(t, 'GET', `${PAGINA}/conversations`, { platform: 'messenger', limit: '15', fields: MSG }), 'facebook_messenger'),
  instagram_dm: async (t) => deConversas(await meta(t, 'GET', `${PAGINA}/conversations`, { platform: 'instagram', limit: '10', fields: MSG }), 'instagram_dm'),
  facebook_comentario: async (t) => deComentariosPagina(await meta(t, 'GET', `${PAGINA}/feed`, { limit: '10',
    fields: 'id,message,permalink_url,comments.limit(50).order(reverse_chronological){id,from,message,created_time,permalink_url,comments.limit(25){from}}' })),
  instagram_comentario: async (t) => deComentariosInstagram(await meta(t, 'GET', `${INSTAGRAM}/media`, { limit: '10',
    fields: 'id,caption,permalink,comments.limit(50){id,text,username,timestamp,from,replies{username}}' })),
};

// ---------------------------------------------------------------- resposta
const SPAM = /(ganh[ea]r?|fa[cç]a|lucr\w+)\s.{0,20}(dinheiro|€|euros?)\s.{0,30}(casa|dia|semana)|bitcoin|cripto|forex|investimento garantido|t\.me\/|bit\.ly|onlyfans/i;
const ALHEIO = /https?:\/\/(?!([\w-]+\.)*(boraguarda\.com|facebook\.com|fb\.com|instagram\.com|wa\.me\/351937501673))\S+/i;
export const eSpam = (t: string) => SPAM.test(t) || ALHEIO.test(t);
export function limpar(t: unknown): string {
  let s = String(t ?? '');
  const m = s.match(/<response>([\s\S]*?)<\/response>/i);
  if (m) s = m[1];
  return s.replace(/<\/?(?:response|thinking|answer)>/gi, '').trim();
}
const mudar = (id: number, v: J, so = '') => sb('PATCH', `/rest/v1/${TABELA}?id=eq.${id}${so}`, v);

async function publicar(t: string, canal: string, alvo: string, psid: string, texto: string): Promise<string> {
  if (canal === 'facebook_comentario') return (await meta(t, 'POST', `${alvo}/comments`, { message: texto })).id;
  if (canal === 'instagram_comentario') return (await meta(t, 'POST', `${alvo}/replies`, { message: texto })).id;
  if (!psid) throw new Error('sem id da pessoa');
  return (await meta(t, 'POST', `${PAGINA}/messages`, { recipient: JSON.stringify({ id: psid }), messaging_type: 'RESPONSE', message: JSON.stringify({ text: texto.slice(0, canal === 'instagram_dm' ? 950 : 1900) }) })).message_id;
}

async function ronda(t: string, ensaio: boolean) {
  const defs: Record<string, J> = {};
  for (const d of await sb('GET', '/rest/v1/voz_definicoes?select=key,value&key=like.voz_redes_*')) defs[d.key] = d.value;
  const pausas: Record<string, number> = { ...(defs.voz_redes_pausas ?? {}) };
  const r = { lidos: 0, novos: 0, historico: 0, enviados: 0, ignorados: 0, erros: [] as string[], canais: {} as Record<string, string>, amostra: [] as J[] };
  if ((pausas.tudo ?? 0) > Date.now()) return { ...r, parado: new Date(pausas.tudo).toISOString() };
  if (defs.voz_redes_robo_ligado === false) return { ...r, parado: 'desligado no painel' };
  let mexeu = false;
  const pausar = (canal: string, e: unknown) => {
    const c = e instanceof ErroMeta ? e.codigo : 0;
    r.erros.push(`${canal}: ${String((e as Error)?.message ?? e).slice(0, 200)}`);
    if (!(e instanceof ErroMeta)) return;
    if (c === 190) pausas.tudo = Date.now() + 6 * 3600_000;
    else if (LIMITE.includes(c)) pausas.tudo = Date.now() + 3600_000;
    else pausas[canal] = Date.now() + (PERMISSAO.includes(c) ? 6 * 3600_000 : 600_000);
    mexeu = true;
  };
  const minuto = new Date().getUTCMinutes();
  const itens: Item[] = [];
  for (const canal of Object.keys(LER)) {
    if (defs.voz_redes_canais?.[canal] === false) { r.canais[canal] = 'desligado'; continue; }
    if (!ensaio && canal.endsWith('comentario') && minuto % 3) continue;   // comentários de 3 em 3 min
    if ((pausas[canal] ?? 0) > Date.now()) { r.canais[canal] = 'em pausa'; continue; }
    try { const l = await LER[canal](t); r.canais[canal] = `ok ${l.length}`; itens.push(...l); } catch (e) { r.canais[canal] = 'erro'; pausar(canal, e); if ((pausas.tudo ?? 0) > Date.now()) break; }
  }
  r.lidos = itens.length;
  if (itens.length && !((pausas.tudo ?? 0) > Date.now())) {
    const ids = itens.map((i) => `"${i.id_externo.replace(/"/g, '')}"`).join(',');
    const ja = new Set((await sb('GET', `/rest/v1/${TABELA}?select=canal,id_externo&direcao=eq.entrada&id_externo=in.(${encodeURIComponent(ids)})`)).map((x: J) => `${x.canal}|${x.id_externo}`));
    const novos = itens.filter((i) => !ja.has(`${i.canal}|${i.id_externo}`)).sort((a, b) => String(a.recebido_em).localeCompare(String(b.recebido_em)));
    if (ensaio) {
      r.amostra = novos.map((i) => ({ canal: i.canal, em: i.recebido_em, horas: Math.round((Date.now() - Date.parse(String(i.recebido_em))) / 36e5), texto: i.texto.slice(0, 80) })).slice(0, 25);
      return r;
    }
    let feitos = 0;
    for (const i of novos) {
      const velho = Date.now() - Date.parse(String(i.recebido_em).replace(/\+0000$/, 'Z')) > RESPONDE_ATE_H * 3600_000;
      if (!velho && feitos >= MAX_RONDA) break;                            // fica para a ronda seguinte
      const { antes, ...det } = i.detalhe ?? {};
      const estado = velho ? 'base' : !i.texto.trim() ? 'ignorado' : eSpam(i.texto) ? 'spam' : 'a-responder';
      const l = await sb('POST', `/rest/v1/${TABELA}`, { canal: i.canal, direcao: 'entrada', fio: i.fio.slice(0, 400), id_externo: i.id_externo, autor: i.autor ?? null, autor_id: i.autor_id ?? null,
        texto: i.texto.slice(0, 8000), link: i.link ?? null, publicacao: i.publicacao || null, recebido_em: i.recebido_em, quem: 'cliente', porta: PORTA, estado, detalhe: det }).catch((e) => { if (/ 409 /.test(String(e))) return []; throw e; });
      if (!l?.length) continue;                                             // outra ronda já a apanhou
      if (velho) { r.historico++; continue; }
      if (estado !== 'a-responder') { r.ignorados++; continue; }
      r.novos++; feitos++;
      const eid = l[0].id;
      const desde = new Date(Date.now() - 3600_000).toISOString();
      const teto = (await sb('GET', `/rest/v1/${TABELA}?select=id&canal=eq.${i.canal}&direcao=eq.saida&quem=eq.robo&criado_em=gte.${desde}`)).length >= Number(defs.voz_redes_teto_hora ?? 20);
      if (teto) { await mudar(eid, { estado: 'escalado', erro: 'teto por hora' }); await avisar(`📘 Facebook/Instagram: passou do máximo de respostas por hora. Ficou por responder ${i.autor ?? 'sem nome'}: «${i.texto.slice(0, 300)}»\n${i.link ?? ''}`); continue; }
      let saida = 0;
      try {
        const msgs: J[] = [];
        for (const [role, content] of [...(antes ?? []), ['user', i.texto]]) {
          if (msgs.length && msgs[msgs.length - 1].role === role) msgs[msgs.length - 1].content += `\n${content}`; else msgs.push({ role, content });
        }
        while (msgs[0]?.role !== 'user') msgs.shift();
        const c = await sb('POST', '/functions/v1/voz-cerebro', { op: 'responder', dados: { canal: 'facebook', canal_rede: i.canal, conversa: i.fio, autor: i.autor, autor_id: i.autor_id, link: i.link,
          publicacao: i.publicacao, mensagem_id: String(eid), teste: false, mensagens: msgs.slice(-13) } }, 'return=representation', 60000);
        const texto = limpar(c?.texto);
        const motor = `voz-cerebro:${c?.motor ?? ''}`;
        if (/^\W*IGNORAR\W*$/i.test(texto)) { await mudar(eid, { estado: 'ignorado', motor }); r.ignorados++; continue; }
        if (!texto) throw new Error(`cérebro sem texto ${String(c?.erro ?? '').slice(0, 150)}`);
        const s = await sb('POST', `/rest/v1/${TABELA}`, { canal: i.canal, direcao: 'saida', fio: i.fio.slice(0, 400), texto: texto.slice(0, 8000), link: i.link ?? null, autor: i.autor ?? null, autor_id: i.autor_id ?? null,
          resposta_a: eid, quem: 'robo', porta: PORTA, motor, estado: 'enviado', detalhe: { escalado: !!c?.escalado, custo_usd: c?.custo_usd } });
        saida = s[0].id;
        const mid = await publicar(t, i.canal, i.id_externo, String(det.psid ?? ''), texto);
        const agora = new Date().toISOString();
        await mudar(saida, { estado: 'confirmado', id_externo: mid, enviado_em: agora, confirmado_em: agora });   // a Meta devolveu o id do que ficou publicado
        await mudar(eid, { estado: c?.escalado ? 'escalado' : 'respondido', motor });
        r.enviados++;
      } catch (e) {
        const m = String((e as Error)?.message ?? e).slice(0, 300);
        if (saida) await mudar(saida, { estado: 'erro', erro: m }).catch(() => {});
        await mudar(eid, { estado: 'erro', erro: m }).catch(() => {});
        pausar(i.canal, e);
        await avisar(`📘 Facebook/Instagram: não consegui responder a ${i.autor ?? 'sem nome'}: «${i.texto.slice(0, 300)}»\n${i.link ?? ''}\nMotivo: ${m}`);
        if ((pausas.tudo ?? 0) > Date.now() || (pausas[i.canal] ?? 0) > Date.now()) break;
      }
    }
  }
  // O que o Danilo escreveu no painel para estas conversas.
  if (!((pausas.tudo ?? 0) > Date.now())) {
    for (const s of await sb('GET', `/rest/v1/${TABELA}?select=*&direcao=eq.saida&quem=eq.equipa&porta=eq.${PORTA}&estado=eq.pendente-envio&teste=eq.false&order=id.asc&limit=5`)) {
      if (!LER[s.canal] || (pausas[s.canal] ?? 0) > Date.now()) continue;
      if (!(await mudar(s.id, { estado: 'enviado' }, '&estado=eq.pendente-envio')).length) continue;
      const ent = (await sb('GET', `/rest/v1/${TABELA}?select=*&direcao=eq.entrada&${s.resposta_a ? `id=eq.${s.resposta_a}` : `fio=eq.${encodeURIComponent(s.fio)}`}&order=id.desc&limit=1`))[0];
      try {
        const mid = await publicar(t, s.canal, ent?.id_externo ?? '', String(ent?.detalhe?.psid ?? s.autor_id ?? ''), s.texto);
        const agora = new Date().toISOString();
        await mudar(s.id, { estado: 'confirmado', id_externo: mid, enviado_em: agora, confirmado_em: agora });
        if (ent) await mudar(ent.id, { estado: 'respondido' });
        r.enviados++;
      } catch (e) { await mudar(s.id, { estado: 'erro', erro: String(e).slice(0, 300) }); pausar(s.canal, e); }
    }
  }
  if (mexeu) await sb('POST', '/rest/v1/voz_definicoes?on_conflict=key', { key: 'voz_redes_pausas', value: pausas, category: 'robo_facebook', description: 'Pausas automáticas do robô das redes quando a Meta recusa (escrito pelo robô).' }, 'resolution=merge-duplicates,return=minimal');
  if (r.novos || r.enviados || r.historico || r.erros.length) await registo('ronda', r.erros.length ? 'erro' : 'ok', JSON.stringify({ ...r, amostra: undefined }));
  return r;
}

if (URL_SB) Deno.serve(async (req: Request) => {
  if (req.method !== 'POST') return json(405, { ok: false });
  const dada = req.headers.get('apikey') ?? '';
  let entra = false;
  for (const c of chaves()) if (await iguais(dada, c)) entra = true;
  if (!entra) return json(401, { ok: false, erro: 'só o servidor' });
  const d = await req.json().catch(() => ({}));
  const token = (Deno.env.get('META_REDES_TOKEN') ?? Deno.env.get('WA_CLOUD_TOKEN') ?? '').trim();
  if (!token) return json(503, { ok: false, erro: 'sem chave da Meta' });
  const deQuem = Deno.env.get('META_REDES_TOKEN') ? 'META_REDES_TOKEN' : 'WA_CLOUD_TOKEN';
  const dbg = d.acao === 'ver' ? await meta(token, 'GET', 'debug_token', { input_token: token }).then((x) => ({ app: x.data?.application, tipo: x.data?.type, valido: x.data?.is_valid, expira: x.data?.expires_at, permissoes: x.data?.scopes })).catch((e) => String(e.message)) : null;
  let pagina = '';
  try { pagina = (await meta(token, 'GET', PAGINA, { fields: 'access_token' })).access_token ?? ''; } catch (e) {
    if (d.acao !== 'ver') await registo('sem-acesso-a-pagina', 'erro', String((e as Error).message));
    return json(200, { ok: false, deQuem, chave: dbg, pagina: String((e as Error).message) });
  }
  if (!pagina) return json(200, { ok: false, deQuem, chave: dbg, pagina: 'a chave não dá acesso à página' });
  if (d.acao === 'ver') {
    const canais: Record<string, string> = {};
    for (const c of Object.keys(LER)) canais[c] = await LER[c](pagina).then((l) => `lê (${l.length} sem resposta)`).catch((e) => String(e.message));
    return json(200, { ok: true, deQuem, chave: dbg, canais });
  }
  if (d.acao !== 'ronda') return json(400, { ok: false, erro: 'acao: ver ou ronda' });
  try { return json(200, { ok: true, ...await ronda(pagina, d.ensaio === true) }); } catch (e) {
    await registo('ronda', 'erro', String((e as Error).message ?? e));
    return json(500, { ok: false, erro: String((e as Error).message ?? e).slice(0, 300) });
  }
});
