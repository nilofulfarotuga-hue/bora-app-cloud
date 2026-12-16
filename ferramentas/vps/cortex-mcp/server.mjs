#!/usr/bin/env node
// Cortex MCP server — a PONTE: Claude.ai <-> Hermes sobre o MESMO Cortex.
// MCP (JSON-RPC) sobre HTTP + OAuth 2.1 (PKCE + DCR) para o conector web do claude.ai.
// Mantém também auth por token estático (Claude Desktop/API). SÓ mexe no Cortex (.md).
// NUNCA DB / dinheiro / shell arbitrário. Zona 🔴 = recusa e manda propor. Dial cauteloso.
import http from 'node:http';
import fs from 'node:fs';
import path from 'node:path';
import crypto from 'node:crypto';
import { execFileSync } from 'node:child_process';

const PORT = parseInt(process.env.PORT || '4870', 10);
const BRAIN = process.env.CORTEX_BRAIN || '/brain/.claude/.ai/knowledge';
const TOKEN = process.env.CORTEX_TOKEN || '';                       // token estático (paralelo ao OAuth)
// 2.º token, escopo REDUZIDO — o Hermes (o 3.º sócio). Credencial PRÓPRIA dele, nunca a do admin.
// Vê o Córtex inteiro em LEITURA e tem exactamente UMA escrita: a caixa de entrada (cortex_reportar).
// NÃO alcança cortex_escrever / cortex_propor / cortex_nova_ordem / aprovar / rejeitar — ou seja,
// não consegue mexer no cérebro nem pôr nada na fila do loop. O buraco fechado a 2026-08-11 (a
// palavra-passe no /authorize) fica fechado: isto é um token separado, não uma segunda porta aberta.
const TOKEN_HERMES = process.env.CORTEX_TOKEN_HERMES || '';
const ISSUER = (process.env.CORTEX_ISSUER || 'https://cortex.srv1786862.hstgr.cloud').replace(/\/$/, '');
const WRITE_ENABLED = process.env.CORTEX_WRITE_ENABLED === 'true';  // dial: começa false
const GIT_PUSH = process.env.CORTEX_GIT_PUSH === 'true';
const LOG = path.join(BRAIN, 'log.md');
const PROPOSALS = path.join(BRAIN, 'inbox', '_reports', 'proposals.jsonl');
const RED = /dispatch|pricing|finalizepurchase|bora_tokens|stripe|\brls\b|wallet|ledger|refund|comiss|markup|service_fee/i;
const FILA = process.env.CORTEX_FILA || path.join(BRAIN.replace(/[\\/]\.claude[\\/]\.ai[\\/]knowledge$/, ''), 'orquestracao'); // fila do loop (o MESMO dir que a campainha inotify observa)
const RED_ORDER = /dispatch_engine|dispatch|pricing|finalizepurchase|bora_tokens|stripe|payment|webhook|wallet|ledger|refund|payout|comiss|commission|markup|service_fee|platform_settings|\brls\b|force.?push/i; // zona vermelha p/ ordens novas (>= cobertura do carteiro T3)

// ---- CAIXA DE ENTRADA do Hermes (id: hermes-reporte) ----
// PORQUE VIVE FORA DO /brain: o /brain é um clone git e o sync-brain.sh faz `git reset --hard`
// às 06:30. Um ficheiro TRACKED lá dentro perdia tudo o que o Hermes escrevesse durante a noite.
// Vive no volume /state (o mesmo do estado OAuth): 700, fora do git, sobrevive ao redeploy.
// Continua a ser lido pelo cortex_ler/cortex_buscar porque é acrescentado às raízes de leitura.
const REPORTE = process.env.CORTEX_REPORTE || '/state/hermes-reporte.md';
const REPORTE_ID = 'hermes-reporte';
const REPORTE_MAX = 20000; // ~20 KB: acima disto roda p/ arquivo (invariante do Cérebro: ficheiro < 24 KB)
const REPORTE_CABECA = `---
id: ${REPORTE_ID}
tipo: caixa-de-entrada
zona: verde
escopo: agente:hermes
estado: atual
---

# 📬 Caixa de entrada do Hermes — o que ele decidiu sozinho

> Escrita SÓ pelo Hermes, pela ferramenta \`cortex_reportar\` (token próprio, escopo reduzido).
> Cada entrada nasce **[POR REVER]**. A Claude.ai lê esta página no início de cada conversa e
> marca **[REVISTO]** com \`cortex_reporte_rever\`. Nada aqui é ordem nem dinheiro.

`;

// ---- OAuth state (memória; single-user) ----
const clients = new Map();   // client_id -> {redirect_uris:[]}
const codes = new Map();     // code -> {client_id, redirect_uri, challenge, exp}
const tokens = new Map();    // access_token -> {exp}
const refresh = new Map();   // refresh_token -> {exp}
const ACCESS_TTL = 2592000;  // 30d (era 3600=1h — causava "cai de hora em hora"; agora igual ao refresh)
const REFRESH_TTL = 2592000; // 30d

// ---- Persistência do estado OAuth (Parte 8 da missao sistema-redondo-2026-08-01) ----
// Problema: clients/tokens/refresh viviam SO em memoria. server.mjs esta baked na imagem
// (Dockerfile: COPY server.mjs), portanto qualquer deploy obriga a `docker build` + recriar o
// container -> o estado evaporava e o conector do claude.ai ficava deslogado a cada redeploy.
// Volume dedicado de proposito: /opt/data/.secrets esta montado READ-ONLY, e /brain e' um clone
// git (reset --hard de madrugada + risco de um `git add -A` alheio arrastar tokens para um commit).
// Falha a escrever = degrada para so-memoria; nunca derruba o servidor.
const STATE_FILE = process.env.CORTEX_OAUTH_STATE || '/state/oauth.json';
let stateDirty = false, stateTimer = null;
function loadState() {
  let raw; try { raw = fs.readFileSync(STATE_FILE, 'utf8'); } catch { return; }
  let d; try { d = JSON.parse(raw); } catch { console.error('[oauth] estado ilegivel — recomeco vazio'); return; }
  const t = now(); let nc = 0, nt = 0, nr = 0;
  for (const [k, v] of Object.entries(d.clients || {})) { clients.set(k, v); nc++; }
  for (const [k, v] of Object.entries(d.tokens || {})) { if (v && v.exp > t) { tokens.set(k, v); nt++; } }
  for (const [k, v] of Object.entries(d.refresh || {})) { if (v && v.exp > t) { refresh.set(k, v); nr++; } }
  console.error(`[oauth] estado restaurado: ${nc} cliente(s), ${nt} access, ${nr} refresh (expirados descartados)`);
}
function saveStateNow() {
  stateDirty = false;
  const t = now();
  const pick = (m) => Object.fromEntries([...m.entries()].filter(([, v]) => v && v.exp > t));
  const body = JSON.stringify({ v: 1, gravado: new Date().toISOString(), clients: Object.fromEntries(clients), tokens: pick(tokens), refresh: pick(refresh) });
  try {
    fs.mkdirSync(path.dirname(STATE_FILE), { recursive: true });
    const tmp = STATE_FILE + '.tmp';
    fs.writeFileSync(tmp, body, { mode: 0o600 });   // escrita atomica: nunca deixa ficheiro meio-escrito
    fs.renameSync(tmp, STATE_FILE);
  } catch (e) { console.error('[oauth] NAO consegui gravar o estado (' + String(e.code || e).slice(0, 40) + ') — sigo so em memoria'); }
}
function saveState() { // agrupa rajadas (o fluxo OAuth escreve varias vezes seguidas)
  stateDirty = true;
  if (stateTimer) return;
  stateTimer = setTimeout(() => { stateTimer = null; if (stateDirty) saveStateNow(); }, 500);
  if (stateTimer.unref) stateTimer.unref();
}
const b64url = (b) => Buffer.from(b).toString('base64').replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
const rand = (n = 32) => b64url(crypto.randomBytes(n));
const sha256 = (s) => crypto.createHash('sha256').update(s).digest();
const now = () => Math.floor(Date.now() / 1000);
function validToken(tok) { if (TOKEN && tok === TOKEN) return true; const t = tokens.get(tok); return !!(t && t.exp > now()); }

// ---- Quem é cada cliente OAuth (missão organograma-agentes-2026-12-15, bloco 8) ----
// Cada token passa a levar o client_id; o cliente leva o nome e o "quem" (muse, chatgpt, claude-ai, dipsy...).
// Pelo endereço de volta: o Muse regista-se com agent.meta.ai, o ChatGPT com chatgpt.com, a Claude.ai com claude.ai.
function quemDoCliente(c) {
  if (!c) return null;
  if (c.quem) return c.quem;
  const nome = String(c.client_name || '').toLowerCase();
  const hosts = (c.redirect_uris || []).map((u) => { try { return new URL(u).hostname.toLowerCase(); } catch { return ''; } }).join(' ');
  if (/dipsy|deepseek/.test(nome)) return 'dipsy';
  if (/meta\.ai|facebook\.com|meta\.com/.test(hosts) || /muse|meta/.test(nome)) return 'muse';
  if (/chatgpt\.com|openai\.com/.test(hosts)) return 'chatgpt';
  if (/claude\.ai|anthropic\.com/.test(hosts)) return 'claude-ai';
  if (/gemini|google/.test(hosts + ' ' + nome)) return 'gemini';
  return 'externo';
}
// Agentes de fora: leem tudo menos páginas privadas, escrevem só despacho, propostas e a caixa; nunca aprovam nem
// mexem em dinheiro. A Claude.ai e o ChatGPT ficam como estavam ('full').
const QUEM_FORA = new Set(['muse', 'dipsy', 'gemini', 'externo']);
// 15/12 (bloco 10, ponto 7): credencial própria do Dipsy (dsh no PC), escopo 'fora' como o Muse; chega pelo ambiente.
const credencialDipsy = () => lerAmbiente('CORTEX_TOKEN_DIPSY');
function quemDoToken(tok) {
  if (!tok) return null;
  if (TOKEN && tok === TOKEN) return 'admin';
  if (TOKEN_HERMES && tok === TOKEN_HERMES) return 'hermes';
  if (credencialDipsy() && tok === credencialDipsy()) return 'dipsy';
  const t = tokens.get(tok); if (!t || t.exp <= now()) return null;
  return t.client_id ? (quemDoCliente(clients.get(t.client_id)) || 'externo') : 'legado';   // legado = token anterior a 15/12
}
// Escopo de quem chama: 'full' (Danilo/Claude.ai — token de admin ou OAuth) · 'hermes' (o 3.º sócio) · 'fora'
// (Muse, Dipsy, Gemini) · null (sem acesso).
function scopeOf(tok) {
  if (!tok) return null;
  if (TOKEN && tok === TOKEN) return 'full';
  if (TOKEN_HERMES && tok === TOKEN_HERMES) return 'hermes';
  const q = quemDoToken(tok); if (!q) return null;
  return QUEM_FORA.has(q) ? 'fora' : 'full';
}
// O que o escopo 'hermes' alcança. Tudo o resto responde 'sem permissão' — a lista é allow-list
// de propósito: uma ferramenta nova nasce fechada ao Hermes até alguém a abrir aqui à mão.
const HERMES_TOOLS = new Set(['cortex_buscar', 'cortex_ler', 'cortex_listar', 'cortex_debt', 'cortex_reportar']);
// Allow-list dos agentes de fora (bloco 8): nunca cortex_aprovar_proposta, cortex_rejeitar_proposta, cortex_escrever,
// cortex_nova_ordem nem cortex_reporte_rever.
const FORA_TOOLS = new Set(['cortex_buscar', 'cortex_ler', 'cortex_listar', 'cortex_debt', 'cortex_reportar', 'cortex_propor',
  'despacho_criar', 'despacho_ver', 'despacho_meus', 'skill_listar', 'skill_ler', 'motor_mudar', 'motor_ver', 'pedir_ao_claude']);
// Páginas privadas (saúde, dinheiro pessoal) que os de fora não leem.
const PRIVADO = /(^|[\/\s_-])(pessoal|privad[oa]|saude|saúde|medic|financeiro-pessoal|04-financeiro|banco|irs)([\/\s_.-]|$)|\[PESSOAL\]/i;
function ePrivado(p, t) { const fm = frontmatter(t || ''); return PRIVADO.test(relPath(p)) || PRIVADO.test(fm.id || '') || /^(pessoal|privad)/i.test(fm.zona || '') || fm.privado === 'true'; }
loadState(); // só aqui: loadState() usa now(), que é `const` e estaria na zona morta temporal acima.

// ---- rate limit por IP ----
const buckets = new Map();
const rateOk = (ip) => { const n = Date.now(); const b = buckets.get(ip) || { n: 0, t: n }; if (n - b.t > 60000) { b.n = 0; b.t = n; } b.n++; buckets.set(ip, b); return b.n <= 120; };

// ---- Cortex (leitura no BRAIN + orquestracao/ — a fila do loop) ----
function walk(dir) { const out = []; (function r(d) { let it; try { it = fs.readdirSync(d, { withFileTypes: true }); } catch { return; } for (const e of it) { if (e.isDirectory()) { if (['_descartado', '.git', '__pycache__', '.obsidian'].includes(e.name)) continue; r(path.join(d, e.name)); } else if (e.name.endsWith('.md')) out.push(path.join(d, e.name)); } })(dir); return out; }
const READ_ROOTS = [BRAIN, FILA]; // escopo de leitura = cérebro (knowledge) + fila de orquestração
function walkRoots() { const out = []; for (const r of READ_ROOTS) { try { out.push(...walk(r)); } catch {} } try { if (fs.existsSync(REPORTE)) out.push(REPORTE); } catch {} return out; }
function relPath(p) { if (p === REPORTE) return 'caixa/hermes-reporte.md'; const b = path.relative(BRAIN, p); if (!b.startsWith('..')) return b; const fp = path.relative(FILA, p); if (!fp.startsWith('..')) return 'orquestracao/' + fp; return b; }
const readf = (p) => { try { return fs.readFileSync(p, 'utf8'); } catch { return null; } };
function frontmatter(txt) { const fm = {}; if (!txt || !txt.startsWith('---')) return fm; const end = txt.indexOf('\n---', 3); if (end < 0) return fm; for (const line of txt.slice(3, end).split('\n')) { const m = line.match(/^([a-zA-Z_]+):\s*(.*)$/); if (m) fm[m[1]] = m[2].trim(); } return fm; }
function findById(id) { for (const p of walkRoots()) { const t = readf(p); if (frontmatter(t).id === id) return { p, t }; } return null; }
function logWrite(who, what) { try { fs.appendFileSync(LOG, `| ${new Date().toISOString().slice(0, 10)} | vps-mcp | ${who} | ${what} |\n`); } catch { } }

function t_buscar({ query }) { const q = (query || '').toLowerCase(); const res = []; for (const p of walkRoots()) { const t = readf(p) || ''; const fm = frontmatter(t); if ((path.basename(p) + ' ' + t).toLowerCase().includes(q)) { const i = t.toLowerCase().indexOf(q); res.push({ id: fm.id || null, path: relPath(p), tipo: fm.tipo, zona: fm.zona, snippet: i >= 0 ? t.slice(Math.max(0, i - 40), i + 90).replace(/\s+/g, ' ') : '' }); } if (res.length >= 20) break; } return { total: res.length, resultados: res }; }
function t_ler({ id }) { const f = findById(id); return f ? { id, path: relPath(f.p), conteudo: f.t } : { error: `id '${id}' não encontrado` }; }
function t_listar({ filtro }) { const res = []; for (const p of walkRoots()) { const fm = frontmatter(readf(p)); if (!fm.id) continue; const folder = relPath(p).split('/')[0]; if (filtro && fm.tipo !== filtro && fm.zona !== filtro && folder !== filtro) continue; res.push({ id: fm.id, tipo: fm.tipo, zona: fm.zona, path: relPath(p) }); } return { total: res.length, paginas: res }; }
function t_debt() { const t = readf(path.join(BRAIN, '_debt.md')); return t ? { conteudo: t } : { error: '_debt.md ausente' }; }

// ---- CAIXA DE ENTRADA (A3) — a única escrita que o escopo 'hermes' alcança ----
// Só acrescenta ao fim de UMA página fixa. Não recebe `id` nem caminho nenhum, portanto não há
// travessia de directórios possível: o pior que um token do Hermes comprometido faz é escrever
// ruído nesta página. Nunca toca no resto do Córtex nem na fila do loop.
function reporteAbrir() {
  let t = readf(REPORTE);
  if (t == null) { try { fs.mkdirSync(path.dirname(REPORTE), { recursive: true }); fs.writeFileSync(REPORTE, REPORTE_CABECA); t = REPORTE_CABECA; } catch { return null; } }
  return t;
}
function t_reportar({ o_que, porque, resultado, peso }, who) {
  const lim = (s, n) => Array.from(String(s == null ? '' : s)).map((c) => (c.charCodeAt(0) < 32 || c.charCodeAt(0) === 127 ? ' ' : c)).join('').replace(/\s+/g, ' ').trim().slice(0, n);
  const oq = lim(o_que, 700), pq = lim(porque, 700), rs = lim(resultado, 700);
  if (!oq || !pq || !rs) return { error: 'faltam campos — o_que, porque e resultado são TODOS obrigatórios. Isto é a caixa de entrada que a Claude.ai lê, não um log solto.' };
  const p = String(peso || 'pequena').toLowerCase();
  const peso_ok = ['pequena', 'grande', 'dinheiro'].includes(p) ? p : 'pequena';
  if (reporteAbrir() == null) return { error: 'não consegui abrir a caixa de entrada (' + REPORTE + ')' };
  // rotação: mantém a página abaixo do invariante de ~24 KB do Cérebro; o histórico não se apaga.
  try {
    if (fs.statSync(REPORTE).size > REPORTE_MAX) {
      const arq = REPORTE.replace(/\.md$/, '') + '-arquivo-' + new Date().toISOString().replace(/[-:T.]/g, '').slice(0, 14) + '.md';
      fs.renameSync(REPORTE, arq); fs.writeFileSync(REPORTE, REPORTE_CABECA + `\n> Entradas anteriores arquivadas em \`${path.basename(arq)}\`.\n`);
    }
  } catch { }
  const ref = 'ref-' + crypto.randomBytes(3).toString('hex');
  const ts = new Date().toISOString().slice(0, 16).replace('T', ' ') + 'Z';
  const bloco = `\n### [POR REVER] ${ref} · ${ts} · ${who || 'hermes'} · decisão ${peso_ok}\n- **O que fiz:** ${oq}\n- **Porquê:** ${pq}\n- **Resultado:** ${rs}\n`;
  try { fs.appendFileSync(REPORTE, bloco); } catch (e) { return { error: String(e).slice(0, 200) }; }
  logWrite(who, `REPORTE ${ref} (${peso_ok})`);
  return { ref, estado: 'POR REVER', pagina: REPORTE_ID, nota: peso_ok === 'dinheiro' ? 'Registado — MAS reportar NÃO é autorizar. Dinheiro real espera o "vai" do Danilo no Telegram.' : 'Registado. Fica [POR REVER] até a Claude.ai confirmar.' };
}
function t_reporte_rever({ ref, nota }, who) {
  const t = reporteAbrir(); if (t == null) return { error: 'caixa de entrada indisponível' };
  const r = String(ref || '').trim();
  if (!/^ref-[0-9a-f]{6}$/.test(r)) return { error: 'ref inválida (formato ref-xxxxxx)' };
  if (!t.includes(`[POR REVER] ${r}`)) return { error: t.includes(r) ? `${r} já está revista` : `${r} não existe na caixa` };
  const n = String(nota || '').replace(/\r?\n/g, ' ').trim().slice(0, 300);
  const novo = t.replace(`[POR REVER] ${r}`, `[REVISTO] ${r}`)
    .replace(new RegExp(`(### \\[REVISTO\\] ${r}[^]*?)(\\n(?=###|$)|$)`), (m, a, b) => a + (n ? `\n- **Revisto pela Claude.ai:** ${n}` : '\n- **Revisto pela Claude.ai:** ok') + b);
  try { fs.writeFileSync(REPORTE, novo); } catch (e) { return { error: String(e).slice(0, 200) }; }
  logWrite(who, `REVIU ${r}`);
  return { ref: r, estado: 'REVISTO' };
}
function t_propor({ id, conteudo }, who) { const pid = 'prop-' + crypto.randomBytes(4).toString('hex'); const f = findById(id); const rec = { pid, id, zona: f ? frontmatter(f.t).zona : '?', who, ts: new Date().toISOString(), conteudo: String(conteudo || '') }; try { fs.mkdirSync(path.dirname(PROPOSALS), { recursive: true }); fs.appendFileSync(PROPOSALS, JSON.stringify(rec) + '\n'); } catch (e) { return { error: String(e).slice(0, 200) }; } logWrite(who, `PROPOSTA ${pid} p/ ${id} (${rec.zona})`); return { pid, status: 'na fila de aprovação do admin (Central do Córtex)' }; }
function t_escrever({ id, conteudo }, who) {
  if (!WRITE_ENABLED) return { refused: 'escrita DESLIGADA (CORTEX_WRITE_ENABLED=false, dial cauteloso). Usa cortex_propor.' };
  const f = findById(id); if (!f) return { refused: `id '${id}' não encontrado — não crio páginas novas por MCP. Usa cortex_propor.` };
  if (frontmatter(f.t).zona === 'vermelha' || RED.test(String(conteudo))) return { refused: 'ZONA VERMELHA — recusado no servidor. Usa cortex_propor.', redirect: 'cortex_propor' };
  try { fs.writeFileSync(f.p, String(conteudo)); } catch (e) { return { error: String(e).slice(0, 200) }; }
  logWrite(who, `ESCREVEU ${id}`); let pushed = false;
  if (GIT_PUSH) { try { const repo = path.resolve(BRAIN, '..', '..', '..'); execFileSync('git', ['-C', repo, 'add', path.relative(repo, f.p)]); execFileSync('git', ['-C', repo, 'commit', '-m', `cortex(mcp): ${who} atualizou ${id} [skip ci]`]); execFileSync('git', ['-C', repo, 'push']); pushed = true; } catch (e) { return { written: true, pushed: false, gitError: String(e).slice(0, 160) }; } }
  return { written: true, pushed };
}
function t_nova_ordem({ tarefa, zona }, who) {
  const task1 = String(tarefa || '').replace(/\r?\n/g, ' ').trim();
  if (!task1) return { error: 'tarefa vazia — nada a fazer.' };
  // zona: auto-deteta por palavra-chave; override manual só ESCALA p/ vermelha, nunca desce (segurança).
  const vermelha = zona === 'vermelha' || RED_ORDER.test(task1);
  const id = 'ordem-' + new Date().toISOString().replace(/[-:T.]/g, '').slice(0, 14) + '-' + crypto.randomBytes(2).toString('hex');
  const criada = new Date().toISOString();
  if (vermelha) {
    // 🔴 NUNCA entra no loop — vai p/ a fila de aprovação do admin (como cortex_propor).
    const pid = 'prop-' + crypto.randomBytes(4).toString('hex');
    const rec = { pid, id, tipo: 'ordem_orquestracao', zona: 'vermelha', tarefa: task1, who, ts: criada };
    try { fs.mkdirSync(path.dirname(PROPOSALS), { recursive: true }); fs.appendFileSync(PROPOSALS, JSON.stringify(rec) + '\n'); } catch (e) { return { error: String(e).slice(0, 200) }; }
    logWrite(who, `NOVA ORDEM 🔴 ${id} -> aprovacao admin (${pid})`);
    return { id: null, roteado: 'aprovacao_admin', zona: 'vermelha', pid, aviso: '🔴 ZONA VERMELHA — a ordem NAO entra no loop automatico; foi p/ a fila de aprovação do admin (Central do Córtex). So corre depois de o Danilo aprovar a mao.' };
  }
  // 🟢 verde — cria a ordem na fila; a escrita do ficheiro dispara a campainha (inotify).
  const md = `--- ordem ---\nid: ${id}\nestado: aberta\nautor: ${who || 'claude.ai'}\ncriada: ${criada}\nzona: verde\ntentativa: 0\nteto_tentativas: 5\ntarefa: ${task1}\n--- fim ---\n`;
  const dest = path.join(FILA, id + '.md');
  try { fs.mkdirSync(FILA, { recursive: true }); fs.writeFileSync(dest, md); } catch (e) { return { error: 'falha a escrever na fila: ' + String(e).slice(0, 180) }; }
  logWrite(who, `NOVA ORDEM 🟢 ${id} (aberta) na fila`);
  return { id, estado: 'aberta', zona: 'verde', path: 'orquestracao/' + id + '.md', teto_tentativas: 5, campainha: 'disparada — o watcher inotify acorda o carteiro (se orquestracao_enabled=false a ordem espera aberta).', acompanhar: `cortex_ler('${id}') p/ ver o estado evoluir: aberta->executando->respondida->aprovada|corrigir.` };
}
// ---- Fila 🔴: LISTAR pendentes + APROVAR por pid (Parte 2 da missao sistema-redondo-2026-08-01) ----
// Porque existe: uma proposta criada por cortex_propor/cortex_nova_ordem(vermelha) so era visivel
// na Central (painel admin). Do lado do chat ficava so uma linha no log.md — sem forma de a LER
// nem de lhe dar destino. Estas duas ferramentas dao destino ao "vai" do Danilo sem abrir a Central.
//
// BARREIRA DELIBERADA (nao e' um esquecimento): aprovar por aqui NAO emite audit_id.
// O passo 2 do hermes-cortex-proposals-sync.sh so escreve autorizado_por_admin/audit_id a partir
// de uma aprovacao AUTENTICADA na Central (RPC cortex_proposal_approve + _admin_op_guard), e so
// COM esse trilho o carteiro salta o T3. Uma ordem nascida aqui vai SEM trilho => o carteiro
// re-avalia zona_vermelha() sobre o TEXTO no pickup e conteudo de dinheiro real volta a esperar
// o humano (Telegram "vai <id>"). Ou seja: isto desbloqueia os falsos-positivos (que sao a maioria)
// sem abrir uma porta lateral ao gate do dinheiro.
function readProposals() {
  const txt = readf(PROPOSALS); if (!txt) return [];
  const out = [];
  for (const line of txt.split('\n')) { const s = line.trim(); if (!s) continue; try { const r = JSON.parse(s); if (r && r.pid) out.push(r); } catch { } }
  return out;
}
function ordemPathsFor(rec) {
  const oid = String(rec.id || ('ordem-' + rec.pid)).replace(/[^a-zA-Z0-9_-]/g, '-').slice(0, 80);
  return { oid, central: path.join(FILA, oid + '-aprovado.md'), chat: path.join(FILA, oid + '-aprovado-chat.md') };
}
function t_propostas_pendentes({ limite } = {}) {
  const recs = readProposals();
  const rejeicoes = new Map();
  for (const r of recs) { if (r.tipo === 'rejeicao_proposta' && r.pid_original) rejeicoes.set(r.pid_original, r); }
  const n = Math.min(Math.max(parseInt(limite, 10) || 20, 1), 100);
  const pendentes = [], encaminhadas = [], arquivadas = [];
  for (const r of recs.slice().reverse()) {                       // mais recentes primeiro
    if (r.tipo === 'rejeicao_proposta') continue;                 // registo de arquivamento — não é proposta em si
    const f = ordemPathsFor(r);
    const via = fs.existsSync(f.central) ? 'central' : (fs.existsSync(f.chat) ? 'chat' : null);
    const item = {
      pid: r.pid, ordem_id: r.id || null, zona: r.zona || '?', tipo: r.tipo || 'edicao_cortex',
      who: r.who || '?', criada: r.ts || null,
      tarefa: String(r.tarefa || r.conteudo || '').replace(/\s+/g, ' ').slice(0, 400),
    };
    const rej = rejeicoes.get(r.pid);
    if (via) { if (encaminhadas.length < n) encaminhadas.push({ ...item, encaminhada_via: via }); }
    else if (rej) { if (arquivadas.length < n) arquivadas.push({ ...item, arquivada_motivo: rej.motivo, arquivada_em: rej.ts }); }
    else if (pendentes.length < n) pendentes.push(item);
  }
  return {
    total_no_ficheiro: recs.length, total_pendentes: pendentes.length, propostas: pendentes,
    ja_encaminhadas: encaminhadas, arquivadas,
    nota: 'Para dar destino a uma: cortex_aprovar_proposta(pid) vira ordem, ou cortex_rejeitar_proposta(pid, motivo) '
      + 'arquiva sem apagar o histórico. Aprovar por aqui NAO emite audit_id — a ordem nasce sem trilho de admin, '
      + 'logo o carteiro re-avalia a zona sobre o texto e conteudo de dinheiro real continua a exigir o "vai" humano. '
      + 'Aprovação com trilho só na Central.',
  };
}
function t_rejeitar_proposta({ pid, motivo }, who) {
  const alvo = String(pid || '').trim();
  // Regex mais larga que a do cortex_aprovar_proposta de propósito: o carteiro também insere
  // registos direto em proposals.jsonl com pid tipo 'prop-carteiro-ordem-<ts>-<hex>' (fora do
  // gerador padrão 'prop-'+8 hex de t_propor/t_nova_ordem) — arquivar tem de alcançar esses
  // também, senão a fila nunca chega a zero. Ainda assim só aceita [prop-][alfanumérico/-/_],
  // sem espaços/barras — path traversal continua bloqueado (ordemPathsFor sanitiza o oid de qualquer forma).
  if (!/^prop-[a-zA-Z0-9_-]{6,120}$/.test(alvo)) return { error: `pid invalido: '${alvo}'. Formato esperado: prop-xxxxxxxx (ve com cortex_propostas_pendentes).` };
  const motivoTxt = String(motivo || '').replace(/\r?\n/g, ' ').trim();
  if (!motivoTxt) return { error: 'motivo obrigatorio — explica em 1 linha porque a proposta fica arquivada.' };
  const recs = readProposals();
  const rec = recs.find((r) => r.pid === alvo);
  if (!rec) return { error: `pid '${alvo}' nao encontrado em proposals.jsonl.` };
  const f = ordemPathsFor(rec);
  if (fs.existsSync(f.central) || fs.existsSync(f.chat)) return { error: `pid '${alvo}' ja foi APROVADA/encaminhada — nao se rejeita uma proposta que ja virou ordem.` };
  const anterior = recs.find((r) => r.tipo === 'rejeicao_proposta' && r.pid_original === alvo);
  if (anterior) return { ja_arquivada: true, motivo: anterior.motivo, quando: anterior.ts, aviso: 'Idempotente — nao duplico o arquivamento.' };
  const ts = new Date().toISOString();
  const rrec = { pid: 'rej-' + crypto.randomBytes(4).toString('hex'), tipo: 'rejeicao_proposta', pid_original: alvo, motivo: motivoTxt, who, ts };
  try { fs.mkdirSync(path.dirname(PROPOSALS), { recursive: true }); fs.appendFileSync(PROPOSALS, JSON.stringify(rrec) + '\n'); } catch (e) { return { error: String(e).slice(0, 200) }; }
  logWrite(who, `ARQUIVOU/REJEITOU ${alvo}: ${motivoTxt.slice(0, 160)}`);
  return { arquivada: alvo, motivo: motivoTxt, ts, nota: 'A proposta original fica intacta em proposals.jsonl (histórico preservado) — este registo só a marca como arquivada e ela sai das pendentes.' };
}
function t_aprovar_proposta({ pid }, who) {
  const alvo = String(pid || '').trim();
  if (!/^prop-[a-f0-9]{6,16}$/i.test(alvo)) return { error: `pid invalido: '${alvo}'. Formato esperado: prop-xxxxxxxx (ve com cortex_propostas_pendentes).` };
  const recsAp = readProposals();
  const rec = recsAp.find((r) => r.pid === alvo);
  if (!rec) return { error: `pid '${alvo}' nao encontrado em proposals.jsonl.` };
  const rejAp = recsAp.find((r) => r.tipo === 'rejeicao_proposta' && r.pid_original === alvo);
  if (rejAp) return { error: `pid '${alvo}' foi arquivada/rejeitada em ${rejAp.ts} (motivo: ${rejAp.motivo}) — nao aprovo uma proposta arquivada.` };
  const tarefa = String(rec.tarefa || rec.conteudo || '').replace(/\r?\n/g, ' ').trim();
  if (!tarefa) return { error: `pid '${alvo}' nao tem texto de tarefa — nada para encaminhar.` };
  const f = ordemPathsFor(rec);
  if (fs.existsSync(f.central)) return { ja_encaminhada: true, via: 'central', path: 'orquestracao/' + path.basename(f.central), aviso: 'Esta proposta ja foi aprovada na Central (com trilho de auditoria). Nao crio segunda ordem.' };
  if (fs.existsSync(f.chat)) return { ja_encaminhada: true, via: 'chat', path: 'orquestracao/' + path.basename(f.chat), aviso: 'Ja aprovada por aqui antes. Idempotente — nao crio segunda ordem.' };
  const ts = new Date().toISOString();
  const md = `--- ordem ---\nid: ${f.oid}-aprovado-chat\nestado: aberta\nautor: cortex-mcp-chat (${who || 'claude.ai'})\ncriada: ${ts}\nzona: verde\ntentativa: 0\nteto_tentativas: 5\naprovada_via: chat\npid_original: ${alvo}\ntarefa: ${tarefa}\n--- fim ---\nnota: encaminhada pelo Danilo via chat (cortex_aprovar_proposta) em ${ts}, pid original ${alvo}.\nNasce DE PROPOSITO sem trilho de autorizacao de admin — o carteiro RE-AVALIA zona_vermelha() sobre\no texto no pickup. Se o conteudo tocar dinheiro real, volta a esperar o "vai" humano no Telegram.\n(Esta nota nao nomeia os campos do trilho para nao dar falso-positivo a quem faca grep no ficheiro.)\n`;
  try { fs.mkdirSync(FILA, { recursive: true }); fs.writeFileSync(f.chat, md); } catch (e) { return { error: 'falha a escrever na fila: ' + String(e).slice(0, 180) }; }
  logWrite(who, `APROVOU (chat, sem audit_id) ${alvo} -> ordem ${f.oid}-aprovado-chat`);
  return {
    aprovada: alvo, ordem_id: `${f.oid}-aprovado-chat`, estado: 'aberta',
    path: 'orquestracao/' + path.basename(f.chat),
    campainha: 'disparada — o watcher inotify acorda o carteiro (se orquestracao_enabled=false a ordem espera aberta).',
    barreira: 'sem audit_id: se o texto tocar dinheiro real, o carteiro devolve-a ao humano em vez de a correr.',
    acompanhar: `cortex_ler('${f.oid}-aprovado-chat')`,
  };
}
const TOOL_DEFS = [
  { name: 'cortex_buscar', description: 'Procura no Córtex (nome+conteúdo). id/tipo/zona/snippet.', inputSchema: { type: 'object', properties: { query: { type: 'string' } }, required: ['query'] } },
  { name: 'cortex_ler', description: 'Página do Córtex pelo id do frontmatter.', inputSchema: { type: 'object', properties: { id: { type: 'string' } }, required: ['id'] } },
  { name: 'cortex_listar', description: 'Lista páginas; filtro por tipo ou zona.', inputSchema: { type: 'object', properties: { filtro: { type: 'string' } } } },
  { name: 'cortex_debt', description: 'Devolve o _debt.md.', inputSchema: { type: 'object', properties: {} } },
  { name: 'cortex_reportar', description: 'CAIXA DE ENTRADA (página hermes-reporte). Regista, em linguagem simples, UMA decisão/ação que tomaste sozinho: o que fizeste, porquê, e o resultado. Fica marcada [POR REVER] até a Claude.ai confirmar. Usa isto sempre que decidires algo sem perguntar. NÃO é autorização: reportar dinheiro real continua a exigir o "vai" do Danilo.', inputSchema: { type: 'object', properties: { o_que: { type: 'string', description: 'O que fizeste, numa frase simples.' }, porque: { type: 'string', description: 'Porque decidiste assim.' }, resultado: { type: 'string', description: 'O que aconteceu (correu bem/mal, o que ficou).' }, peso: { type: 'string', enum: ['pequena', 'grande', 'dinheiro'], description: 'pequena = reversível, seguiste; grande = rumo/estrutura, destacar; dinheiro = parado à espera de autorização.' } }, required: ['o_que', 'porque', 'resultado'] } },
  { name: 'cortex_reporte_rever', description: 'Marca uma entrada da caixa hermes-reporte como REVISTA (só a Claude.ai/Danilo). Recebe a ref (ref-xxxxxx) e uma nota curta.', inputSchema: { type: 'object', properties: { ref: { type: 'string' }, nota: { type: 'string' } }, required: ['ref'] } },
  { name: 'cortex_escrever', description: 'Atualiza página EXISTENTE — só zona verde. 🔴 recusada. Pode estar desligado.', inputSchema: { type: 'object', properties: { id: { type: 'string' }, conteudo: { type: 'string' } }, required: ['id', 'conteudo'] } },
  { name: 'cortex_propor', description: 'Zona 🔴 / write off: cria proposta na fila do admin (não escreve).', inputSchema: { type: 'object', properties: { id: { type: 'string' }, conteudo: { type: 'string' } }, required: ['id', 'conteudo'] } },
  { name: 'cortex_propostas_pendentes', description: 'Lista as propostas 🔴 que ficaram à espera de decisão (cortex_propor / cortex_nova_ordem em zona vermelha) e que ainda NÃO foram encaminhadas. Devolve pid, zona, quem propôs, quando e o texto da tarefa. Read-only.', inputSchema: { type: 'object', properties: { limite: { type: 'integer', description: 'Máximo de propostas a devolver (1-100, default 20).' } } } },
  { name: 'cortex_aprovar_proposta', description: 'Dá destino a uma proposta 🔴 pelo pid: cria a ordem real na fila do loop. NÃO emite audit_id — a ordem nasce sem trilho de admin, portanto o carteiro re-avalia a zona sobre o texto e conteúdo de dinheiro real continua a exigir o "vai" humano no Telegram. Idempotente. Aprovação COM trilho só na Central.', inputSchema: { type: 'object', properties: { pid: { type: 'string', description: 'O pid da proposta (formato prop-xxxxxxxx), obtido em cortex_propostas_pendentes.' } }, required: ['pid'] } },
  { name: 'cortex_rejeitar_proposta', description: 'Arquiva uma proposta 🔴 pelo pid, SEM a executar e SEM apagar o histórico — grava um registo de rejeição (motivo + data) em proposals.jsonl que a tira das pendentes. Idempotente; recusa arquivar o que já foi aprovado/encaminhado. Usa quando a proposta já não faz sentido decidir agora (resolvida, ultrapassada, ou só "decide-se depois").', inputSchema: { type: 'object', properties: { pid: { type: 'string', description: 'O pid da proposta (formato prop-xxxxxxxx), obtido em cortex_propostas_pendentes.' }, motivo: { type: 'string', description: 'Motivo curto do arquivamento (obrigatório).' } }, required: ['pid', 'motivo'] } },
  { name: 'cortex_nova_ordem', description: 'Cria uma ORDEM NOVA no loop de orquestração (id novo, estado aberta) e dispara a campainha. Zona verde entra no loop automatico; zona vermelha vai p/ aprovação do admin (NUNCA no loop). Teto de tentativas fixo em 5. Devolve o id p/ acompanhar com cortex_ler.', inputSchema: { type: 'object', properties: { tarefa: { type: 'string', description: 'O comando exato p/ o Claude Code executor (uma linha).' }, zona: { type: 'string', enum: ['verde', 'vermelha'], description: 'Opcional. Auto-detetada por palavras-chave das zonas protegidas; podes forçar vermelha. Nunca desce vermelha->verde.' }, teto_tentativas: { type: 'integer', description: 'IGNORADO — o sistema fixa sempre 5.' } }, required: ['tarefa'] } },
  // ---- bloco 8 (15/12/2026): ponte para os agentes de fora pedirem trabalho aos agentes do Hermes ----
  { name: 'despacho_criar', description: 'Pede trabalho a um agente do Hermes (designer, redes, estudio, atendimento, torre...). Fica na fila "despacho"; o Emerson entrega ao agente do campo "para". Dinheiro, preços, comissões, pagamentos e apagar NÃO: só o Danilo. Devolve o id para seguir com despacho_ver.', inputSchema: { type: 'object', properties: { para: { type: 'string', description: 'Nome do agente (ver skill_listar), ou "emerson" para ele escolher.' }, tipo: { type: 'string', enum: ['tarefa', 'pergunta'], description: 'tarefa (default) ou pergunta.' }, titulo: { type: 'string' }, tarefa: { type: 'string', description: 'O que é para fazer, com o que é "pronto".' }, prioridade: { type: 'integer', description: '1-80 (default 50).' } }, required: ['para', 'titulo', 'tarefa'] } },
  { name: 'despacho_ver', description: 'Estado e resultado de uma tarefa do despacho que tu pediste (pelo id).', inputSchema: { type: 'object', properties: { id: { type: 'integer' } }, required: ['id'] } },
  { name: 'despacho_meus', description: 'As tuas tarefas no despacho (as últimas 20), com estado; abertas=true só as que ainda não acabaram.', inputSchema: { type: 'object', properties: { abertas: { type: 'boolean' } } } },
  { name: 'skill_listar', description: 'Lista as skills: as de cargo de cada agente (agente-<nome>) e as gerais do Bora, com a descrição.', inputSchema: { type: 'object', properties: { filtro: { type: 'string' } } } },
  { name: 'motor_mudar', description: 'Muda o motor de IA de um alvo quando o Danilo o pede ("muda para Opus/Sonnet/Haiku/Fable/automático"). alvo: hermes, dipsy, muse ou robos; motor: auto, haiku, sonnet, opus ou fable. Grava em ia_motor_escolhido; o Motor Bora aplica em até 60 s. Fable fica gravado mas os robôs usam Opus (Fable nunca na API).', inputSchema: { type: 'object', properties: { alvo: { type: 'string', enum: ['hermes', 'dipsy', 'muse', 'robos'] }, motor: { type: 'string', enum: ['auto', 'haiku', 'sonnet', 'opus', 'fable'] } }, required: ['alvo', 'motor'] } },
  { name: 'pedir_ao_claude', description: 'Pede uma resposta ao Claude (Anthropic) pelo Motor Bora da Bora, quando precisas de escrever, analisar ou decidir com o Claude em vez do teu próprio motor. motor opcional: auto (por defeito, escolhe Haiku, Sonnet ou Opus pela dificuldade, ou o que o Danilo escolheu com motor_mudar), haiku, sonnet ou opus. Tem teto por dia (agentes_estado); nada de dados pessoais de clientes nem segredos na pergunta.', inputSchema: { type: 'object', properties: { pergunta: { type: 'string' }, motor: { type: 'string', enum: ['auto', 'haiku', 'sonnet', 'opus'] } }, required: ['pergunta'] } },
  { name: 'motor_ver', description: 'Mostra o motor escolhido para cada alvo (hermes, dipsy, muse, robos).', inputSchema: { type: 'object', properties: {} } },
  { name: 'skill_ler', description: 'Lê uma skill pelo nome (ex.: agente-designer ou cartaz-parceiro). Sem ficheiro devolve o SKILL.md e a lista das referências; com ficheiro devolve essa referência.', inputSchema: { type: 'object', properties: { nome: { type: 'string' }, ficheiro: { type: 'string' } }, required: ['nome'] } },
];

// ---- despacho (Supabase) e skills — bloco 8 ----
// O endereço e a credencial de serviço chegam pelo ambiente do contentor (deploy.sh); nunca ficam no código.
const lerAmbiente = (nome) => String(process.env[nome] || '');
const supaBase = () => lerAmbiente('SUPABASE_URL').replace(/\/$/, '');
const SKILLS_AGENTES = process.env.CORTEX_SKILLS_AGENTES || '/skills-agentes';
const SKILLS_GERAIS = process.env.CORTEX_SKILLS_GERAIS || '/brain/.claude/skills';
const NOME_OK = /^[a-z0-9][a-z0-9_.-]{0,80}$/i;
async function supa(caminho, metodo = 'GET', corpo, prefer = 'return=representation') {
  const credencial = lerAmbiente('SUPABASE_SERVICE_ROLE_KEY');
  if (!supaBase() || !credencial) throw new Error('despacho por ligar: falta o ambiente do Supabase no cortex-mcp');
  const r = await fetch(supaBase() + '/rest/v1/' + caminho, { method: metodo, headers: { apikey: credencial, Authorization: 'Bearer ' + credencial, 'Content-Type': 'application/json', Prefer: prefer }, body: corpo === undefined ? undefined : JSON.stringify(corpo) });
  const t = await r.text(); if (!r.ok) throw new Error('supabase ' + r.status + ': ' + t.slice(0, 200));
  return t ? JSON.parse(t) : [];
}
async function t_despacho_criar(a, quem) {
  const para = String(a.para || '').trim().toLowerCase(); const titulo = String(a.titulo || '').trim(); const tarefa = String(a.tarefa || '').trim();
  if (!NOME_OK.test(para) || !titulo || !tarefa) return { error: 'para, titulo e tarefa são obrigatórios' };
  if (RED_ORDER.test(titulo + ' ' + tarefa) || /pre[cç]o|reembols|pagar|pagamento|carteira|tokens?\b|apagar|elimina/i.test(titulo + ' ' + tarefa))
    return { refused: 'dinheiro, preços, comissões, pagamentos, carteira, tokens e apagar são só do Danilo (botão "Resposta de dinheiro"), não vão ao despacho.' };
  const ag = await supa('agentes_estado?select=agente,arquivado&agente=eq.' + encodeURIComponent(para));
  if (!ag.length) return { error: `agente '${para}' não existe (ver skill_listar)` };
  const conversa = `${quem}:${rand(6)}`;
  // bloco 10 (15/12 17:22): a migração de 17:18 alargou despacho_origem_check; a origem passa a ser o cliente
  const linha = { origem: ORIGENS_CLIENTE.has(quem) ? quem : 'agente', para, tipo: a.tipo === 'pergunta' ? 'pergunta' : 'tarefa', titulo: (`[${quem}] ` + titulo).slice(0, 200), tarefa: (`Pedido de ${quem} pela ponte do Córtex (15/12). Responde no resultado desta linha; não fales com o Danilo.\n\n` + tarefa).slice(0, 8000), prioridade: Math.max(1, Math.min(80, parseInt(a.prioridade || 50, 10) || 50)), estado: 'aberta', conversa_id: conversa };
  const r = await supa('despacho', 'POST', linha);
  logWrite(quem, `despacho_criar ${r[0] && r[0].id} para=${para}`);
  return { id: r[0] && r[0].id, para, estado: 'aberta', conversa_id: conversa, nota: 'segue com despacho_ver(id); o Emerson pega de 2 em 2 minutos' };
}
const ORIGENS_CLIENTE = new Set(['muse', 'dipsy', 'chatgpt', 'gemini', 'claude-code']);
// bloco 9 C: trocar o motor por voz. O Danilo diz ao Muse "muda para Opus" e o Muse chama isto; o Motor Bora lê a
// tabela ia_motor_escolhido (cache de 60 s). Fable nunca na API (regra de 15/12): fica gravado, o motor usa Opus.
const ALVOS_MOTOR = new Set(['hermes', 'dipsy', 'muse', 'robos']);
const MOTORES = new Set(['auto', 'haiku', 'sonnet', 'opus', 'fable']);
async function t_motor_mudar(a, quem) {
  const alvo = String(a.alvo || '').toLowerCase().trim(); const motor = String(a.motor || '').toLowerCase().trim();
  if (!ALVOS_MOTOR.has(alvo) || !MOTORES.has(motor)) return { error: 'alvo: hermes|dipsy|muse|robos; motor: auto|haiku|sonnet|opus|fable' };
  const r = await supa('ia_motor_escolhido?on_conflict=alvo', 'POST', [{ alvo, motor, quem: String(quem || '?').slice(0, 40), quando: new Date().toISOString() }],
    'resolution=merge-duplicates,return=representation');
  logWrite(quem, `motor_mudar ${alvo}=${motor}`);
  return { ok: true, alvo, motor, gravado: r[0] || null, nota: 'o Motor Bora aplica no máximo em 60 s' };
}
// bloco 12 (15/12 18:30): o cérebro do Muse é da Meta e não se troca; quando precisa do Claude, pede aqui. Vai ao
// Motor Bora com o perfil do alvo (claude-muse / claude-dipsy), que segue ia_motor_escolhido (auto por defeito) ou o
// motor pedido; fica em ia_gastos como robo cortex-muse / cortex-dipsy; teto do dia = agentes_estado.teto_dia_eur.
const MOTOR_URL = () => (lerAmbiente('CORTEX_MOTOR_URL') || 'http://172.16.1.1:8792').replace(/\/$/, '');
function inicioDoDiaLisboa() {
  const agora = new Date();
  const dia = agora.toLocaleDateString('sv-SE', { timeZone: 'Europe/Lisbon' });                // AAAA-MM-DD
  const off = new Intl.DateTimeFormat('en-GB', { timeZone: 'Europe/Lisbon', timeZoneName: 'shortOffset' })
    .formatToParts(agora).find((p) => p.type === 'timeZoneName').value.replace('GMT', '') || '+0';
  const h = parseInt(off, 10) || 0;
  return `${dia}T00:00:00${h >= 0 ? '+' : '-'}${String(Math.abs(h)).padStart(2, '0')}:00`;
}
async function t_pedir_ao_claude(a, quem) {
  const pergunta = String(a.pergunta || '').trim(); const motor = String(a.motor || '').toLowerCase().trim();
  if (!pergunta) return { error: 'pergunta vazia' };
  if (motor && !['auto', 'haiku', 'sonnet', 'opus'].includes(motor)) return { error: 'motor: auto, haiku, sonnet ou opus' };
  const alvo = quem === 'dipsy' ? 'dipsy' : 'muse';
  const robo = 'cortex-' + alvo;
  const est = await supa(`agentes_estado?select=teto_dia_eur,ligado&agente=eq.${alvo}`);
  const teto = Number((est[0] && est[0].teto_dia_eur) || 0.5);
  if (est[0] && est[0].ligado === false) return { refused: `o ${alvo} está desligado no painel (agentes_estado)` };
  const gastos = await supa(`ia_gastos?select=custo_usd&robo=eq.${robo}&quando=gte.${encodeURIComponent(inicioDoDiaLisboa())}`);
  const gastoHoje = gastos.reduce((s, g) => s + Number(g.custo_usd || 0), 0);
  // o teto é em euros e o gasto em dólares: comparar o número em dólares é o lado seguro (1 USD < 1 EUR)
  if (gastoHoje >= teto) return { refused: `teto do dia do ${alvo} atingido (${gastoHoje.toFixed(4)} USD de ${teto} EUR). Volta amanhã ou pede à Claude.ai.` };
  const r = await fetch(MOTOR_URL() + '/v1/chat/completions', {
    method: 'POST', headers: { 'Content-Type': 'application/json', 'X-Motor-Origem': robo + (motor ? '|' + motor : '') },
    body: JSON.stringify({ model: 'perfil:claude-' + alvo, messages: [{ role: 'user', content: pergunta.slice(0, 20000) }], max_tokens: 2000 }),
  });
  const d = await r.json().catch(() => ({}));
  if (!r.ok) return { error: 'Motor Bora respondeu ' + r.status + ': ' + JSON.stringify(d).slice(0, 200) };
  const m = d.motor || {};
  logWrite(quem, `pedir_ao_claude ${robo} ${m.modelo || '?'}`);
  return { resposta: ((d.choices || [])[0] || {}).message?.content || '', motor: m.fornecedor === 'claude' ? m.modelo : `${m.fornecedor || '?'}:${m.modelo || '?'} (o Claude não estava disponível)`,
    porque: (m.porteiro || {}).porque || '', gasto_hoje_usd_antes: Number(gastoHoje.toFixed(5)), teto_dia_eur: teto };
}
async function t_motor_ver() { return { motores: await supa('ia_motor_escolhido?select=alvo,motor,quem,quando&order=alvo') }; }
const COLS_VER = 'id,para,tipo,titulo,estado,resultado,prova,created_at,terminada_em,conversa_id';
async function t_despacho_ver(a, quem, scope) {
  const id = parseInt(a.id, 10); if (!id) return { error: 'id inválido' };
  const r = await supa(`despacho?select=${COLS_VER}&id=eq.${id}`);
  if (!r.length) return { error: 'não existe' };
  if (scope === 'fora' && !String(r[0].conversa_id || '').startsWith(quem + ':')) return { refused: 'só vês as tarefas que tu pediste' };
  return r[0];
}
async function t_despacho_meus(a, quem) {
  const abertas = a.abertas ? '&estado=in.(aberta,executando,a-espera-do-pc,a-auditar)' : '';
  return { tarefas: await supa(`despacho?select=${COLS_VER}&conversa_id=like.${encodeURIComponent(quem + ':')}*${abertas}&order=id.desc&limit=20`) };
}
function descricaoSkill(p) { const fm = frontmatter(readf(p) || ''); return fm.description || ''; }
function t_skill_listar(a) {
  const out = []; const f = String(a.filtro || '').toLowerCase();
  for (const [raiz, prefixo] of [[SKILLS_AGENTES, 'agente-'], [SKILLS_GERAIS, '']]) {
    let ds = []; try { ds = fs.readdirSync(raiz, { withFileTypes: true }).filter((d) => d.isDirectory()); } catch { continue; }
    for (const d of ds) { if (d.name === 'agentes' && raiz === SKILLS_GERAIS) continue; const sk = path.join(raiz, d.name, 'SKILL.md'); if (!fs.existsSync(sk)) continue; const nome = prefixo + d.name; const desc = descricaoSkill(sk); if (f && !(nome + ' ' + desc).toLowerCase().includes(f)) continue; out.push({ nome, descricao: desc.slice(0, 220) }); }
  }
  return { total: out.length, skills: out };
}
function t_skill_ler(a) {
  const nome = String(a.nome || ''); const fich = a.ficheiro ? String(a.ficheiro) : 'SKILL.md';
  if (!NOME_OK.test(nome) || !NOME_OK.test(fich) || !fich.endsWith('.md') || fich.includes('..') || nome.includes('..')) return { error: 'nome ou ficheiro inválido' };
  const pasta = nome.startsWith('agente-') ? path.join(SKILLS_AGENTES, nome.slice(7)) : path.join(SKILLS_GERAIS, nome);
  const t = readf(path.join(pasta, fich)); if (t == null) return { error: `skill '${nome}' (${fich}) não encontrada` };
  let refs = []; try { refs = fs.readdirSync(pasta).filter((x) => x.endsWith('.md') && x !== 'SKILL.md'); } catch { }
  return { nome, ficheiro: fich, conteudo: t, referencias: refs };
}
// Filtro das páginas privadas para os de fora (buscar/listar/ler).
function semPrivadas(name, out) {
  const fora = (r) => PRIVADO.test(r.path || '') || PRIVADO.test(r.id || '') || /^(pessoal|privad)/i.test(r.zona || '');
  if (name === 'cortex_buscar' && out && out.resultados) { out.resultados = out.resultados.filter((r) => !fora(r)); out.total = out.resultados.length; }
  if (name === 'cortex_listar' && out && out.paginas) { out.paginas = out.paginas.filter((r) => !fora(r)); out.total = out.paginas.length; }
  if (name === 'cortex_ler' && out && out.conteudo) { const f = findById(out.id); if (f && ePrivado(f.p, f.t)) return { refused: 'página privada: não está ao alcance dos agentes de fora' }; }
  return out;
}
async function dispatchAsync(name, a, who, scope) {
  switch (name) {
    case 'despacho_criar': return t_despacho_criar(a, who);
    case 'despacho_ver': return t_despacho_ver(a, who, scope);
    case 'despacho_meus': return t_despacho_meus(a, who);
    case 'skill_listar': return t_skill_listar(a);
    case 'skill_ler': return t_skill_ler(a);
    case 'motor_mudar': return t_motor_mudar(a, who);
    case 'motor_ver': return t_motor_ver();
    case 'pedir_ao_claude': return t_pedir_ao_claude(a, who);
    default: { const out = dispatch(name, a, who); return scope === 'fora' ? semPrivadas(name, out) : out; }
  }
}
function dispatch(name, a, who) { switch (name) { case 'cortex_buscar': return t_buscar(a); case 'cortex_ler': return t_ler(a); case 'cortex_listar': return t_listar(a); case 'cortex_debt': return t_debt(a); case 'cortex_propor': return t_propor(a, who); case 'cortex_escrever': return t_escrever(a, who); case 'cortex_nova_ordem': return t_nova_ordem(a, who); case 'cortex_propostas_pendentes': return t_propostas_pendentes(a); case 'cortex_aprovar_proposta': return t_aprovar_proposta(a, who); case 'cortex_rejeitar_proposta': return t_rejeitar_proposta(a, who); case 'cortex_reportar': return t_reportar(a, who); case 'cortex_reporte_rever': return t_reporte_rever(a, who); default: return { error: 'ferramenta desconhecida: ' + name }; } }

async function handleRpc(m, who, scope = 'full') {
  if (!m || m.id === undefined || m.id === null) return null;
  const ok = (result) => ({ jsonrpc: '2.0', id: m.id, result });
  if (m.method === 'initialize') return ok({ protocolVersion: (m.params && m.params.protocolVersion) || '2024-11-05', capabilities: { tools: {} }, serverInfo: { name: 'cortex-bora', version: '1.2.0' } });
  if (m.method === 'ping') return ok({});
  // O Hermes e os de fora só VEEM o que podem usar — não adianta anunciar ferramentas que o servidor recusa.
  if (m.method === 'tools/list') return ok({ tools: scope === 'hermes' ? TOOL_DEFS.filter((t) => HERMES_TOOLS.has(t.name)) : scope === 'fora' ? TOOL_DEFS.filter((t) => FORA_TOOLS.has(t.name)) : TOOL_DEFS });
  if (m.method === 'tools/call') {
    const p = m.params || {}; let out;
    // A trava é AQUI, no servidor — não no prompt. Um Hermes confuso (ou um token roubado) não passa.
    if (scope === 'hermes' && !HERMES_TOOLS.has(p.name)) out = { refused: `sem permissão: '${p.name}' não está no escopo do Hermes (leitura + cortex_reportar). Escrever no Córtex, propor ou criar ordens é da Claude.ai / do Danilo.` };
    else if (scope === 'fora' && !FORA_TOOLS.has(p.name)) out = { refused: `sem permissão: '${p.name}' não está ao alcance de ${who} (ler, propor, reportar, despacho e skills). Aprovar propostas, escrever no Córtex e dinheiro são da Claude.ai / do Danilo.` };
    else { try { out = await dispatchAsync(p.name, p.arguments || {}, who, scope); } catch (e) { out = { error: String(e).slice(0, 200) }; } }
    return ok({ content: [{ type: 'text', text: JSON.stringify(out) }] });
  }
  return { jsonrpc: '2.0', id: m.id, error: { code: -32601, message: 'method not found: ' + m.method } };
}

// ---- helpers HTTP ----
const json = (res, code, obj, extra = {}) => { res.writeHead(code, { 'content-type': 'application/json', ...extra }); res.end(JSON.stringify(obj)); };
const readBody = (req) => new Promise((r) => { let b = ''; req.on('data', (c) => { b += c; if (b.length > 1e6) req.destroy(); }); req.on('end', () => r(b)); });
const form = (s) => { const o = {}; for (const kv of (s || '').split('&')) { const i = kv.indexOf('='); if (i > 0) o[decodeURIComponent(kv.slice(0, i))] = decodeURIComponent(kv.slice(i + 1).replace(/\+/g, ' ')); } return o; };

const server = http.createServer(async (req, res) => {
  const ip = (req.headers['x-forwarded-for'] || req.socket.remoteAddress || '?').toString().split(',')[0];
  if (!rateOk(ip)) return json(res, 429, { error: 'rate_limited' });
  const u = new URL(req.url, ISSUER); const p = u.pathname;

  // --- OAuth discovery (sem auth) ---
  if (req.method === 'GET' && (p === '/.well-known/oauth-authorization-server' || p === '/.well-known/openid-configuration'))
    return json(res, 200, { issuer: ISSUER, authorization_endpoint: ISSUER + '/authorize', token_endpoint: ISSUER + '/token', registration_endpoint: ISSUER + '/register', response_types_supported: ['code'], grant_types_supported: ['authorization_code', 'refresh_token'], code_challenge_methods_supported: ['S256'], token_endpoint_auth_methods_supported: ['none'], scopes_supported: ['cortex'] });
  if (req.method === 'GET' && (p === '/.well-known/oauth-protected-resource' || p === '/.well-known/oauth-protected-resource/'))
    return json(res, 200, { resource: ISSUER, authorization_servers: [ISSUER] });

  // --- DCR: registo dinâmico de cliente (o claude.ai regista-se) ---
  if (req.method === 'POST' && p === '/register') {
    const body = await readBody(req); let meta = {}; try { meta = JSON.parse(body || '{}'); } catch { }
    const cid = 'cli_' + rand(12); const uris = Array.isArray(meta.redirect_uris) ? meta.redirect_uris : [];
    const c = { redirect_uris: uris, client_name: String(meta.client_name || '').slice(0, 80), registado: new Date().toISOString() };
    c.quem = quemDoCliente(c);
    clients.set(cid, c); saveState();
    return json(res, 201, { client_id: cid, redirect_uris: uris, token_endpoint_auth_method: 'none', grant_types: ['authorization_code', 'refresh_token'], response_types: ['code'] });
  }

  // --- Authorize (single-user auto-consent) ---
  // --- Autorizacao: agora com palavra-passe (antes emitia o codigo a qualquer um) ---
  if ((req.method === 'GET' || req.method === 'POST') && p === '/authorize') {
    const q = req.method === 'GET'
      ? Object.fromEntries(u.searchParams)
      : form(await readBody(req));
    const c = clients.get(q.client_id);
    const redir = q.redirect_uri;
    if (!c) return json(res, 400, { error: 'invalid_client' });
    if (c.redirect_uris.length && redir && !c.redirect_uris.includes(redir)) return json(res, 400, { error: 'invalid_redirect_uri' });
    if (q.response_type !== 'code' || !q.code_challenge || q.code_challenge_method !== 'S256') return json(res, 400, { error: 'invalid_request', detail: 'code+S256 obrigatorio' });

    const SENHA = process.env.CORTEX_SENHA || '';
    if (!SENHA) return json(res, 500, { error: 'server_misconfigured', detail: 'CORTEX_SENHA em falta' });

    const esc = (s) => String(s == null ? '' : s).replace(/[&<>"']/g, ch => ({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[ch]));
    const campos = ['client_id','redirect_uri','response_type','code_challenge','code_challenge_method','state','scope']
      .map(k => q[k] == null ? '' : `<input type="hidden" name="${k}" value="${esc(q[k])}">`).join('');

    const pagina = (erro) => `<!doctype html><html lang="pt"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1"><title>Cortex Bora</title>
<style>body{background:#0b0f0c;color:#d7ffe4;font-family:system-ui,-apple-system,sans-serif;display:flex;min-height:100vh;align-items:center;justify-content:center;margin:0}
form{background:#111a14;border:1px solid #1e3a29;border-radius:14px;padding:28px;width:min(360px,92vw)}
h1{font-size:19px;margin:0 0 6px;color:#16A34A}p{font-size:13px;color:#8fbfa2;margin:0 0 18px}
input[type=password]{width:100%;box-sizing:border-box;padding:11px 12px;border-radius:8px;border:1px solid #23503a;background:#0b0f0c;color:#d7ffe4;font-size:15px}
button{width:100%;margin-top:12px;padding:11px;border:0;border-radius:8px;background:#16A34A;color:#04240f;font-weight:700;font-size:15px;cursor:pointer}
.e{color:#ff9b9b;font-size:13px;margin-top:10px}</style></head><body>
<form method="POST" action="/authorize">${campos}
<h1>Cortex Bora</h1><p>Escreve a palavra-passe para autorizar esta ligacao.</p>
<input type="password" name="segredo" placeholder="Palavra-passe" autofocus autocomplete="current-password">
<button type="submit">Autorizar</button>${erro ? '<div class="e">' + erro + '</div>' : ''}
</form></body></html>`;

    if (req.method === 'GET') {
      res.writeHead(200, { 'content-type': 'text/html; charset=utf-8', 'cache-control': 'no-store' });
      return res.end(pagina(''));
    }

    // comparacao pelo resumo, para nao vazar o comprimento da palavra-passe
    const dado = String(q.segredo || '');
    if (b64url(sha256(dado)) !== b64url(sha256(SENHA))) {
      res.writeHead(401, { 'content-type': 'text/html; charset=utf-8', 'cache-control': 'no-store' });
      return res.end(pagina('Palavra-passe errada.'));
    }

    const code = rand(24);
    codes.set(code, { client_id: q.client_id, redirect_uri: redir, challenge: q.code_challenge, exp: now() + 300 });
    const back = new URL(redir); back.searchParams.set('code', code); if (q.state) back.searchParams.set('state', q.state);
    res.writeHead(302, { location: back.toString() }); return res.end();
  }

  // --- Token (authorization_code + refresh_token, PKCE) ---
  if (req.method === 'POST' && p === '/token') {
    const b = form(await readBody(req));
    if (b.grant_type === 'authorization_code') {
      const rec = codes.get(b.code); codes.delete(b.code);
      if (!rec || rec.exp < now()) return json(res, 400, { error: 'invalid_grant' });
      if (rec.redirect_uri && b.redirect_uri && rec.redirect_uri !== b.redirect_uri) return json(res, 400, { error: 'invalid_grant', detail: 'redirect_uri' });
      if (b64url(sha256(b.code_verifier || '')) !== rec.challenge) return json(res, 400, { error: 'invalid_grant', detail: 'pkce' });
      const at = rand(32), rt = rand(32); tokens.set(at, { exp: now() + ACCESS_TTL, client_id: rec.client_id }); refresh.set(rt, { exp: now() + REFRESH_TTL, client_id: rec.client_id }); saveState();
      return json(res, 200, { access_token: at, token_type: 'Bearer', expires_in: ACCESS_TTL, refresh_token: rt, scope: 'cortex' }, { 'cache-control': 'no-store' });
    }
    if (b.grant_type === 'refresh_token') {
      const r = refresh.get(b.refresh_token); if (!r || r.exp < now()) return json(res, 400, { error: 'invalid_grant' });
      // 15/12: o cliente segue para a chave nova (os clientes públicos mandam o client_id no refresh)
      const cid = r.client_id || (clients.has(b.client_id) ? b.client_id : undefined);
      if (cid && !r.client_id) r.client_id = cid;
      const at = rand(32); tokens.set(at, { exp: now() + ACCESS_TTL, client_id: cid }); saveState();
      return json(res, 200, { access_token: at, token_type: 'Bearer', expires_in: ACCESS_TTL, scope: 'cortex' }, { 'cache-control': 'no-store' });
    }
    return json(res, 400, { error: 'unsupported_grant_type' });
  }

  // --- Bloco 9 E (15/12/2026): resposta às licenças pelo botão do Telegram do Danilo ---
  // O botão "Permitir"/"Negar" é uma ligação assinada (HMAC com um segredo que só a VPS tem): quem tem a ligação é
  // quem recebeu a mensagem no chat dele. Só muda licenças ainda pendentes; a resposta fica na linha.
  if (req.method === 'GET' && p === '/licenca') {
    const id = parseInt(u.searchParams.get('id') || '', 10); const r = u.searchParams.get('r'); const s = u.searchParams.get('s') || '';
    const segredo = lerAmbiente('LICENCAS_SEGREDO');
    const pagina = (titulo, texto) => { res.writeHead(200, { 'content-type': 'text/html; charset=utf-8', 'cache-control': 'no-store' }); res.end(`<!doctype html><html lang="pt"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>Licença</title><style>body{font-family:system-ui,sans-serif;background:#0b0f0c;color:#d7ffe4;display:flex;min-height:100vh;align-items:center;justify-content:center;margin:0}div{max-width:420px;padding:28px;border:1px solid #1e3a29;border-radius:14px;background:#111a14}h1{color:#16A34A;font-size:20px}</style></head><body><div><h1>${titulo}</h1><p>${texto}</p></div></body></html>`); };
    const esperado = segredo ? b64url(crypto.createHmac('sha256', segredo).update(`${id}:${r}`).digest()).slice(0, 32) : '';
    if (!id || !['sim', 'nao'].includes(r) || !segredo || s.length !== esperado.length || !crypto.timingSafeEqual(Buffer.from(s), Buffer.from(esperado)))
      return pagina('Ligação inválida', 'Esta ligação não é válida. Nada foi mudado.');
    try {
      const estado = r === 'sim' ? 'permitida' : 'negada';
      const out = await supa(`licencas?id=eq.${id}&estado=eq.pendente`, 'PATCH', { estado, respondida_em: new Date().toISOString(), resposta_nota: 'resposta do Danilo pelo botão do Telegram' });
      if (!out.length) { const atual = await supa(`licencas?select=estado&id=eq.${id}`); return pagina('Já estava respondida', `A licença ${id} já estava ${(atual[0] && atual[0].estado) || 'fechada'}. Nada foi mudado.`); }
      logWrite('danilo', `licenca ${id} ${estado}`);
      return pagina(r === 'sim' ? 'Permitido' : 'Negado', `Gravado: licença ${id} ${estado}. Podes fechar esta página.`);
    } catch (e) { return pagina('Não gravei', 'Houve um erro a gravar. Tenta outra vez daqui a um minuto.'); }
  }

  // --- MCP (requer bearer estático OU token OAuth) ---
  const auth = req.headers['authorization'] || ''; const key = req.headers['x-api-key'] || '';
  const bearer = auth.startsWith('Bearer ') ? auth.slice(7) : '';
  const scope = scopeOf(bearer) || scopeOf(key);
  if (!scope)
    return json(res, 401, { error: 'unauthorized' }, { 'www-authenticate': `Bearer resource_metadata="${ISSUER}/.well-known/oauth-protected-resource"` });
  if (req.method === 'GET') return json(res, 200, { server: 'cortex-bora', ok: true, write_enabled: WRITE_ENABLED, oauth: true, escopo: scope });
  if (req.method !== 'POST') { res.writeHead(405).end(); return; }
  let msg; try { msg = JSON.parse(await readBody(req)); } catch { return json(res, 400, { error: 'bad_json' }); }
  // 15/12: quem é vem da chave (cliente OAuth); os de fora nunca escolhem o próprio nome.
  const q = quemDoToken(bearer) || quemDoToken(key);
  const who = scope === 'fora' ? q : ((msg && msg.params && msg.params.clientInfo && msg.params.clientInfo.name) || (scope === 'hermes' ? 'hermes' : (q && q !== 'admin' && q !== 'legado' ? q : 'claude.ai')));
  const out = Array.isArray(msg) ? (await Promise.all(msg.map((x) => handleRpc(x, who, scope)))).filter(Boolean) : await handleRpc(msg, who, scope);
  if (out === null || (Array.isArray(out) && out.length === 0)) { res.writeHead(202).end(); return; }
  return json(res, 200, out);
});
server.listen(PORT, () => console.log(`[cortex-mcp] :${PORT} issuer=${ISSUER} write=${WRITE_ENABLED} oauth+token`));
