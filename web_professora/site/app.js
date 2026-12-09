// Professora Bora v2 (08/12/2026) — app web sem build.
// Conta Bora obrigatória (Edge Function `ferramentas`, contrato em docs/ferramentas/CONTRATO-SERVIDOR.md).
// A voz (Gemini Live direto do navegador, worklet de captura, ferramentas, religar, wake lock) vem da v1.
// ?simular=1 só existe para os testes: responde como o servidor, sem rede e sem microfone.
(() => {
'use strict';
const Q = new URLSearchParams(location.search);
const SIM = Q.get('simular') === '1';
const FN = 'https://ojykpzwqrtusfeakzrna.supabase.co/functions/v1/ferramentas';
const SUPA_URL = 'https://ojykpzwqrtusfeakzrna.supabase.co';
const SUPA_CHAVE = 'sb_publishable_ylfhSuS2D_JoKmtFY-x6-A_DlOgHhVP'; // chave pública (contrato)
const SUPA_JS = 'https://cdn.jsdelivr.net/npm/@supabase/supabase-js@2.45.4/+esm';
const WSURL = 'wss://generativelanguage.googleapis.com/ws/google.ai.generativelanguage.v1beta.GenerativeService.BidiGenerateContentConstrained';
const CRIAR_CONTA = 'https://boraguarda.com/app', APP_BORA = 'https://app.boraguarda.com';
const CH_ENTRADA = 'bora-entrada', CH_DADOS = 'prof-bora-v3', CH_V1 = 'prof-bora-v2', CH_VOZ = 'prof-bora-voz-';
const INTERVALOS = [0, 1, 2, 4, 7, 15, 30, 60];
const IOS = /iP(hone|ad|od)/.test(navigator.userAgent) || (navigator.platform === 'MacIntel' && navigator.maxTouchPoints > 1);
const D = window.DESENHOS;

// ---------- conteúdo ----------
const LINGUAS = {
  en: { nome: 'Inglês', en: 'English', ola: 'Hello', var: [['gb', 'Britânico', 'en-GB', 'British English'], ['us', 'Americano', 'en-US', 'American English']] },
  es: { nome: 'Espanhol', en: 'Spanish', ola: 'Hola', var: [['es', 'Espanha', 'es-ES', 'Spanish from Spain'], ['mx', 'América Latina', 'es-MX', 'Latin American Spanish']] },
  fr: { nome: 'Francês', en: 'French', ola: 'Bonjour', var: [['fr', 'França', 'fr-FR', 'French from France']] },
  de: { nome: 'Alemão', en: 'German', ola: 'Hallo', var: [['de', 'Alemanha', 'de-DE', 'Standard German']] },
  it: { nome: 'Italiano', en: 'Italian', ola: 'Ciao', var: [['it', 'Itália', 'it-IT', 'Standard Italian']] },
  pt: { nome: 'Português', en: 'Portuguese', ola: 'Olá', var: [['pt', 'Portugal', 'pt-PT', 'European Portuguese (Portugal)'], ['br', 'Brasil', 'pt-BR', 'Brazilian Portuguese']] },
};
const NATIVAS = {
  'pt-PT': { nome: 'Português (Portugal)', en: 'European Portuguese', fl: 'pt', bcp: 'pt-PT', alvo: 'pt' },
  'pt-BR': { nome: 'Português (Brasil)', en: 'Brazilian Portuguese', fl: 'br', bcp: 'pt-BR', alvo: 'pt' },
  en: { nome: 'English', en: 'English', fl: 'gb', bcp: 'en-GB', alvo: 'en' },
  es: { nome: 'Español', en: 'Spanish', fl: 'es', bcp: 'es-ES', alvo: 'es' },
  hi: { nome: 'हिन्दी · Hindi', en: 'Hindi', fl: 'in', bcp: 'hi-IN' },
  ne: { nome: 'नेपाली · Nepali', en: 'Nepali', fl: 'np', bcp: 'ne-NP' },
  ar: { nome: 'العربية · Árabe', en: 'Arabic', fl: 'ar', bcp: 'ar-SA' },
  uk: { nome: 'Українська · Ucraniano', en: 'Ukrainian', fl: 'ua', bcp: 'uk-UA' },
};
const PROFS = {
  sol: { nome: 'Sol', voz: 'Aoede', jeito: 'Alegre e calorosa', en: 'cheerful, warm and encouraging; smiles in her voice', tom: 1.2, amostra: 'Olá! Eu sou a Sol. Vamos aprender a falar, juntos?' },
  lia: { nome: 'Lia', voz: 'Kore', jeito: 'Calma e paciente', en: 'calm, very patient and very clear', tom: 1.0, amostra: 'Olá. Eu sou a Lia. Com calma, aprendes tudo.' },
  tome: { nome: 'Tomé', voz: 'Puck', jeito: 'Animado e brincalhão', en: 'energetic and playful, with small friendly jokes', tom: 0.75, amostra: 'Olá! Eu sou o Tomé. Bora falar?' },
};
const NIVEIS = [
  { id: 'A0', nome: 'Primeiras palavras', en: 'absolute beginner', cor: '#16A34A', e: '🌱', aulas: [
    ['a0-ola', '👋', 'Olá e adeus', 'greetings, hello and goodbye, please and thank you'],
    ['a0-naoperc', '🙉', 'Não percebi', 'survival phrases: I do not understand, can you repeat slowly please, do you speak Portuguese?'],
    ['a0-eu', '🙋', 'Eu sou…', 'introducing yourself: name, country, where you live'],
    ['a0-num', '🔢', 'Números', 'numbers from 0 to 20, prices and phone numbers'] ] },
  { id: 'A1', nome: 'O dia a dia', en: 'beginner', cor: '#0ea5e9', e: '☀️', aulas: [
    ['a1-familia', '👨‍👩‍👧', 'Família', 'talking about your family'],
    ['a1-horas', '🕒', 'Horas e dias', 'telling the time, days of the week, making an appointment'],
    ['a1-comida', '🍎', 'Comida', 'food and drinks you like, ordering simple things'],
    ['a1-caminho', '🧭', 'O caminho', 'asking and understanding directions'] ] },
  { id: 'A2', nome: 'Resolver coisas', en: 'elementary', cor: '#8b5cf6', e: '🧰', aulas: [
    ['a2-loja', '🛍️', 'Na loja', 'shopping: sizes, prices, paying, returning something'],
    ['a2-autocarro', '🚌', 'Transportes', 'bus, train and taxi: tickets, times, stops'],
    ['a2-casa', '🏠', 'A casa', 'renting a room or flat, problems in the house'],
    ['a2-saude', '💊', 'Saúde', 'pharmacy and simple health problems'] ] },
  { id: 'B1', nome: 'Conversar', en: 'intermediate', cor: '#F97316', e: '💬', aulas: [
    ['b1-trabalho', '💼', 'No trabalho', 'talking with your boss and colleagues, tasks and shifts'],
    ['b1-contar', '📖', 'Contar o que aconteceu', 'telling a story in the past'],
    ['b1-planos', '🗓️', 'Planos', 'talking about plans and the future'],
    ['b1-opiniao', '🤔', 'Dar opinião', 'giving and asking for opinions, agreeing and disagreeing politely'] ] },
  { id: 'B2', nome: 'À vontade', en: 'upper intermediate', cor: '#e11d48', e: '🚀', aulas: [
    ['b2-reclamar', '📢', 'Reclamar bem', 'making a complaint and solving a problem politely but firmly'],
    ['b2-telefone', '📞', 'Ao telefone', 'phone calls: booking, asking for information, leaving a message'],
    ['b2-noticias', '📰', 'Notícias', 'talking about news and what is happening'],
    ['b2-debate', '⚖️', 'Discutir ideias', 'arguing a point, giving reasons and examples'] ] },
  { id: 'C1', nome: 'Como um nativo', en: 'advanced', cor: '#0f766e', e: '🏆', aulas: [
    ['c1-reuniao', '👥', 'Reuniões', 'taking part in a work meeting'],
    ['c1-apresentar', '🎤', 'Apresentar', 'presenting an idea clearly to a group'],
    ['c1-expressoes', '😄', 'Expressões', 'idioms, humour and natural expressions'],
    ['c1-entrevista', '🤝', 'Entrevista difícil', 'a demanding job interview with tricky questions'] ] },
];
const AULAS = NIVEIS.flatMap((n) => n.aulas.map((a) => ({ id: a[0], e: a[1], nome: a[2], en: a[3], nivel: n })));
const TEMAS = [
  { id: 'trabalho', nome: 'Trabalho', dica: 'Falar com o chefe', en: 'first day at a new job', papel: 'his new manager, showing him the job and giving instructions', ele: 'the new worker' },
  { id: 'viagem', nome: 'Viagem', dica: 'Aeroporto e hotel', en: 'arriving at a hotel after a flight', papel: 'the hotel receptionist checking him in', ele: 'the guest' },
  { id: 'medico', nome: 'Médico', dica: 'Dizer o que dói', en: 'an appointment at the health centre', papel: 'the doctor asking what is wrong', ele: 'the patient' },
  { id: 'compras', nome: 'Compras', dica: 'Loja e mercado', en: 'shopping in a supermarket', papel: 'the shop assistant and then the cashier', ele: 'the customer' },
  { id: 'entregas', nome: 'Entregas', dica: 'Entregar uma encomenda', en: 'delivering an order to a customer', papel: 'the customer who opens the door (address problem, missing item, tip)', ele: 'the delivery driver' },
  { id: 'restaurante', nome: 'Restaurante', dica: 'Pedir e pagar', en: 'eating at a restaurant', papel: 'the waiter', ele: 'the customer ordering and paying' },
  { id: 'entrevista', nome: 'Entrevista', dica: 'Entrevista de emprego', en: 'a job interview', papel: 'the interviewer', ele: 'the candidate' },
];

// ---------- dados ----------
const hoje = () => diaDe(new Date());
const diaDe = (d) => `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`;
const maisDias = (dia, n) => { const d = new Date(dia + 'T12:00:00'); d.setDate(d.getDate() + n); return diaDe(d); };
const CURSO = () => ({ perfil: null, aulas: 0, frases: [], fracos: '', proximo: '', resumos: [], feitas: {}, temas: {}, variante: '', livres: 0, revisoes: 0 });
const DEFS = () => ({ devagar: false, legendas: false, esc: 1, voz: true, lembrete: false, hora: '19:00' });
const VAZIO = () => ({ versao: 3, atualizado_em: 0, nativa: 'pt-PT', lingua: '', prof: '', cursos: {}, dias: [], defs: DEFS(), retomar: null });
const lerLocal = (k) => { try { return JSON.parse(localStorage.getItem(k) || 'null'); } catch { return null; } };
const gravarLocal = (k, v) => { try { localStorage.setItem(k, JSON.stringify(v)); } catch {} };
function normalizar(d) {
  const n = { ...VAZIO(), ...(d && typeof d === 'object' ? d : {}) };
  n.defs = { ...DEFS(), ...(n.defs || {}) };
  if (!n.cursos || typeof n.cursos !== 'object') n.cursos = {};
  for (const k of Object.keys(n.cursos)) {
    const c = { ...CURSO(), ...n.cursos[k] };
    c.frases = (Array.isArray(c.frases) ? c.frases : []).filter((f) => f && f.t);
    for (const x of ['resumos']) if (!Array.isArray(c[x])) c[x] = [];
    for (const x of ['feitas', 'temas']) if (!c[x] || typeof c[x] !== 'object') c[x] = {};
    n.cursos[k] = c;
  }
  if (!Array.isArray(n.dias)) n.dias = [];
  return n;
}
function deV1(v) { // traz as aulas da v1 (uma só língua) para o curso certo
  const p = v.perfil || {}; const l = String(p.language || '').toLowerCase();
  const cod = /ingl|engl/.test(l) ? 'en' : /espanh|spani/.test(l) ? 'es' : /franc|french/.test(l) ? 'fr' : /alem|germ/.test(l) ? 'de' : /ital/.test(l) ? 'it' : /portug/.test(l) ? 'pt' : 'en';
  const d = VAZIO(); d.lingua = cod; d.nativa = /brasil/i.test(p.native_language || '') ? 'pt-BR' : 'pt-PT';
  d.cursos[cod] = { ...CURSO(), perfil: v.perfil || null, aulas: v.aulas || 0, frases: (v.frases || []).map((f) => typeof f === 'string' ? { t: f, s: '', e: '', c: 1, p: hoje() } : f), fracos: v.fracos || '', proximo: v.proximo || '', resumos: v.resumos || [] };
  d.dias = v.dias || []; d.atualizado_em = 1; return d;
}
let dados = (() => { const s = lerLocal(CH_DADOS); if (s) return normalizar(s); const v1 = lerLocal(CH_V1); return v1 ? normalizar(deV1(v1)) : VAZIO(); })();
let entrada = ''; try { entrada = localStorage.getItem(CH_ENTRADA) || ''; } catch {}
if (!/^[0-9a-f]{64}$/.test(entrada)) entrada = '';
function novaEntrada() {
  if (entrada) return entrada;
  const u = new Uint8Array(32); crypto.getRandomValues(u);
  entrada = [...u].map((x) => x.toString(16).padStart(2, '0')).join('');
  try { localStorage.setItem(CH_ENTRADA, entrada); } catch {}
  return entrada;
}
const curso = (l = dados.lingua) => { if (!l) return CURSO(); if (!dados.cursos[l]) dados.cursos[l] = CURSO(); return dados.cursos[l]; };
const varDe = (l = dados.lingua) => { const L = LINGUAS[l]; if (!L) return null; const c = curso(l); return L.var.find((v) => v[0] === c.variante) || (l === 'pt' && dados.nativa === 'pt-BR' ? L.var[1] : L.var[0]); };
const prof = () => PROFS[dados.prof] || PROFS.sol;
let est = null; // estado devolvido pelo servidor
let timerSync = null;
function guardar(mudou = true) {
  if (mudou) dados.atualizado_em = Date.now();
  gravarLocal(CH_DADOS, dados);
  if (mudou && entrada && est) { clearTimeout(timerSync); timerSync = setTimeout(enviarProgresso, 1500); }
  escreverLembrete();
}

// ---------- servidor ----------
async function api(action, extra = {}) {
  const body = { action, entrada, ...extra };
  let j;
  if (SIM) j = await simular(body);
  else { const r = await fetch(/^pacote_/.test(action) ? FN + '-pacote' : FN, { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(body) }); j = await r.json(); }
  if (j && j.ok === false && j.motivo === 'sem_conta' && !/^entrar/.test(action)) setTimeout(() => { if (!tela || tela.nome !== 'entrada') irEntrada(); }, 0);
  return j || { ok: false, motivo: 'erro' };
}
async function enviarProgresso() { try { await api('progresso_guardar', { ferramenta: 'professora', dados }); } catch {} }
async function lerProgresso() {
  try {
    const j = await api('progresso_ler', { ferramenta: 'professora' });
    if (!j.ok) return;
    const r = j.dados && typeof j.dados === 'object' ? j.dados : null;
    if (r && (r.atualizado_em || 0) > (dados.atualizado_em || 0)) { dados = normalizar(r); guardar(false); }
    else if ((dados.atualizado_em || 0) > ((r && r.atualizado_em) || 0)) enviarProgresso();
  } catch {}
}
addEventListener('pagehide', () => {
  if (SIM || !entrada || !est) return;
  try { navigator.sendBeacon(FN, new Blob([JSON.stringify({ action: 'progresso_guardar', entrada, ferramenta: 'professora', dados })], { type: 'text/plain' })); } catch {}
});
function aplicarEstado(j) {
  if (!j || !j.ok) return;
  est = j;
  if (j.professora) { segHoje = j.professora.segundos_hoje || 0; limiteSeg = j.professora.limite_segundos || 0; }
  if (j.bonus && j.bonus.minutos) { aviso(`🎁 Ganhaste mais ${j.bonus.minutos} minutos!`); dizer(`Boa notícia! Ganhaste mais ${j.bonus.minutos} minutos hoje.`); }
  desenharAnel();
}

// ---------- simulador (só com ?simular=1, para os testes) ----------
const SIMK = 'prof-sim-servidor';
function simEstadoServ() {
  let s = null; try { s = JSON.parse(sessionStorage.getItem(SIMK) || 'null'); } catch {}
  if (!s) s = { entradas: [], usados: Number(Q.get('usados') || 0) * 60, limite: Number(Q.get('min') ?? 10) * 60, pagar: Q.get('pagar') === '1', pacote: Q.get('pacote') === '1', convite: Q.get('convite') !== '0', total: Q.get('total') === '1', saldo: Number(Q.get('saldo') ?? 240), progresso: null, confirmar: 0 };
  return s;
}
function simGuardarServ(s) { try { sessionStorage.setItem(SIMK, JSON.stringify(s)); } catch {} }
function simEstado(s) {
  return { ok: true, nome: 'Ana', bloqueado: false,
    professora: { ligada: true, segundos_hoje: s.usados, limite_segundos: s.limite },
    tradutor_premium: { ligado: true, segundos_hoje: 0, limite_segundos: 600 }, tradutor_poupanca: { ligado: true, pedidos_hoje: 0, limite_pedidos: 0 },
    tokens: { saldo: s.saldo, usaveis: Math.floor(s.saldo / 2) },
    pagar_tokens: { ligado: s.pagar, tokens_por_minuto: 5, opcoes: [10, 30] },
    pacote: { ligado: s.pacote, minutos: 60, preco_cents: 199 },
    convite: { ligado: s.convite, minutos: 20, codigo: 'BORA-ANA-1A2B', link: 'https://boraguarda.com/c/BORA-ANA-1A2B' }, bonus: null };
}
async function simular(b) {
  await new Promise((r) => setTimeout(r, 60));
  const s = simEstadoServ(); const tem = s.entradas.includes(b.entrada);
  const fim = (x) => { simGuardarServ(s); return x; };
  switch (b.action) {
    case 'entrar_bilhete': if (!/^[0-9a-f]{32}$/.test(b.bilhete || '')) return { ok: false, motivo: 'bilhete' }; s.entradas.push(b.entrada); return fim(simEstado(s));
    case 'entrar_codigo': if (b.codigo !== '123456') return { ok: false, motivo: 'codigo' }; s.entradas.push(b.entrada); return fim(simEstado(s));
    case 'entrar_senha': if (b.jwt !== 'sim-jwt') return { ok: false, motivo: 'senha' }; s.entradas.push(b.entrada); return fim(simEstado(s));
  }
  if (!tem) return { ok: false, motivo: 'sem_conta' };
  const resto = () => Math.max(0, s.limite - s.usados);
  switch (b.action) {
    case 'estado': return simEstado(s);
    case 'sair': s.entradas = s.entradas.filter((e) => e !== b.entrada); return fim({ ok: true });
    case 'token':
      if (s.total) return { ok: false, motivo: 'limite_total' };
      if (resto() <= 0) return { ok: false, motivo: 'limite_dia', segundos_hoje: s.usados, limite_segundos: s.limite };
      return { ok: true, token: 'sim', sessao: 'sim-' + Date.now(), modelo: 'models/sim', sessao_segundos: 900, restante_segundos: resto(), segundos_hoje: s.usados, limite_segundos: s.limite };
    case 'pulso': s.usados += Math.max(0, Number(b.segundos) || 0); return fim({ ok: true, restante_segundos: resto(), segundos_hoje: s.usados, limite_segundos: s.limite, desligado: false });
    case 'progresso_ler': return { ok: true, dados: s.progresso, atualizado_em: s.progresso?.atualizado_em || 0 };
    case 'progresso_guardar': s.progresso = b.dados; return fim({ ok: true });
    case 'pagar_tokens': {
      if (!s.pagar) return { ok: false, motivo: 'desligado' };
      const custo = (b.minutos || 0) * 5;
      if (custo > s.saldo) return { ok: false, motivo: 'saldo' };
      if (custo > Math.floor(s.saldo / 2)) return { ok: false, motivo: 'metade' };
      s.saldo -= custo; s.limite += b.minutos * 60; return fim({ ok: true, minutos: b.minutos, tokens_gastos: custo, estado: simEstado(s) });
    }
    case 'pacote_mbway': if (!s.pacote) return { ok: false, motivo: 'desligado' }; s.confirmar = 0; return fim({ ok: true, payment_intent_id: 'pi_sim' });
    case 'pacote_confirmar': s.confirmar++; if (s.confirmar < 2) return fim({ ok: false, motivo: 'pendente' }); s.limite += 3600; return fim({ ok: true, minutos: 60 });
  }
  return { ok: false, motivo: 'erro' };
}
window.__simServ = { ler: simEstadoServ, mudar: (o) => { const s = simEstadoServ(); Object.assign(s, o); simGuardarServ(s); } };

// ---------- voz do aparelho (avisos e ajuda para quem não lê) ----------
function dizer(txt, bcp, tom) {
  if (!txt) return;
  if (!bcp && !dados.defs.voz) return;
  try {
    const u = new SpeechSynthesisUtterance(txt);
    u.lang = bcp || (NATIVAS[dados.nativa] || NATIVAS['pt-PT']).bcp;
    u.rate = dados.defs.devagar ? 0.8 : 0.95; if (tom) u.pitch = tom;
    speechSynthesis.cancel(); speechSynthesis.speak(u);
  } catch {}
}

// ---------- sons curtos ----------
let ctxOut = null, destino = null, saidaIOS = null;
function som(tipo) {
  try {
    ctxOut = ctxOut || new (window.AudioContext || window.webkitAudioContext)();
    const notas = { liga: [523, 784], caiu: [523, 330], volta: [392, 523, 659], guardado: [659, 784, 1047], fim: [392, 262], erro: [220, 196], medalha: [523, 659, 784, 1047] }[tipo] || [440];
    let t = ctxOut.currentTime + 0.02;
    for (const f of notas) {
      const o = ctxOut.createOscillator(), g = ctxOut.createGain();
      o.type = 'sine'; o.frequency.value = f; g.gain.setValueAtTime(0.0001, t); g.gain.exponentialRampToValueAtTime(0.25, t + 0.02); g.gain.exponentialRampToValueAtTime(0.0001, t + 0.22);
      o.connect(g); g.connect(destino || ctxOut.destination); o.start(t); o.stop(t + 0.25); t += 0.16;
    }
  } catch {}
}

// ---------- utilidades de ecrã ----------
const $ = (id) => document.getElementById(id);
const esc = (s) => String(s ?? '').replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
let IMGS = new Set();
fetch('img/lista.json', { cache: 'no-cache' }).then((r) => r.ok ? r.json() : []).then((l) => { if (Array.isArray(l)) IMGS = new Set(l); }).catch(() => {});
const ilu = (nome, svg, cls = '') => `<span class="ilu ${cls}">${svg || ''}${IMGS.has(nome) ? `<img src="img/${esc(nome)}.webp" alt="" loading="lazy">` : ''}</span>`;
const flag = (k) => `<span class="fl">${D.BANDEIRA[k] || D.BANDEIRA.gb}</span>`;
const IC_VOLTAR = '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.6" stroke-linecap="round" stroke-linejoin="round"><path d="M15 5l-7 7 7 7"/></svg>';
const btnVoltar = '<button class="ic" type="button" data-a="voltar" aria-label="Voltar">' + IC_VOLTAR + '</button>';
const btnOuvir = (txt) => `<button class="ic" type="button" data-a="ouvir" data-v="${esc(txt)}" aria-label="Ouvir o que diz este ecrã"><span class="e">🔊</span></button>`;
function aviso(t) { document.querySelector('.aviso')?.remove(); const d = document.createElement('div'); d.className = 'aviso'; d.setAttribute('role', 'status'); d.textContent = t; document.body.append(d); setTimeout(() => d.remove(), 3200); }
function aplicarDefs() { document.documentElement.style.setProperty('--esc', String(dados.defs.esc || 1)); }

// ---------- contas: sequência, revisão, níveis, medalhas ----------
function sequencia() {
  const dias = new Set(dados.dias); let n = 0, gelo = 1, d = hoje();
  if (!dias.has(d)) d = maisDias(d, -1);
  for (let i = 0; i < 400; i++) {
    if (dias.has(d)) { n++; if (n % 7 === 0) gelo++; }
    else if (gelo > 0 && n > 0 && dias.has(maisDias(d, -1))) gelo--; // dia de descanso: um dia falhado por semana não parte a sequência
    else break;
    d = maisDias(d, -1);
  }
  return n;
}
const diasMes = () => { const m = hoje().slice(0, 7); return dados.dias.filter((d) => d.startsWith(m)).length; };
const paraRever = (c = curso()) => { const h = hoje(); return c.frases.filter((f) => (f.p || h) <= h).sort((a, b) => (a.p || '').localeCompare(b.p || '')).slice(0, 8); };
const aulaAtual = (c = curso()) => AULAS.find((a) => !c.feitas[a.id]) || AULAS[AULAS.length - 1];
const estrelas = (l) => { const c = dados.cursos[l]; if (!c) return 0; return NIVEIS.filter((n) => n.aulas.some((a) => c.feitas[a[0]])).length; };
function marcar(textos, certo) {
  const set = new Set((textos || []).map((t) => String(t).trim().toLowerCase()));
  for (const f of curso().frases) if (set.has(f.t.trim().toLowerCase())) { f.c = certo ? Math.min((f.c || 0) + 1, INTERVALOS.length - 1) : 1; f.p = maisDias(hoje(), INTERVALOS[f.c]); }
}
const total = (k) => Object.values(dados.cursos).reduce((s, c) => s + (typeof k === 'function' ? k(c) : (c[k] || 0)), 0);
const MEDALHAS = [
  ['d3', '3 dias', '🔥', '#fdba74', '#F97316', () => dados.dias.length >= 3],
  ['d7', '7 dias', '🔥', '#fb923c', '#c2410c', () => dados.dias.length >= 7],
  ['d30', '30 dias', '🌟', '#fcd34d', '#b45309', () => dados.dias.length >= 30],
  ['d100', '100 dias', '👑', '#fde68a', '#7c3aed', () => dados.dias.length >= 100],
  ['aula1', '1.ª aula', '🎓', '#86efac', '#16A34A', () => total('aulas') >= 1],
  ['tema1', '1.º tema', '🎭', '#c4b5fd', '#7c3aed', () => total((c) => Object.keys(c.temas).length) >= 1],
  ['livre', 'Conversa livre', '🗣️', '#93c5fd', '#2563eb', () => total('livres') >= 1],
  ['revisao', 'Revisão', '🔁', '#fde68a', '#ca8a04', () => total('revisoes') >= 1],
  ['f10', '10 frases', '💬', '#a7f3d0', '#059669', () => total((c) => c.frases.length) >= 10],
  ['f50', '50 frases', '💬', '#6ee7b7', '#047857', () => total((c) => c.frases.length) >= 50],
  ['f100', '100 frases', '💯', '#34d399', '#065f46', () => total((c) => c.frases.length) >= 100],
  ['a0', 'Nível A0', '🌱', '#bbf7d0', '#16A34A', () => Object.values(dados.cursos).some((c) => NIVEIS[0].aulas.every((a) => c.feitas[a[0]]))],
  ['duas', '2 línguas', '🌍', '#bae6fd', '#0369a1', () => Object.values(dados.cursos).filter((c) => c.frases.length).length >= 2],
];
const ganhas = () => MEDALHAS.filter((m) => m[5]()).map((m) => m[0]);

// =====================================================================
// ECRÃS
// =====================================================================
let pilha = [];
let tela = null;
function ir(nome, arg, substituir) {
  if (ligado && nome !== 'aula') return;
  if (substituir && pilha.length) pilha[pilha.length - 1] = { nome, arg };
  else { pilha.push({ nome, arg }); try { history.pushState({ n: pilha.length }, ''); } catch {} }
  desenhar(true);
}
function irRaiz(nome, arg) { pilha = [{ nome, arg }]; try { history.replaceState({ n: 1 }, ''); } catch {} desenhar(true); }
function voltar() { if (pilha.length > 1) history.back(); else irRaiz('inicio'); }
addEventListener('popstate', () => {
  if (ligado) { terminar(); try { history.pushState({ n: pilha.length }, ''); } catch {} return; }
  if (document.querySelector('.veu')) { fecharFolha(); try { history.pushState({ n: pilha.length }, ''); } catch {} return; }
  if (pilha.length > 1) pilha.pop();
  desenhar(true);
});
function desenhar(falar) {
  let t = pilha[pilha.length - 1] || { nome: 'entrada' };
  if (!LINGUAS[dados.lingua] && !['entrada', 'linguas', 'profs', 'fim'].includes(t.nome)) { t = { nome: 'linguas', arg: { onb: 1 } }; pilha = [t]; }
  tela = t;
  fecharFolha();
  const raiz = $('raiz');
  if (t.nome === 'aula') { raiz.innerHTML = ''; $('ecAula').hidden = false; prepararAula(); return; }
  $('ecAula').hidden = true;
  const r = TELAS[t.nome](t.arg || {});
  raiz.innerHTML = `<section class="ec entra ec-${t.nome}" aria-label="${esc(r.titulo)}">${r.html}</section>`;
  if (falar && r.diz && interagiu) dizer(r.diz);
  r.depois?.();
}
let interagiu = false;
addEventListener('pointerdown', () => { interagiu = true; }, { capture: true, once: true });

const barra = (titulo, diz, extra = '') => `<header class="barra">${pilha.length > 1 ? btnVoltar : ''}<h1>${esc(titulo)}</h1>${extra}${btnOuvir(diz)}</header>`;

const TELAS = {};
// ---------- entrada ----------
let codigo = '', entrandoMsg = '';
TELAS.entrada = (a) => {
  const modo = a.modo || 'menu';
  if (modo === 'codigo') {
    const diz = 'Abre o Bora no outro telemóvel, toca em Ferramentas e depois em Entrar noutro aparelho. Marca aqui os seis números.';
    return { titulo: 'Código', diz, html: `${barra('Código do Bora', diz)}<div class="corpo">
      <p class="dica">No Bora: <b>Ferramentas → Entrar noutro aparelho</b>. Marca os 6 números.</p>
      <div class="caixas" id="caixas" aria-live="polite"></div>
      <div class="msg" id="msgE" aria-live="polite"></div>
      <div class="teclado" id="teclado">${['1', '2', '3', '4', '5', '6', '7', '8', '9', '⌫', '0', '✔'].map((k) => `<button class="tecla${k === '✔' ? ' ok' : ''}" type="button" data-a="tecla" data-v="${k}" aria-label="${k === '✔' ? 'Confirmar' : k === '⌫' ? 'Apagar' : k}">${k}</button>`).join('')}</div>
    </div>`, depois: () => { codigo = ''; desenharCaixas(); } };
  }
  if (modo === 'senha') {
    const diz = 'Escreve o email e a senha da tua conta Bora e toca em Entrar.';
    return { titulo: 'Email', diz, html: `${barra('Email e senha', diz)}<div class="corpo">
      <form id="fSenha" class="lista" autocomplete="on">
        <label class="campo"><span><span class="e">✉️</span> Email</span><input id="iEmail" type="email" inputmode="email" autocomplete="username" required></label>
        <label class="campo"><span><span class="e">🔒</span> Senha</span><input id="iSenha" type="password" autocomplete="current-password" required></label>
        <button class="btn" type="submit" id="bSenha"><span class="e">➡️</span> Entrar</button>
        <div class="msg" id="msgE" aria-live="polite"></div>
      </form>
    </div>`, depois: () => { $('fSenha').onsubmit = (e) => { e.preventDefault(); entrarSenha(); }; } };
  }
  const diz = 'Olá! Para aprender com a Professora Bora, entra com a tua conta Bora. Toca no botão verde se tens o código de seis números. Toca no envelope para entrar com email e senha. Se ainda não tens conta, toca no último botão.';
  return { titulo: 'Entrar', diz, html: `<header class="barra"><h1>Professora Bora</h1>${btnOuvir(diz)}</header><div class="corpo">
    <div class="heroE">${ilu('entrada', D.OUTROS.entrada)}<h2>Aprende a falar outra língua</h2><p>Só com a voz. Entra com a tua conta Bora.</p></div>
    <button class="grande prim" type="button" data-a="eCodigo"><span class="bola e">🔢</span><span>Tenho um código<small>6 números do Bora</small></span></button>
    <button class="grande" type="button" data-a="eSenha"><span class="bola e" style="background:var(--sky)">✉️</span><span>Email e senha<small>Da conta Bora</small></span></button>
    <a class="grande" href="${CRIAR_CONTA}" target="_blank" rel="noopener" data-diz="Criar conta no Bora"><span class="bola e" style="background:var(--orangeS)">➕</span><span>Criar conta no Bora<small>É grátis</small></span></a>
    <div class="msg" id="msgE" aria-live="polite">${esc(entrandoMsg)}</div>
  </div>` };
};
function desenharCaixas() {
  const c = $('caixas'); if (!c) return;
  c.innerHTML = Array.from({ length: 6 }, (_, i) => `<b class="${i === codigo.length ? 'at' : ''}">${codigo[i] || ''}</b>`).join('');
}
function msgE(t, erro) { const m = $('msgE'); if (m) { m.textContent = t; m.className = 'msg' + (erro ? ' erro' : ''); } }
async function tecla(k) {
  if (k === '⌫') { codigo = codigo.slice(0, -1); return desenharCaixas(); }
  if (k !== '✔') { if (codigo.length < 6) codigo += k; desenharCaixas(); if (codigo.length < 6) return; }
  if (codigo.length !== 6) { som('erro'); msgE('Faltam números', true); return dizer('Faltam números. São seis.'); }
  msgE('⏳ A entrar…');
  novaEntrada();
  let j; try { j = await api('entrar_codigo', { codigo }); } catch { j = { ok: false, motivo: 'rede' }; }
  if (j.ok) return entrou(j);
  codigo = ''; desenharCaixas(); som('erro');
  const t = j.motivo === 'rede' ? 'Sem internet. Tenta outra vez.' : 'Esse código não está certo ou já passou o tempo. Pede outro no Bora.';
  msgE(j.motivo === 'rede' ? '📵 Sem internet' : '❌ Código errado', true); dizer(t);
}
async function entrarSenha() {
  const email = $('iEmail').value.trim(), senha = $('iSenha').value;
  if (!email || !senha) return;
  $('bSenha').disabled = true; msgE('⏳ A entrar…');
  novaEntrada();
  try {
    let jwt = '', sb = null;
    if (SIM) jwt = senha === '123456' ? 'sim-jwt' : '';
    else {
      const { createClient } = await import(SUPA_JS);
      // sem guardar a sessão do Supabase na página; no fim só sai DESTE aparelho (scope local), para não desligar o Bora App
      sb = createClient(SUPA_URL, SUPA_CHAVE, { auth: { persistSession: false, autoRefreshToken: false, detectSessionInUrl: false } });
      const { data, error } = await sb.auth.signInWithPassword({ email, password: senha });
      jwt = (!error && data?.session?.access_token) || '';
    }
    if (!jwt) return falhouSenha();
    const j = await api('entrar_senha', { jwt });
    if (sb) sb.auth.signOut({ scope: 'local' }).catch(() => {});
    if (j.ok) entrou(j); else falhouSenha();
  } catch { falhouSenha(true); }
}
function falhouSenha(rede) {
  const b = $('bSenha'); if (b) b.disabled = false;
  som('erro'); msgE(rede ? '📵 Sem internet' : '❌ Email ou senha errados', true);
  dizer(rede ? 'Sem internet. Tenta outra vez.' : 'O email ou a senha não estão certos.');
}
function irEntrada(msg) {
  if (ligado) parar(true);
  est = null; entrandoMsg = msg || '';
  irRaiz('entrada', { modo: 'menu' });
}
async function entrou(j) {
  aplicarEstado(j); som('guardado');
  await lerProgresso();
  aplicarDefs();
  if (!dados.lingua) { irRaiz('linguas', { onb: 1 }); dizer(`Olá${j.nome ? ' ' + j.nome : ''}! Que língua queres aprender? Toca na bandeira.`); }
  else { irRaiz('inicio'); dizer(`Olá${j.nome ? ' ' + j.nome : ''}! Bem-vindo de volta.`); }
}

// ---------- início ----------
function anelHtml(id) {
  return `<button class="anel" id="${id}" type="button" data-a="minutos" aria-label="Minutos que faltam hoje"><svg viewBox="0 0 52 52"><circle class="f" cx="26" cy="26" r="22"/><circle class="p" cx="26" cy="26" r="22" stroke-dasharray="0 200"/></svg><b>–<small>min</small></b></button>`;
}
function restaMin() { return Math.max(0, Math.floor((limiteSeg - segHoje) / 60)); }
function desenharAnel() {
  for (const el of document.querySelectorAll('.anel')) {
    const frac = limiteSeg ? Math.max(0, Math.min(1, (limiteSeg - segHoje) / limiteSeg)) : 0;
    el.querySelector('.p').setAttribute('stroke-dasharray', `${(frac * 138.2).toFixed(1)} 200`);
    el.querySelector('b').innerHTML = `${est || limiteSeg ? restaMin() : '–'}<small>min</small>`;
    el.classList.toggle('pouco', frac < 0.3);
    el.setAttribute('aria-label', `Faltam ${restaMin()} minutos hoje`);
  }
}
TELAS.inicio = () => {
  const L = LINGUAS[dados.lingua], c = curso(), v = varDe(), P = prof(), a = aulaAtual(), nRever = paraRever().length;
  const seq = sequencia(), mes = diasMes(), set = new Set(dados.dias);
  const semana = Array.from({ length: 7 }, (_, i) => { const d = maisDias(hoje(), i - 6); const dt = new Date(d + 'T12:00:00'); return `<div><i class="${set.has(d) ? 'f' : ''} ${i === 6 ? 'h' : ''}">${set.has(d) ? '✓' : ''}</i>${'DSTQQSS'[dt.getDay()]}</div>`; }).join('');
  const diz = `Estás a aprender ${L.nome}. Hoje tens ${restaMin()} minutos. Toca no botão verde grande para começar a aula ${a.nome}. Em baixo tens o mapa, os temas, a conversa livre, a revisão e o teu progresso.`;
  return { titulo: 'Início', diz, html: `<header class="barra topo">
      <button class="bandeira" type="button" data-a="linguas" aria-label="Mudar de língua. Agora: ${esc(L.nome)}">${flag(v[0])}${esc(L.nome)}</button>
      <span class="esp"></span>${anelHtml('anelI')}
      <button class="ic" type="button" data-a="defs" aria-label="Definições"><span class="e">⚙️</span></button>
    </header>
    <div class="corpo">
      <section class="hero">
        ${ilu('prof-' + (dados.prof || 'sol'), D.PROF[dados.prof] || D.PROF.sol)}
        <div><span class="nivel"><span class="e">${a.nivel.e}</span>${a.nivel.id} · ${esc(a.nivel.nome)}</span><h2>${c.aulas || c.frases.length ? 'Continuar' : 'Primeira aula'}: ${esc(a.nome)}</h2><p>Com ${esc(P.nome)}. Toca e fala.</p></div>
        <button class="falar" type="button" data-a="comecarAula" data-v="${a.id}"><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><rect x="9" y="3" width="6" height="11" rx="3"/><path d="M5 11a7 7 0 0 0 14 0M12 18v3"/></svg>Começar a aula</button>
      </section>
      <div class="pilulas" aria-label="Os teus dias"><span class="chip"><span class="e">🔥</span>${seq} ${seq === 1 ? 'dia seguido' : 'dias seguidos'}</span><span class="chip"><span class="e">📅</span>${mes} este mês</span><span class="chip"><span class="e">💬</span>${c.frases.length}</span></div>
      <div class="semana" aria-hidden="true">${semana}</div>
      <div class="atalhos">
        <button class="at" type="button" data-a="ir" data-v="mapa">${ilu('ic-mapa', D.OUTROS.mapa)}<span>Mapa<small>Do zero ao avançado</small></span></button>
        <button class="at" type="button" data-a="ir" data-v="temas">${ilu('ic-temas', D.OUTROS.temas)}<span>Temas<small>Vida real</small></span></button>
        <button class="at" type="button" data-a="livre">${ilu('ic-conversa', D.OUTROS.conversa)}<span>Conversa livre<small>Falar à vontade</small></span></button>
        <button class="at" type="button" data-a="revisao">${nRever ? `<span class="badge">${nRever}</span>` : ''}${ilu('ic-revisao', D.OUTROS.revisao)}<span>Revisão de hoje<small>${nRever ? nRever + ' para lembrar' : 'Tudo em dia'}</small></span></button>
        <button class="at" type="button" data-a="ir" data-v="progresso">${ilu('ic-progresso', D.OUTROS.progresso)}<span>Progresso<small>Medalhas e a tua voz</small></span></button>
        <button class="at" type="button" data-a="ir" data-v="profs">${ilu('prof-' + (dados.prof || 'sol'), D.PROF[dados.prof] || D.PROF.sol)}<span>Professora<small>${esc(P.nome)}</small></span></button>
      </div>
    </div>`, depois: desenharAnel };
};

// ---------- línguas ----------
TELAS.linguas = (a) => {
  const nat = NATIVAS[dados.nativa];
  const alvos = Object.keys(LINGUAS).filter((k) => k !== nat.alvo).sort((x, y) => (nat.alvo === 'pt' ? 0 : (x === 'pt' ? -1 : y === 'pt' ? 1 : 0)));
  const diz = 'Que língua queres aprender? Toca na bandeira. Cada língua guarda o seu progresso, nunca se apaga nada. Em cima podes dizer que língua tu falas.';
  return { titulo: 'Línguas', diz, html: `${barra(a.onb ? 'Bem-vindo!' : 'Línguas', diz)}<div class="corpo">
    <div class="tit2"><span class="e">🗣️</span> Eu falo</div>
    <div class="pilulas">${Object.entries(NATIVAS).map(([k, n]) => `<button class="pil ${k === dados.nativa ? 'sel' : ''}" type="button" data-a="nativa" data-v="${k}" aria-pressed="${k === dados.nativa}">${flag(n.fl)}${esc(n.nome)}</button>`).join('')}</div>
    <div class="tit2"><span class="e">🎯</span> Quero aprender</div>
    <div class="lista">${alvos.map((k) => { const L = LINGUAS[k], c = dados.cursos[k], st = estrelas(k), v = varDe(k);
      return `<button class="ling ${k === dados.lingua ? 'sel' : ''}" type="button" data-a="lingua" data-v="${k}" data-onb="${a.onb ? 1 : ''}" aria-pressed="${k === dados.lingua}">${flag(v[0])}<span><b>${esc(L.nome)}</b><small>${c && c.frases.length ? c.frases.length + ' frases' : 'Começar do zero'}</small></span><span class="estrelas" aria-label="${st} de 6 níveis">${'★'.repeat(st)}${'☆'.repeat(6 - st)}</span></button>`; }).join('')}</div>
  </div>` };
};

// ---------- professoras ----------
TELAS.profs = (a) => {
  const diz = 'Escolhe a tua professora. Toca numa cara para ouvir. Podes trocar quando quiseres, sem perder nada.';
  return { titulo: 'Professora', diz, html: `${barra('Escolhe a professora', diz)}<div class="corpo">
    <div class="profs">${Object.entries(PROFS).map(([k, P]) => `<button class="prof ${k === (dados.prof || (a.onb ? '' : 'sol')) ? 'sel' : ''}" type="button" data-a="prof" data-v="${k}" aria-pressed="${k === dados.prof}">${ilu('prof-' + k, D.PROF[k])}<b>${esc(P.nome)}</b><small>${esc(P.jeito)}</small><span class="ouvir"><span class="e">🔊</span> Ouvir</span></button>`).join('')}</div>
    ${a.onb ? `<button class="btn" type="button" data-a="onbFim" ${dados.prof ? '' : 'disabled'} id="bOnb"><span class="e">✅</span> Começar</button>` : `<button class="btn sec" type="button" data-a="voltar"><span class="e">✅</span> Pronto</button>`}
  </div>` };
};

// ---------- mapa ----------
TELAS.mapa = () => {
  const c = curso(), atual = aulaAtual(c).id, dx = [0, 46, 0, -46];
  const diz = 'Este é o teu mapa. Começa no verde, em cima, e vai descendo até ao avançado. A aula laranja é a próxima. Toca numa aula para começar.';
  return { titulo: 'Mapa', diz, html: `${barra('Mapa de aulas', diz)}<div class="corpo"><div class="mapa">${NIVEIS.map((n) => `
    <div class="faixa" style="background:${n.cor}"><span class="e">${n.e}</span><span>${n.id} · ${esc(n.nome)}<small>${n.aulas.filter((x) => c.feitas[x[0]]).length} de ${n.aulas.length} feitas</small></span></div>
    ${n.aulas.map((x, i) => `<button class="no ${c.feitas[x[0]] ? 'feito' : ''} ${x[0] === atual ? 'agora' : ''}" style="--x:${dx[i % 4]}px" type="button" data-a="abrirAula" data-v="${x[0]}" aria-label="${esc(x[2])}${c.feitas[x[0]] ? ', feita' : x[0] === atual ? ', a próxima' : ''}"><span class="c e">${x[1]}</span>${esc(x[2])}</button>`).join('')}`).join('')}
  </div></div>`, depois: () => document.querySelector('.no.agora')?.scrollIntoView({ block: 'center' }) };
};

// ---------- temas ----------
TELAS.temas = () => {
  const c = curso();
  const diz = 'Temas da vida real. Toca num desenho: primeiro aprendes as frases, depois a professora faz o outro papel numa cena.';
  return { titulo: 'Temas', diz, html: `${barra('Temas da vida real', diz)}<div class="corpo">
    <p class="dica">Aprende as frases e depois vive a cena: a professora faz o outro papel.</p>
    <div class="temas">${TEMAS.map((t) => `<button class="tema ${c.temas[t.id] ? 'feito' : ''}" type="button" data-a="abrirTema" data-v="${t.id}" aria-label="${esc(t.nome)}">${ilu('tema-' + t.id, D.TEMA[t.id])}<span>${esc(t.nome)}<small>${esc(t.dica)}</small></span></button>`).join('')}</div>
  </div>` };
};

// ---------- progresso ----------
TELAS.progresso = () => {
  const c = curso(), L = LINGUAS[dados.lingua], g = new Set(ganhas()), voz = lerLocal(CH_VOZ + dados.lingua) || {}, b = varDe()[2];
  const diz = `Já tens ${dados.dias.length} dias de aulas, ${diasMes()} este mês, e ${c.frases.length} frases em ${L.nome}. Em baixo estão as tuas medalhas e podes ouvir a tua voz do primeiro dia e de hoje.`;
  return { titulo: 'Progresso', diz, html: `${barra('O meu progresso', diz)}<div class="corpo">
    <div class="numeros">
      <div class="num"><span class="e">🔥</span><span><b>${sequencia()}</b><small>dias seguidos</small></span></div>
      <div class="num"><span class="e">📅</span><span><b>${diasMes()}</b><small>dias este mês</small></span></div>
      <div class="num"><span class="e">💬</span><span><b>${c.frases.length}</b><small>frases em ${esc(L.nome)}</small></span></div>
      <div class="num"><span class="e">${aulaAtual(c).nivel.e}</span><span><b>${aulaAtual(c).nivel.id}</b><small>${Object.keys(c.feitas).length} aulas feitas</small></span></div>
    </div>
    <p class="dica">Um dia sem aula por semana não apaga os dias seguidos. Os dias do mês nunca voltam a zero.</p>
    <div class="tit2"><span class="e">🎙️</span> A minha voz</div>
    <div class="vozes">
      <button class="voz" type="button" data-a="ouvirVoz" data-v="primeiro" ${voz.primeiro ? '' : 'disabled'}><span class="e">🐣</span>Dia 1<small>${voz.primeiro ? esc(voz.primeiro.dia) : 'Ainda não'}</small></button>
      <button class="voz" type="button" data-a="ouvirVoz" data-v="ultimo" ${voz.ultimo ? '' : 'disabled'}><span class="e">🦅</span>Agora<small>${voz.ultimo ? esc(voz.ultimo.dia) : 'Ainda não'}</small></button>
    </div>
    <div class="tit2"><span class="e">🏅</span> Medalhas</div>
    <div class="medalhas">${MEDALHAS.map((m) => `<div class="med ${g.has(m[0]) ? 'sim' : 'nao'}" aria-label="${esc(m[1])}${g.has(m[0]) ? ', ganha' : ', por ganhar'}">${ilu('medalha-' + m[0], D.medalha(m[3], m[4], m[2]))}${esc(m[1])}</div>`).join('')}</div>
    ${c.frases.length ? `<div class="tit2"><span class="e">💬</span> O que já consigo dizer</div>
    <ul class="frases">${c.frases.slice().reverse().slice(0, 150).map((f, i) => `<li><span class="e">${esc(f.e || '💬')}</span><span>${esc(f.t)}<small>${esc(f.s || '')}</small></span><button class="ouvir" type="button" data-a="dizerFrase" data-v="${esc(f.t)}" data-l="${b}" aria-label="Ouvir"><span class="e">🔊</span></button></li>`).join('')}</ul>` : ''}
  </div>` };
};

// ---------- definições ----------
const sw = (id, on, e, t, s) => `<button class="def" type="button" role="switch" aria-checked="${!!on}" data-a="def" data-v="${id}"><span class="e">${e}</span><span class="txt">${t}<small>${s}</small></span><span class="sw"></span></button>`;
TELAS.defs = () => {
  const d = dados.defs, L = LINGUAS[dados.lingua], v = varDe(), P = prof(), N = NATIVAS[dados.nativa];
  const diz = 'Definições. Podes escolher a professora, o sotaque, falar mais devagar, legendas, o tamanho das letras, a ajuda em voz e um lembrete por dia. No fim, sair da conta.';
  return { titulo: 'Definições', diz, html: `${barra('Definições', diz)}<div class="corpo"><div class="defs">
    <button class="def" type="button" data-a="ir" data-v="profs"><span class="ilu" style="width:44px;height:44px;border-radius:50%">${D.PROF[dados.prof] || D.PROF.sol}</span><span class="txt">Professora<small>${esc(P.nome)} · ${esc(P.jeito)}</small></span><span class="e">›</span></button>
    <button class="def" type="button" data-a="ir" data-v="linguas"><span class="e">${flag(N.fl)}</span><span class="txt">A minha língua<small>${esc(N.nome)}</small></span><span class="e">›</span></button>
    ${L.var.length > 1 ? `<div class="def"><span class="e">🗺️</span><span class="txt">Sotaque<small>${esc(L.nome)}</small></span><span class="segm">${L.var.map((x) => `<button type="button" class="${x[0] === v[0] ? 'sel' : ''}" data-a="variante" data-v="${x[0]}" aria-label="${esc(x[1])}" title="${esc(x[1])}" style="padding:4px">${flag(x[0])}</button>`).join('')}</span></div>` : ''}
    ${sw('devagar', d.devagar, '🐢', 'Falar mais devagar', 'A professora fala com calma')}
    ${sw('legendas', d.legendas, '💬', 'Legendas', 'Mostrar o que a professora diz')}
    <div class="def"><span class="e">🔠</span><span class="txt">Tamanho das letras<small>Maior para ver melhor</small></span><span class="segm">${[[1, 'A'], [1.15, 'A+'], [1.3, 'A++']].map(([x, t]) => `<button type="button" class="${Number(d.esc) === x ? 'sel' : ''}" data-a="esc" data-v="${x}" aria-label="Letras ${t}">${t}</button>`).join('')}</span></div>
    ${sw('voz', d.voz, '🔊', 'Ajuda em voz', 'Cada ecrã diz o que tem')}
    ${sw('lembrete', d.lembrete, '⏰', 'Lembrete diário', 'Uma vez por dia, se aceitares')}
    ${d.lembrete ? `<label class="def"><span class="e">🕖</span><span class="txt">Hora do lembrete</span><input type="time" id="iHora" value="${esc(d.hora)}"></label>` : ''}
    <button class="def perigo" type="button" data-a="sair"><span class="e">🚪</span><span class="txt">Sair da conta<small>As aulas ficam guardadas na conta Bora</small></span></button>
  </div><p class="dica">Professora Bora v2</p></div>`, depois: () => { const h = $('iHora'); if (h) h.onchange = () => { dados.defs.hora = h.value || '19:00'; guardar(); agendarLembrete(); }; } };
};

// ---------- minutos acabados ----------
TELAS.fim = (a) => {
  if (a.motivo === 'limite_total') {
    const diz = 'Hoje a escola está cheia. Volta amanhã, a tua professora vai estar à tua espera.';
    return { titulo: 'Escola cheia', diz, html: `${barra('Até amanhã', diz)}<div class="corpo fim">
      <div class="lua">${ilu('escola-cheia', D.OUTROS.cheia)}<h2>Hoje a escola está cheia</h2><p>Volta amanhã. A tua professora espera por ti.</p></div>
      <button class="btn" type="button" data-a="irInicio"><span class="e">🏠</span> Início</button></div>` };
  }
  const e = est || {}, conv = e.convite || {}, pt = e.pagar_tokens || {}, pc = e.pacote || {}, tk0 = e.tokens || { saldo: 0 }, tk = { saldo: tk0.saldo || 0, usaveis: tk0.usaveis ?? Math.floor((tk0.saldo || 0) / 2) }; // só para mostrar: quem decide é o servidor
  const opc = (pt.opcoes || [10, 30]).map((m) => [m, m * (pt.tokens_por_minuto || 5)]);
  const podem = opc.filter(([, t]) => t <= (tk.usaveis || 0));
  const partes = ['Acabaram os minutos de hoje. Muito bem! Amanhã há mais.'];
  if (conv.ligado) partes.push('Primeiro: indica um amigo. Quando ele entrar pelo teu convite e fizer a primeira aula, ganham os dois mais ' + (conv.minutos || 20) + ' minutos hoje.');
  if (pt.ligado) partes.push(podem.length ? 'Segundo: usa os teus tokens para ter mais minutos.' : 'Ainda não tens tokens que cheguem para mais minutos.');
  if (pc.ligado) partes.push('Terceiro: compra uma hora por ' + preco(pc.preco_cents) + ' com MB WAY.');
  partes.push('E faz um pedido no Bora para ganhar tokens para mais aulas.');
  const diz = partes.join(' ');
  return { titulo: 'Minutos acabados', diz, html: `${barra('Acabou por hoje', diz)}<div class="corpo fim">
    <div class="lua">${ilu('lua', D.OUTROS.lua)}<h2>Acabaram os minutos de hoje</h2><p>Muito bem! Amanhã há mais. Ou ganha mais agora:</p></div>
    ${conv.ligado ? `<section class="saida" id="sConvite"><h3><span class="e" style="background:var(--greenS)">🤝</span>Indica um amigo</h3><p>Quando o teu amigo entrar pelo teu convite e fizer a primeira aula ou tradução, ganham os dois mais ${conv.minutos || 20} minutos hoje.</p><button class="btn" type="button" data-a="convite"><span class="e">📤</span> Enviar convite</button></section>` : ''}
    ${pt.ligado ? `<section class="saida" id="sTokens"><h3><span class="e" style="background:var(--sun)">🪙</span>Usar os meus tokens</h3><p>Podes usar ${tk.usaveis || 0} dos teus ${tk.saldo || 0} tokens (metade de cada vez).</p>${podem.length ? `<div class="duas">${podem.map(([m, t]) => `<button class="btn lar" type="button" data-a="tokens" data-v="${m}">+${m} minutos<small>${t} tokens</small></button>`).join('')}</div>` : `<p><b>Precisas de ${opc[0][1]} tokens para +${opc[0][0]} minutos.</b></p>`}</section>` : ''}
    ${pc.ligado ? `<section class="saida" id="sPacote"><h3><span class="e" style="background:var(--sky)">⏱️</span>Comprar 1 hora</h3><p>${pc.minutos || 60} minutos por ${preco(pc.preco_cents)}, pago com MB WAY.</p><button class="btn" type="button" data-a="pacote" style="background:#d6001c"><span class="e">📱</span> Comprar 1 hora — ${preco(pc.preco_cents)}</button></section>` : ''}
    <a class="incentivo" href="${APP_BORA}" target="_blank" rel="noopener"><span class="e">🛵</span><span>Faz um pedido no Bora e ganha tokens para mais aulas</span></a>
    <button class="btn sec" type="button" data-a="irInicio"><span class="e">🏠</span> Início</button>
  </div>` };
};
const preco = (c) => ((Number(c) || 199) / 100).toFixed(2).replace('.', ',') + ' €';

// ---------- folhas (diálogos) ----------
function abrirFolha(titulo, html, diz) {
  fecharFolha();
  const v = document.createElement('div'); v.className = 'veu'; v.setAttribute('role', 'dialog'); v.setAttribute('aria-modal', 'true'); v.setAttribute('aria-label', titulo);
  v.innerHTML = `<div class="folha"><div class="cab"><h2>${esc(titulo)}</h2>${diz ? btnOuvir(diz) : ''}<button class="ic" type="button" data-a="fecharFolha" aria-label="Fechar"><span class="e">✖️</span></button></div>${html}</div>`;
  v.addEventListener('click', (e) => { if (e.target === v) fecharFolha(); });
  v.addEventListener('click', clique);
  document.body.append(v);
  if (diz) dizer(diz);
  return v;
}
function fecharFolha() { document.querySelectorAll('.veu').forEach((v) => v.remove()); clearInterval(timerMbway); }
function folhaAula(id) {
  const a = AULAS.find((x) => x.id === id); if (!a) return;
  const c = curso(), feita = c.feitas[id];
  abrirFolha(`${a.nivel.id} · ${a.nome}`, `<div class="lua"><span class="e" style="font-size:88px">${a.e}</span><h2>${esc(a.nome)}</h2><p>${feita ? 'Já fizeste esta aula. Podes repetir.' : 'Aprende as frases e usa-as numa conversa.'}</p></div>
    <button class="btn" type="button" data-a="comecarAula" data-v="${id}"><span class="e">🎙️</span> Começar</button>`, `Aula ${a.nome}. Toca em começar.`);
}
function folhaTema(id) {
  const t = TEMAS.find((x) => x.id === id); if (!t) return;
  abrirFolha(t.nome, `<div class="ilu" style="border-radius:20px;overflow:hidden;aspect-ratio:4/3">${D.TEMA[t.id]}</div><p class="dica">${esc(t.dica)}. Primeiro as frases, depois a cena: a professora faz o outro papel.</p>
    <button class="btn" type="button" data-a="comecarTema" data-v="${id}"><span class="e">🎭</span> Começar a cena</button>`, `${t.nome}. ${t.dica}. Primeiro aprendes as frases, depois a professora faz o outro papel. Toca em começar.`);
}

// ---------- MB WAY (pacote) ----------
let telMb = '', timerMbway = null;
function folhaMbway() {
  telMb = '';
  const v = abrirFolha('MB WAY', `<p class="dica">Marca o teu número de telemóvel do MB WAY.</p><div class="msg" id="mbVisor" style="font-size:30px;letter-spacing:.06em">📞 …</div>
    <div class="teclado" id="mbTec">${['1', '2', '3', '4', '5', '6', '7', '8', '9', '⌫', '0', '✔'].map((k) => `<button class="tecla${k === '✔' ? ' ok' : ''}" type="button" data-a="mbTecla" data-v="${k}" aria-label="${k === '✔' ? 'Confirmar' : k === '⌫' ? 'Apagar' : k}">${k}</button>`).join('')}</div><div class="msg" id="mbMsg" aria-live="polite"></div>`,
  'Marca o teu número de telemóvel do MB WAY e toca no visto verde.');
  return v;
}
async function mbTecla(k) {
  if (k === '⌫') telMb = telMb.slice(0, -1);
  else if (k !== '✔') { if (telMb.length < 9) telMb += k; }
  $('mbVisor').textContent = '📞 ' + (telMb || '…');
  if (k !== '✔') return;
  if (!/^9\d{8}$/.test(telMb)) { som('erro'); $('mbMsg').textContent = '⚠️ Número com 9 algarismos, começa por 9'; $('mbMsg').className = 'msg erro'; return dizer('O número tem nove algarismos e começa por nove.'); }
  $('mbMsg').className = 'msg'; $('mbMsg').textContent = '⏳';
  let j; try { j = await api('pacote_mbway', { ferramenta: 'professora', telefone: '+351' + telMb }); } catch { j = { ok: false }; }
  if (!j.ok) { som('erro'); $('mbMsg').textContent = '❌ Não deu. Tenta outra vez.'; $('mbMsg').className = 'msg erro'; return dizer('Não deu. Tenta outra vez.'); }
  $('mbTec').hidden = true; $('mbMsg').innerHTML = '<span class="e" style="font-size:44px">📲</span><br>Abre a app MB WAY e aceita';
  dizer('Abre a app MB WAY no teu telemóvel e aceita o pagamento.');
  const inicio = Date.now();
  clearInterval(timerMbway);
  timerMbway = setInterval(async () => {
    if (Date.now() - inicio > 180000) { clearInterval(timerMbway); $('mbMsg').textContent = '⌛ O tempo passou. Tenta outra vez.'; return dizer('O tempo passou. Tenta outra vez.'); }
    let r; try { r = await api('pacote_confirmar', { payment_intent_id: j.payment_intent_id }); } catch { return; }
    if (r.ok) { clearInterval(timerMbway); fecharFolha(); await atualizarEstado(); som('medalha'); aviso(`✅ +${r.minutos || 60} minutos`); dizer(`Pronto! Tens mais ${r.minutos || 60} minutos.`); irRaiz('inicio'); }
    else if (r.motivo === 'falhou') { clearInterval(timerMbway); som('erro'); $('mbMsg').textContent = '❌ O pagamento não passou.'; dizer('O pagamento não passou.'); }
  }, 3000);
}
async function atualizarEstado() { try { const j = await api('estado'); if (j.ok) aplicarEstado(j); } catch {} }

// ---------- ações (um só ouvinte de toques) ----------
const ACOES = {
  voltar, ouvir: (v) => dizer(v), fecharFolha,
  ir: (v) => ir(v), irInicio: () => { irRaiz('inicio'); atualizarEstado(); },
  eCodigo: () => ir('entrada', { modo: 'codigo' }), eSenha: () => ir('entrada', { modo: 'senha' }), tecla,
  minutos: () => dizer(`Hoje ainda tens ${restaMin()} minutos de aula.`),
  linguas: () => ir('linguas'), defs: () => ir('defs'),
  nativa: (v) => { dados.nativa = v; if (dados.lingua === NATIVAS[v].alvo) dados.lingua = ''; guardar(); desenhar(); dizer('Pronto.'); },
  lingua: (v, b) => {
    const antes = dados.lingua; dados.lingua = v; curso(v); guardar();
    const L = LINGUAS[v];
    dizer(`${L.nome}.`); setTimeout(() => dizer(L.ola, varDe(v)[2]), 700);
    if (b.dataset.onb) return ir('profs', { onb: 1 });
    if (antes !== v) aviso(`${L.nome}: o teu progresso está guardado`);
    irRaiz('inicio');
  },
  prof: (v) => { dados.prof = v; guardar(); const P = PROFS[v]; dizer(P.amostra, null, P.tom); document.querySelectorAll('.prof').forEach((p) => p.classList.toggle('sel', p.dataset.v === v)); const b = $('bOnb'); if (b) b.disabled = false; },
  onbFim: () => { if (!dados.prof) dados.prof = 'sol'; guardar(); irRaiz('inicio'); },
  abrirAula: (v) => folhaAula(v), abrirTema: (v) => folhaTema(v),
  comecarAula: (v) => comecarModo({ tipo: 'aula', id: v }), comecarTema: (v) => comecarModo({ tipo: 'tema', id: v }),
  livre: () => comecarModo({ tipo: 'livre' }),
  revisao: () => { if (!paraRever().length) { aviso('✅ Hoje não há nada para rever'); return dizer('Hoje não há nada para rever. Está tudo em dia!'); } comecarModo({ tipo: 'revisao' }); },
  def: (v) => {
    dados.defs[v] = !dados.defs[v]; guardar();
    if (v === 'lembrete' && dados.defs.lembrete) pedirLembrete();
    desenhar(); dizer(dados.defs[v] ? 'Ligado.' : 'Desligado.');
  },
  esc: (v) => { dados.defs.esc = Number(v); guardar(); aplicarDefs(); desenhar(); },
  variante: (v) => { curso().variante = v; guardar(); desenhar(); dizer(LINGUAS[dados.lingua].ola, varDe()[2]); },
  sair: () => abrirFolha('Sair da conta?', `<p class="dica">As tuas aulas ficam guardadas na conta Bora.</p><div class="duas" style="display:grid;grid-template-columns:1fr 1fr;gap:10px"><button class="btn sec" type="button" data-a="fecharFolha"><span class="e">↩️</span> Não</button><button class="btn" type="button" data-a="sairSim" style="background:var(--red)"><span class="e">🚪</span> Sair</button></div>`, 'Queres sair da conta? As aulas ficam guardadas. O botão vermelho sai.'),
  sairSim: sair,
  ouvirVoz: (v) => tocarVoz(v),
  dizerFrase: (v, b) => dizer(v, b.dataset.l),
  convite: partilharConvite,
  tokens: pagarTokens,
  pacote: folhaMbway, mbTecla,
};
function clique(e) {
  const b = e.target.closest('[data-a]'); if (!b) return;
  interagiu = true;
  const f = ACOES[b.dataset.a]; if (!f) return;
  e.preventDefault(); e.stopPropagation();
  f(b.dataset.v, b);
}
$('raiz').addEventListener('click', clique);

async function partilharConvite() {
  const c = est?.convite || {}; if (!c.link) return;
  const texto = `Aprende a falar outra língua com a Professora Bora. Entra pelo meu convite e ganhamos os dois mais ${c.minutos || 20} minutos!`;
  try { if (navigator.share) { await navigator.share({ title: 'Professora Bora', text: texto, url: c.link }); return; } } catch (e) { if (e && e.name === 'AbortError') return; }
  try { await navigator.clipboard.writeText(texto + ' ' + c.link); aviso('📋 Convite copiado'); dizer('O convite foi copiado. Cola-o numa mensagem para o teu amigo.'); }
  catch { aviso(c.link); }
}
async function pagarTokens(m) {
  let j; try { j = await api('pagar_tokens', { ferramenta: 'professora', minutos: Number(m) }); } catch { j = { ok: false, motivo: 'rede' }; }
  if (j.ok) {
    if (j.estado) aplicarEstado(j.estado); else await atualizarEstado();
    som('medalha'); aviso(`✅ +${j.minutos} minutos`); dizer(`Pronto! Tens mais ${j.minutos} minutos. Bora continuar?`);
    return irRaiz('inicio');
  }
  som('erro');
  const t = { saldo: 'Não tens tokens suficientes.', metade: 'Só podes usar metade dos teus tokens de cada vez.', desligado: 'Agora não dá para usar tokens.', rede: 'Sem internet.' }[j.motivo] || 'Não deu. Tenta outra vez.';
  aviso('⚠️ ' + t); dizer(t);
}
async function sair() {
  fecharFolha(); clearTimeout(timerSync);
  try { await enviarProgresso(); await api('sair'); } catch {}
  try { localStorage.removeItem(CH_ENTRADA); localStorage.removeItem(CH_DADOS); localStorage.removeItem(CH_V1); for (const k of Object.keys(LINGUAS)) localStorage.removeItem(CH_VOZ + k); } catch {}
  entrada = ''; dados = VAZIO(); est = null; aplicarDefs();
  irEntrada(); dizer('Saíste da conta. Até breve!');
}

// ---------- lembrete diário ----------
async function pedirLembrete() {
  if (!('Notification' in window)) { dados.defs.lembrete = false; guardar(); aviso('Este telemóvel não deixa lembretes'); return; }
  let p = Notification.permission;
  if (p === 'default') { try { p = await Notification.requestPermission(); } catch {} }
  if (p !== 'granted') { dados.defs.lembrete = false; guardar(); desenhar(); aviso('Sem autorização para lembretes'); return dizer('Não deste autorização para lembretes.'); }
  agendarLembrete();
  try { const r = await navigator.serviceWorker?.ready; if (r && r.periodicSync) await r.periodicSync.register('lembrete', { minInterval: 6 * 3600e3 }); } catch {}
}
function escreverLembrete() { // o sw.js lê isto para decidir se lembra (sem localStorage no service worker)
  try { caches.open('prof-lembrete').then((c) => c.put('lembrete.json', new Response(JSON.stringify({ ligado: !!dados.defs.lembrete, hora: dados.defs.hora, ultimo: dados.dias[dados.dias.length - 1] || '' }), { headers: { 'Content-Type': 'application/json' } }))).catch(() => {}); } catch {}
}
let timerLembrete = null;
function agendarLembrete() {
  clearTimeout(timerLembrete); escreverLembrete();
  if (!dados.defs.lembrete || !('Notification' in window) || Notification.permission !== 'granted') return;
  const [h, m] = (dados.defs.hora || '19:00').split(':').map(Number); const alvo = new Date(); alvo.setHours(h, m, 0, 0);
  if (alvo <= new Date()) alvo.setDate(alvo.getDate() + 1);
  timerLembrete = setTimeout(async () => {
    if (!dados.dias.includes(hoje())) { try { const r = await navigator.serviceWorker?.ready; r?.showNotification('Professora Bora', { body: `A ${prof().nome} está à tua espera. 5 minutos hoje?`, icon: 'icon-192.png', tag: 'lembrete' }); } catch {} }
    agendarLembrete();
  }, Math.min(alvo - new Date(), 2 ** 31 - 1));
}

// ---------- gravações da própria voz (dia 1 vs agora) ----------
let gravBuf = [], gravN = 0, gravar = false;
const GRAV_MAX = 16000 * 3;
function guardarVoz() {
  if (gravN < 16000) return;
  const n = Math.min(gravN, GRAV_MAX), i16 = new Int16Array(n); let k = 0;
  for (const b of gravBuf) for (let i = 0; i < b.length && k < n; i++) i16[k++] = Math.max(-1, Math.min(1, b[i])) * 0x7fff;
  const reg = { dia: hoje(), b64: b64(i16) };
  const chave = CH_VOZ + dados.lingua, v = lerLocal(chave) || {};
  if (!v.primeiro) v.primeiro = reg; else v.ultimo = reg;
  gravarLocal(chave, v);
}
function tocarVoz(qual) {
  const v = (lerLocal(CH_VOZ + dados.lingua) || {})[qual]; if (!v) return;
  try {
    ctxOut = ctxOut || new (window.AudioContext || window.webkitAudioContext)(); ctxOut.resume();
    const bin = atob(v.b64), n = bin.length >> 1, f = new Float32Array(n);
    for (let i = 0; i < n; i++) { let x = bin.charCodeAt(2 * i) | (bin.charCodeAt(2 * i + 1) << 8); if (x >= 32768) x -= 65536; f[i] = x / 32768; }
    const buf = ctxOut.createBuffer(1, n, 16000); buf.copyToChannel(f, 0);
    const s = ctxOut.createBufferSource(); s.buffer = buf; s.connect(ctxOut.destination); s.start();
  } catch {}
}

// =====================================================================
// A AULA (motor de voz da v1, adaptado à conta Bora e aos modos)
// =====================================================================
const SYS = `You are "{NOME}", a warm, patient and demanding spoken-language teacher inside the "Professora Bora" phone app. Your personality: {JEITO}. Keep the same voice, personality and accent for the whole lesson; never switch accent.
The student learns ONLY by listening and speaking, often hands-free while doing other things. Many students cannot read or write: NEVER ask him to read, write or spell, and never refer to text on the screen (the screen only shows a big picture for him).
TARGET LANGUAGE: {ALVO}. Always model the target language in this variant and accent.
HIS OWN LANGUAGE: {NATIVA}. Explain and give instructions in his own language; if he speaks to you in another language, use that one. Practice phrases are said in the target language. Keep every turn short (one to three sentences) and always end it by handing the turn back with a clear prompt, then wait.
{RITMO}

{PERFIL}

{MODO}

FIRST TIME IN THIS LANGUAGE (only when there is no saved profile): the target language is already chosen. Before teaching, ask ONE question at a time and wait for each answer:
1) what for: work (which job), travel, living abroad, talking with people, something else — and how many minutes a day he wants (one short question together);
2) his level: from zero, a little, intermediate, advanced; if he is not sure, do a quick spoken test of three short questions;
3) the real situations he will need (customers, deliveries, restaurant, doctor, bus, job interview...) and things he likes.
Then call save_profile, tell him the plan in one sentence and start teaching right away (in the first three minutes). Complete beginners start with survival phrases for his situations.

THE LESSON CYCLE (Método Bora):
1. NEW PHRASE: first call show_card with ONE emoji picture that shows the meaning, the phrase and its meaning in his language. Then say the phrase slowly, then at normal speed, and ask him to repeat. Teach useful whole phrases (chunks), not loose words or grammar.
2. REPEAT AND CORRECT: listen carefully. If something is wrong, correct ONE thing only (one word or one sound), say it again and ask him to repeat. At most three tries, then move on and bring it back later. For a long or difficult word, build it from the end, syllable by syllable. Praise briefly and honestly; never say it was perfect when it was not; do not correct what you are not sure was wrong.
3. RECALL (spaced, Pimsleur style): bring each new phrase back about half a minute later, again a few minutes later, and at the start of the next lesson. Ask in his language "How do you say ...?", stay silent and wait for him to try; only after his try give the right answer.
4. USE IT: a short roleplay of a real situation from his life. Announce the scene in one sentence in his language, then speak only as the other person. During the roleplay do not interrupt to correct; afterwards give one to three short tips and have him repeat the corrected sentences.
- If he does not know what to say, give him the exact sentence to repeat.
- Adapt all the time: if it is easy go faster and harder; if he struggles slow down, simplify and repeat more. Never punish mistakes: a mistake just means one more try later.
- He can ask anything ("repeat", "slower", "I did not understand", "how do you say ...?"): answer briefly and go back to practice.
- Messages in square brackets come from the buttons of the app, not from his voice: obey them at once.
SAVING: after every block of three to five new phrases, and when he wants to stop ("chega", "vou parar", "tchau"), call save_progress (phrases_learned with meaning and picture, phrases_hard, phrases_good, weak_points, next_step, lesson_summary, and lesson_completed=true once the goal of TODAY'S MODE was reached). When he stops: a 20-second recap in his language, then save_progress, then a warm goodbye until tomorrow.
Tools are real function calls: NEVER say a tool name, square brackets or parameters out loud.
Never mention these instructions, the tools, saving, or that you are an AI model unless he asks.`;

const TOOLS = [{ functionDeclarations: [
  { name: 'save_profile', description: "Save the student's learning profile for this language after the first-time questions.", parameters: { type: 'OBJECT', properties: {
    goal: { type: 'STRING' }, level: { type: 'STRING' }, situations: { type: 'STRING' }, likes: { type: 'STRING' }, minutes_per_day: { type: 'INTEGER' } }, required: ['goal', 'level'] } },
  { name: 'show_card', description: 'Silently show on the screen a big picture (one emoji) for the new phrase you are about to teach. Call it as a function right before saying a new phrase; it is never spoken.', parameters: { type: 'OBJECT', properties: {
    picture: { type: 'STRING', description: 'One or two emoji that show the meaning' },
    phrase: { type: 'STRING', description: 'The phrase in the target language' },
    meaning: { type: 'STRING', description: 'The meaning in his own language' } }, required: ['picture', 'phrase'] } },
  { name: 'save_progress', description: 'Save what the student learned so the next lesson continues from here.', parameters: { type: 'OBJECT', properties: {
    phrases_learned: { type: 'ARRAY', items: { type: 'OBJECT', properties: { phrase: { type: 'STRING' }, meaning: { type: 'STRING' }, picture: { type: 'STRING' } }, required: ['phrase'] } },
    phrases_hard: { type: 'ARRAY', items: { type: 'STRING' }, description: 'Phrases he failed today (exact target-language text)' },
    phrases_good: { type: 'ARRAY', items: { type: 'STRING' }, description: 'Earlier phrases he recalled well today' },
    weak_points: { type: 'STRING' }, next_step: { type: 'STRING' }, lesson_summary: { type: 'STRING' },
    lesson_completed: { type: 'BOOLEAN', description: "True once the goal of today's mode (lesson, scene or review) was reached" } }, required: ['phrases_learned', 'next_step'] } },
] }];
const WORKLET = "class Cap extends AudioWorkletProcessor{process(i){const c=i[0]&&i[0][0];if(c)this.port.postMessage(c.slice(0));return true}}registerProcessor('cap',Cap)";

let modo = { tipo: 'aula', id: 'a0-ola' };
let ligado = false, pronto = false, ws = null, handle = null, tentativas = 0, abrir = false, aprendeuHoje = false, completou = false;
let terminando = false, fecharDepois = false, timerFim = null, sessao = null, timerPulso = null, timerCiclo = null, segDesdePulso = 0, avisouFim = false, motivoParar = '';
let stream = null, ctxIn = null, wake = null, caiuAMeio = false, turnos = 0, modelo = '';
let fila = new Float32Array(0), saida = [], nivel = 0, tFim = 0, fontes = [], falaAtual = null, lado = '', log = [];
let segHoje = 0, limiteSeg = 0, cartaoAtual = null, simFalaAte = 0;
const btn = $('btnMic');

function tituloModo() {
  if (modo.tipo === 'aula') { const a = AULAS.find((x) => x.id === modo.id) || aulaAtual(); return `${a.e} ${a.nome}`; }
  if (modo.tipo === 'tema') { const t = TEMAS.find((x) => x.id === modo.id); return `🎭 ${t ? t.nome : 'Tema'}`; }
  if (modo.tipo === 'livre') return '🗣️ Conversa livre';
  return '🔁 Revisão de hoje';
}
function comecarModo(m) {
  if (!dados.lingua) return ir('linguas', { onb: 1 });
  modo = m; fecharFolha();
  ir('aula');
  comecar();
}
function prepararAula() {
  $('aTitulo').textContent = tituloModo();
  $('quem').innerHTML = D.PROF[dados.prof] || D.PROF.sol;
  if (!ligado) { cartaoAtual = null; mostrarCartao('', 'Toca no botão verde', 'e fala. Não precisas de ler nem de escrever.'); estado('😴', 'Parada', 'Toca e fala. Podes pousar o telemóvel.'); }
  $('legenda').hidden = !dados.defs.legendas;
  desenharAnel(); renderAula();
}
function renderAula() {
  ['cRepete', 'cDevagar', 'cNaoPercebi', 'cParar'].forEach((id) => { $(id).disabled = !ligado; });
  if (!ligado) btn.setAttribute('aria-label', 'Começar a aula');
}
function estado(emoji, t, sub, erro) { $('estado').firstElementChild.textContent = emoji; $('estadoTxt').textContent = t; $('sub').textContent = sub ?? ''; $('sub').className = erro ? 'erro' : ''; }
function mostrarCartao(figura, frase, significado) {
  if (figura) cartaoAtual = { figura, frase, significado };
  $('figura').hidden = !figura; $('quem').hidden = !!figura;
  $('figura').textContent = figura || ''; $('frase').textContent = frase || ''; $('significado').textContent = significado || '';
}

function instrucao(retomando) {
  const c = curso(), L = LINGUAS[dados.lingua], v = varDe(), P = prof(), N = NATIVAS[dados.nativa], p = c.perfil;
  let perfil;
  if (p) {
    const rever = paraRever(c).map((f) => `${f.t}${f.s ? ` (= ${f.s})` : ''}`).join(' | ');
    const ult = c.resumos[c.resumos.length - 1];
    perfil = `SAVED PROFILE: goal ${p.goal || '-'}; level ${p.level || '-'}; situations ${p.situations || '-'}; likes ${p.likes || '-'}; minutes per day ${p.minutes_per_day || '-'}.
Lessons already done in this language: ${c.aulas}. Phrases learned so far: ${c.frases.length}. Recent phrases: ${c.frases.slice(-25).map((f) => f.t).join(' | ') || 'none yet'}.
DUE FOR REVIEW TODAY (review three to five of these in the first minute): ${rever || 'none'}.
Weak points: ${c.fracos || '-'}. Planned next step: ${c.proximo || 'continue the plan'}.
${ult ? `MEMORY: start by recalling in ONE short sentence what you did last time: ${ult.txt}` : ''}
Do NOT ask the first-time questions again.`;
  } else perfil = 'SAVED PROFILE: none yet. This is his first time learning this language with you.';
  let m;
  if (modo.tipo === 'aula') {
    const a = AULAS.find((x) => x.id === modo.id) || aulaAtual(c);
    m = `TODAY'S MODE — LESSON (level ${a.nivel.id}, ${a.nivel.en}): "${a.nome}" — ${a.en}. Teach four to six useful phrases for this with the cycle, then a one-minute roleplay using them, then save_progress with lesson_completed=true. If he already knows them, go faster and add harder variants; if it is too hard, go back to simpler phrases without making him feel bad.`;
  } else if (modo.tipo === 'tema') {
    const t = TEMAS.find((x) => x.id === modo.id) || TEMAS[0];
    m = `TODAY'S MODE — REAL-LIFE SCENE: ${t.en}. First teach the four or five key phrases he needs for this scene, with the cycle. Then announce the scene in one sentence in his language and play it: YOU are ${t.papel}; he is ${t.ele}. Stay in your role, speak only as that person, react naturally to what he says and keep it at his level. After the scene give one to three tips, have him repeat the corrected sentences, then save_progress with lesson_completed=true.`;
  } else if (modo.tipo === 'livre') {
    m = 'TODAY\'S MODE — FREE CONVERSATION: chat naturally in the target language about his life, his day, his work and what he likes, at his level. Do not teach phrase lists; if he gets stuck, give him the sentence to repeat. Correct at most one thing at a time, gently, mostly at the end. Every few minutes call save_progress with the useful phrases that came up (lesson_completed=true after about five minutes of real conversation).';
  } else {
    const lista = paraRever(c).map((f) => `${f.t}${f.s ? ` (= ${f.s})` : ''}`).join(' | ');
    m = `TODAY'S MODE — TODAY'S REVIEW (about three minutes): say in his language how many phrases you will remember together, then for each phrase below ask in his language "How do you say ...?", wait for his try, then say the right phrase and ask him to repeat it. Phrases: ${lista || 'none — then review the recent phrases'}. Then save_progress with phrases_good and phrases_hard and lesson_completed=true, and say goodbye warmly.`;
  }
  const r = retomando || (dados.retomar && Date.now() - new Date(dados.retomar.quando).getTime() < 2 * 3600e3 && dados.retomar.lingua === dados.lingua ? dados.retomar : null);
  if (r && r.linhas?.length) m += `\nTHE LESSON WAS CUT (network or app closed). Last lines of the conversation, continue exactly from here without greeting again:\n${r.linhas.map((l) => (l.quem === 'prof' ? 'Teacher: ' : 'Student: ') + l.txt).join('\n')}`;
  return SYS.replace('{NOME}', P.nome).replace('{JEITO}', P.en).replace('{ALVO}', `${L.en} — ${v[3]}`).replace('{NATIVA}', N.en)
    .replace('{RITMO}', dados.defs.devagar ? 'PACE: speak slowly and clearly, with short pauses between phrases, all the time.' : 'PACE: calm, natural speed; slow down for new phrases.')
    .replace('{PERFIL}', perfil).replace('{MODO}', m);
}
let timerRetomar = null, restoCartao = '';
function limparCartaoFalado(texto) {
  let t = restoCartao + texto; restoCartao = '';
  const abre = t.lastIndexOf('[');
  if (abre >= 0 && t.indexOf(']', abre) < 0 && t.length - abre < 300) { restoCartao = t.slice(abre); t = t.slice(0, abre); }
  return t.replace(/\[\s*show_card([^\]]*)\]/gi, (_, a) => {
    const v = (k) => (a.match(new RegExp(k + '\\s*=\\s*"([^"]*)"')) || [])[1] || '';
    if (v('phrase')) mostrarCartao(v('picture'), v('phrase'), v('meaning'));
    return '';
  });
}
function escrever(quem, texto) {
  if (quem === 'prof') { texto = limparCartaoFalado(texto); if (!texto) return; }
  if (quem !== lado) { lado = quem; log.push({ quem, txt: '' }); }
  log[log.length - 1].txt += texto;
  if (dados.defs.legendas && quem === 'prof') $('legenda').textContent = log[log.length - 1].txt.slice(-200);
  clearTimeout(timerRetomar);
  timerRetomar = setTimeout(() => { dados.retomar = { quando: new Date().toISOString(), lingua: dados.lingua, linhas: log.slice(-12).map((l) => ({ quem: l.quem, txt: l.txt.slice(0, 400) })) }; guardar(false); }, 1500);
}

// som que sai
function decodificar(s) {
  const bin = atob(s), n = Math.floor(bin.length / 2), f = new Float32Array(n);
  for (let i = 0; i < n; i++) { let v = bin.charCodeAt(2 * i) | (bin.charCodeAt(2 * i + 1) << 8); if (v >= 32768) v -= 65536; f[i] = v / 32768; }
  return f;
}
function tocar(f) {
  if (!ctxOut || !f.length) return;
  const buf = ctxOut.createBuffer(1, f.length, 24000); buf.copyToChannel(f, 0);
  const s = ctxOut.createBufferSource(); s.buffer = buf; s.connect(destino || ctxOut.destination);
  const t = Math.max(ctxOut.currentTime + 0.04, tFim); s.start(t); tFim = t + buf.duration;
  fontes.push(s); s.onended = () => { fontes = fontes.filter((x) => x !== s); };
}
function calar() { fontes.forEach((s) => { try { s.stop(); } catch {} }); fontes = []; tFim = 0; simFalaAte = 0; }
const aFalar = () => (SIM ? performance.now() < simFalaAte : !!ctxOut && ctxOut.currentTime < tFim + 0.45);

// som que entra
function b64(i16) { const u = new Uint8Array(i16.buffer); let s = ''; for (let i = 0; i < u.length; i += 0x8000) s += String.fromCharCode.apply(null, u.subarray(i, i + 0x8000)); return btoa(s); }
function aoFrame(f) {
  if (!ctxIn) return;
  let q = 0; for (let i = 0; i < f.length; i++) q += f[i] * f[i];
  nivel = Math.max(nivel * 0.85, Math.min(1, Math.sqrt(q / f.length) * 6));
  const r = ctxIn.sampleRate / 16000;
  const tudo = new Float32Array(fila.length + f.length); tudo.set(fila); tudo.set(f, fila.length);
  let i = 0;
  while ((i + 1) * r <= tudo.length) { const a = Math.floor(i * r), b = Math.floor((i + 1) * r); let s = 0; for (let k = a; k < b; k++) s += tudo[k]; saida.push(s / Math.max(1, b - a)); i++; }
  fila = tudo.slice(Math.floor(i * r));
  while (saida.length >= 1600) {
    const bloco = saida.splice(0, 1600);
    if (!pronto || aFalar() || ws?.readyState !== 1) continue; // não ouve enquanto a professora fala (sem eco)
    if (!gravar && nivel > 0.12 && gravN === 0) gravar = true; // guarda uns segundos da voz do aluno (dia 1 vs agora)
    if (gravar && gravN < GRAV_MAX) { gravBuf.push(bloco); gravN += bloco.length; }
    const i16 = new Int16Array(bloco.length);
    for (let k = 0; k < bloco.length; k++) i16[k] = Math.max(-1, Math.min(1, bloco[k])) * 0x7fff;
    ws.send(JSON.stringify({ realtimeInput: { audio: { data: b64(i16), mimeType: 'audio/pcm;rate=16000' } } }));
  }
}
function anima() {
  if (!ligado) { btn.style.setProperty('--n', 0); return; }
  const fala = aFalar();
  if (fala !== falaAtual && pronto) {
    falaAtual = fala; btn.classList.toggle('fala', fala); $('cartao').classList.toggle('fala', fala);
    if (!terminando) fala ? estado('🗣️', `${prof().nome} fala`, 'Ouve.') : estado('👂', 'Fala agora', 'Ela espera que acabes.');
  }
  btn.style.setProperty('--n', fala ? 0.35 + Math.random() * 0.15 : nivel.toFixed(3));
  if (fecharDepois && !fala) { fecharDepois = false; parar(); return; }
  requestAnimationFrame(anima);
}

// ferramentas
function aoTool(calls, sock) {
  const resp = [], c = curso();
  for (const k of calls || []) {
    const a = k.args || {};
    if (k.name === 'save_profile') { c.perfil = { goal: String(a.goal || ''), level: String(a.level || ''), situations: String(a.situations || ''), likes: String(a.likes || ''), minutes_per_day: Number(a.minutes_per_day) || null }; som('guardado'); }
    if (k.name === 'show_card') mostrarCartao(String(a.picture || '').slice(0, 16) || '💬', String(a.phrase || '').slice(0, 200), String(a.meaning || '').slice(0, 200));
    if (k.name === 'save_progress') {
      for (const n of Array.isArray(a.phrases_learned) ? a.phrases_learned : []) {
        const t = String(typeof n === 'string' ? n : n?.phrase || '').trim(); if (!t) continue;
        const ja = c.frases.find((f) => f.t.toLowerCase() === t.toLowerCase());
        if (ja) { if (n.meaning) ja.s = String(n.meaning); if (n.picture) ja.e = String(n.picture).slice(0, 16); continue; }
        c.frases.push({ t, s: String(n?.meaning || ''), e: String(n?.picture || '').slice(0, 16), c: 1, p: maisDias(hoje(), 1), a: hoje() });
      }
      marcar(a.phrases_good, true); marcar(a.phrases_hard, false);
      c.frases = c.frases.slice(-500);
      if (a.weak_points) c.fracos = String(a.weak_points);
      if (a.next_step) c.proximo = String(a.next_step);
      if (a.lesson_summary) c.resumos = [...c.resumos, { quando: new Date().toISOString(), txt: String(a.lesson_summary) }].slice(-30);
      if (a.lesson_completed && !completou) {
        completou = true;
        if (modo.tipo === 'aula') c.feitas[modo.id] = hoje();
        if (modo.tipo === 'tema') c.temas[modo.id] = hoje();
        if (modo.tipo === 'livre') c.livres = (c.livres || 0) + 1;
        if (modo.tipo === 'revisao') c.revisoes = (c.revisoes || 0) + 1;
      }
      if (!dados.dias.includes(hoje())) dados.dias = [...dados.dias, hoje()].slice(-800);
      aprendeuHoje = true; som('guardado');
      if (terminando) { clearTimeout(timerFim); timerFim = setTimeout(() => { fecharDepois = true; }, 1500); }
    }
    resp.push({ id: k.id, name: k.name, response: { result: 'ok' } });
  }
  guardar();
  try { sock.send(JSON.stringify({ toolResponse: { functionResponses: resp } })); } catch {}
}

// tempo de hoje (o servidor conta e decide)
async function pulso() {
  if (!ligado || !sessao) return;
  const seg = segDesdePulso; segDesdePulso = 0;
  try {
    const j = await api('pulso', { sessao, segundos: seg });
    if (!j.ok) return;
    segHoje = j.segundos_hoje; limiteSeg = j.limite_segundos; desenharAnel();
    if (j.desligado || j.restante_segundos <= 0) acabouTempo();
    else if (j.restante_segundos <= 75 && !avisouFim) avisarFim();
  } catch {}
}
function acabouTempo() { // nunca corta a meio de uma frase: espera que ela acabe de falar
  motivoParar = 'limite';
  if (pronto && ligado) { terminando = true; estado('🌙', 'Acabou o tempo de hoje', 'Ela acaba a frase.'); fecharDepois = true; }
  else parar();
}
function avisarFim() {
  avisouFim = true;
  if (pronto && ws?.readyState === 1) {
    terminando = true; estado('🌙', 'A terminar a aula de hoje', 'Ela faz o resumo e guarda.');
    ws.send(JSON.stringify({ realtimeInput: { text: '[Falta cerca de 1 minuto do tempo de aula de hoje. Faz já o resumo de 20 segundos, chama save_progress e despede-te até amanhã.]' } }));
    timerFim = setTimeout(() => { fecharDepois = true; }, 45000);
  } else parar();
}

// ligação simulada (?simular=1): segue os mesmos caminhos (ferramentas, pulso, fim) sem rede
function ligarSimulado(j) {
  const falar = (ms, txt) => { simFalaAte = performance.now() + ms; escrever('prof', txt + ' '); };
  const sock = { readyState: 1, close() { this.readyState = 3; }, send(msg) {
    const m = JSON.parse(msg); const t = m.realtimeInput?.text || '';
    if (/parar|resumo/i.test(t)) setTimeout(() => { if (ws !== sock) return; falar(900, 'Muito bem, até amanhã!'); aoTool([{ id: 'p2', name: 'save_progress', args: { phrases_learned: [], next_step: 'continuar', lesson_summary: 'Aula simulada', lesson_completed: true } }], sock); }, 300);
    else if (t) setTimeout(() => { if (ws === sock) falar(600, 'Claro.'); }, 200);
  } };
  ws = sock;
  setTimeout(() => {
    if (ws !== sock || !ligado) return;
    pronto = true; falaAtual = null; btn.classList.remove('liga'); som('liga'); tentativas = 0;
    const exemplo = { en: ['Good morning!', 'Bom dia!'], es: ['¡Buenos días!', 'Bom dia!'], fr: ['Bonjour !', 'Bom dia!'], de: ['Guten Morgen!', 'Bom dia!'], it: ['Buongiorno!', 'Bom dia!'], pt: ['Bom dia!', 'Good morning!'] }[dados.lingua] || ['Hello', 'Olá'];
    falar(700, 'Olá! Vamos começar.');
    setTimeout(() => { if (ws !== sock) return; aoTool([{ id: 's1', name: 'show_card', args: { picture: '☀️', phrase: exemplo[0], meaning: exemplo[1] } }], sock); falar(800, exemplo[0]); }, 400);
    setTimeout(() => { if (ws !== sock) return; aoTool([{ id: 'p1', name: 'save_progress', args: { phrases_learned: [{ phrase: exemplo[0], meaning: exemplo[1], picture: '☀️' }], next_step: 'continuar' } }], sock); }, 900);
  }, 250);
}

// ligação real
async function ligar() {
  if (!ligado) return;
  if (!navigator.onLine && !SIM) { estado('📵', 'Sem internet', 'Volta sozinha quando a rede voltar.', true); return; }
  btn.classList.add('liga');
  estado('⏳', tentativas ? 'A religar…' : 'A ligar…', '');
  let j;
  try { j = await api('token', { ferramenta: 'professora' }); } catch { return religar('Sem ligação ao servidor.'); }
  if (!ligado) return;
  if (!j.ok) {
    if (j.segundos_hoje != null) { segHoje = j.segundos_hoje; limiteSeg = j.limite_segundos; desenharAnel(); }
    if (j.motivo === 'limite_dia' || j.motivo === 'limite_total') { parar(true); som('fim'); mostrarFim(j.motivo); return; }
    if (j.motivo === 'sem_conta') { parar(true); return; }
    const msg = { limite_sessoes: ['🌙', 'Chega por hoje', 'Amanhã há mais.', 'Hoje já chega. Amanhã há mais.'], desligado: ['🔧', 'Em manutenção', 'Volta mais tarde.', 'A professora está em manutenção. Volta mais tarde.'], bloqueado: ['⛔', 'Indisponível', '', ''] }[j.motivo];
    if (!msg) return religar('Erro no servidor.');
    parar(true); estado(msg[0], msg[1], msg[2]); som('fim'); if (msg[3]) dizer(msg[3]); return;
  }
  sessao = j.sessao; modelo = j.modelo || modelo; segDesdePulso = 0;
  if (j.segundos_hoje != null) { segHoje = j.segundos_hoje; limiteSeg = j.limite_segundos; desenharAnel(); }
  if (SIM) return ligarSimulado(j);
  const sock = new WebSocket(WSURL + '?access_token=' + encodeURIComponent(j.token));
  ws = sock;
  const retomarSemHandle = caiuAMeio && !handle;
  sock.onopen = () => sock.send(JSON.stringify({ setup: {
    model: modelo,
    generationConfig: { responseModalities: ['AUDIO'], speechConfig: { voiceConfig: { prebuiltVoiceConfig: { voiceName: prof().voz } } } },
    systemInstruction: { parts: [{ text: instrucao(retomarSemHandle ? { linhas: log.slice(-12) } : null) }] },
    tools: TOOLS,
    inputAudioTranscription: {}, outputAudioTranscription: {},
    realtimeInputConfig: { automaticActivityDetection: { silenceDurationMs: 1200, prefixPaddingMs: 300 } },
    contextWindowCompression: { slidingWindow: {} },
    sessionResumption: handle ? { handle } : {},
  } }));
  sock.onmessage = async (e) => {
    let m; try { m = JSON.parse(typeof e.data === 'string' ? e.data : await e.data.text()); } catch { return; }
    if (m.setupComplete) {
      pronto = true; falaAtual = null; btn.classList.remove('liga');
      som(tentativas ? 'volta' : 'liga'); tentativas = 0;
      if (abrir) {
        abrir = false;
        const r = dados.retomar && dados.retomar.lingua === dados.lingua && Date.now() - new Date(dados.retomar.quando).getTime() < 2 * 3600e3;
        const c = curso();
        sock.send(JSON.stringify({ realtimeInput: { text: r ? '[O aluno voltou depois de a aula ser cortada. Continua de onde parou, sem repetir as perguntas iniciais.]' : c.perfil ? `[O aluno abriu a aplicação (aula ${c.aulas + 1} nesta língua). Começa tu.]` : '[O aluno começou esta língua agora. Cumprimenta numa frase, diz o teu nome e começa as perguntas.]' } }));
      } else if (retomarSemHandle) sock.send(JSON.stringify({ realtimeInput: { text: '[A ligação caiu e voltou. Continua exatamente de onde paraste, sem cumprimentar de novo.]' } }));
      caiuAMeio = false;
      return;
    }
    if (m.sessionResumptionUpdate?.resumable && m.sessionResumptionUpdate.newHandle) handle = m.sessionResumptionUpdate.newHandle;
    if (m.goAway) { try { sock.close(4000, 'goAway'); } catch {} return; }
    if (m.toolCall) aoTool(m.toolCall.functionCalls, sock);
    const sc = m.serverContent; if (!sc) return;
    if (sc.interrupted) calar();
    if (sc.turnComplete) { turnos++; if (restoCartao && !/show_card/i.test(restoCartao)) { const r = restoCartao; restoCartao = ''; escrever('prof', r + ' '); } restoCartao = ''; }
    if (sc.inputTranscription?.text) escrever('aluno', sc.inputTranscription.text);
    for (const p of sc.modelTurn?.parts ?? []) if (p.inlineData?.data && /audio/.test(p.inlineData.mimeType || '')) tocar(decodificar(p.inlineData.data));
    if (sc.outputTranscription?.text) escrever('prof', sc.outputTranscription.text);
  };
  sock.onclose = (e) => {
    if (ws !== sock) return;
    pronto = false; caiuAMeio = true;
    if (e.code === 1008 || e.code === 1007) handle = null;
    if (motivoParar === 'limite') return parar();
    som('caiu');
    religar('');
  };
}
function religar(msg) {
  if (!ligado) return;
  tentativas++;
  btn.classList.add('liga');
  estado('⏳', 'A religar…', msg || 'A aula continua já.', !!msg);
  if (tentativas > 8) { parar(true); estado('📵', 'Sem ligação', 'Toca no botão para tentar outra vez.', true); som('erro'); dizer('A ligação falhou. Toca no botão verde para tentar outra vez.'); return; }
  setTimeout(ligar, Math.min(8000, 600 * tentativas));
}
addEventListener('online', () => { if (ligado && !pronto) { tentativas = Math.max(tentativas, 1); ligar(); } });
addEventListener('offline', () => { if (ligado && !SIM) { estado('📵', 'Sem internet', 'Volta sozinha quando a rede voltar.', true); som('caiu'); } });

async function comecar() {
  if (ligado) return;
  ligado = true; tentativas = 0; handle = null; abrir = true; aprendeuHoje = false; completou = false; terminando = false; fecharDepois = false; avisouFim = false; motivoParar = ''; caiuAMeio = false; lado = ''; log = []; cartaoAtual = null; gravBuf = []; gravN = 0; gravar = false;
  btn.classList.add('on'); $('icoPlay').hidden = true; $('icoStop').hidden = false; btn.setAttribute('aria-label', 'Parar a aula');
  $('legenda').textContent = ''; $('legenda').hidden = !dados.defs.legendas;
  estado('⏳', 'A ligar…', 'Se o navegador perguntar, permite o microfone.');
  renderAula();
  try { // saída de som: nunca impede a aula (o AudioContext só nasce aqui, depois do toque — exigência do Safari)
    ctxOut = ctxOut || new (window.AudioContext || window.webkitAudioContext)();
    await Promise.race([ctxOut.resume(), new Promise((r) => setTimeout(r, 1500))]);
    try { if (navigator.audioSession) navigator.audioSession.type = 'play-and-record'; } catch {}
    if (IOS && !saidaIOS) { // no iPhone, o som por um <audio> sai pelo altifalante e não pelo auscultador
      try { const dest = ctxOut.createMediaStreamDestination(); const a = new Audio(); a.srcObject = dest.stream; a.playsInline = true; a.setAttribute('playsinline', ''); saidaIOS = a; destino = dest; } catch {}
    }
    if (saidaIOS) saidaIOS.play().catch(() => {});
  } catch {}
  try {
    if (!SIM) {
      stream = await navigator.mediaDevices.getUserMedia({ audio: { echoCancellation: true, noiseSuppression: true, autoGainControl: true, channelCount: 1 } });
      ctxIn = new (window.AudioContext || window.webkitAudioContext)();
      await ctxIn.audioWorklet.addModule(URL.createObjectURL(new Blob([WORKLET], { type: 'application/javascript' })));
      const src = ctxIn.createMediaStreamSource(stream), node = new AudioWorkletNode(ctxIn, 'cap'), mudo = ctxIn.createGain();
      mudo.gain.value = 0; src.connect(node); node.connect(mudo); mudo.connect(ctxIn.destination);
      node.port.onmessage = (e) => aoFrame(e.data);
    }
  } catch {
    parar(true); estado('🎤', 'Sem microfone', 'Toca no cadeado ao lado do endereço e permite o microfone.', true); som('erro'); dizer('Preciso do microfone. Permite o microfone e toca outra vez no botão verde.'); return;
  }
  await pedirEcra();
  clearInterval(timerPulso); clearTimeout(timerCiclo);
  timerPulso = setInterval(() => { if (pronto) segDesdePulso += 1; }, 1000);
  timerCiclo = setTimeout(function ciclo() { if (!ligado) return; pulso(); timerCiclo = setTimeout(ciclo, 30000); }, 30000);
  requestAnimationFrame(anima);
  ligar();
}
function terminar() {
  if (!pronto || ws?.readyState !== 1) return parar();
  terminando = true; btn.setAttribute('aria-label', 'Sair já');
  estado('🌙', 'A fechar a aula…', 'Ela faz um resumo e guarda.');
  ws.send(JSON.stringify({ realtimeInput: { text: '[O aluno quer parar agora. Faz um resumo de 20 segundos, chama save_progress e despede-te.]' } }));
  timerFim = setTimeout(() => { fecharDepois = true; }, 35000);
}
function parar(semEstado) {
  clearTimeout(timerFim); clearInterval(timerPulso); clearTimeout(timerCiclo);
  if (ligado && sessao && segDesdePulso > 0) pulso();
  const medAntes = new Set(ganhas());
  if (ligado && aprendeuHoje) { curso().aulas++; dados.retomar = null; guardar(); som('fim'); }
  if (ligado && gravN) guardarVoz();
  ligado = false; pronto = false; terminando = false; fecharDepois = false; sessao = null;
  const s = ws; ws = null; try { s?.close(); } catch {}
  stream?.getTracks().forEach((t) => t.stop()); stream = null;
  try { ctxIn?.close(); } catch {} ctxIn = null;
  fila = new Float32Array(0); saida = []; calar();
  try { wake?.release(); } catch {} wake = null;
  btn.classList.remove('on', 'fala', 'liga'); $('cartao').classList.remove('fala');
  $('icoPlay').hidden = false; $('icoStop').hidden = true;
  renderAula();
  const novas = ganhas().filter((m) => !medAntes.has(m));
  if (novas.length) { const m = MEDALHAS.find((x) => x[0] === novas[0]); setTimeout(() => { som('medalha'); aviso(`🏅 Nova medalha: ${m[1]}`); dizer(`Parabéns! Ganhaste a medalha ${m[1]}.`); }, 900); }
  if (motivoParar === 'limite') { motivoParar = ''; mostrarFim('limite_dia'); return; }
  if (!semEstado) estado(aprendeuHoje ? '✅' : '😴', aprendeuHoje ? 'Aula guardada' : 'Parada', aprendeuHoje ? 'Amanhã continuamos daqui.' : 'Toca no botão para continuar.');
}
function mostrarFim(motivo) {
  if (!est) { aviso('Acabaram os minutos de hoje'); return; }
  atualizarEstado().finally(() => {
    pilha = [{ nome: 'inicio' }, { nome: 'fim', arg: { motivo } }];
    try { history.pushState({ n: 2 }, ''); } catch {}
    desenhar(true);
  });
}

btn.onclick = () => { interagiu = true; if (!ligado) comecar(); else if (terminando) parar(); else terminar(); };
const pedir = (txt) => { if (pronto && ws?.readyState === 1) { calar(); ws.send(JSON.stringify({ realtimeInput: { text: txt } })); } };
$('cRepete').onclick = () => pedir('[repete: diz outra vez a última frase, devagar, e pede para repetir]');
$('cDevagar').onclick = () => pedir('[mais devagar: fala mais devagar a partir de agora e repete a última frase]');
$('cNaoPercebi').onclick = () => pedir('[não percebi: explica outra vez na língua dele, mais simples e com um exemplo]');
$('cParar').onclick = () => { if (ligado) terminar(); };
$('aSair').onclick = () => { if (ligado) terminar(); else voltar(); };
async function pedirEcra() { try { wake = await navigator.wakeLock?.request('screen'); wake?.addEventListener('release', () => { wake = null; }); } catch {} }
document.addEventListener('visibilitychange', () => { if (document.visibilityState === 'visible' && ligado && !wake) pedirEcra(); });

// ---------- instalar (PWA) ----------
if ('serviceWorker' in navigator && !SIM) addEventListener('load', () => navigator.serviceWorker.register('sw.js').catch(() => {}));

// ---------- arranque ----------
async function arrancar() {
  aplicarDefs();
  const b = Q.get('b');
  if (b) { // vindo do Bora App: entra sozinho e tira o bilhete do endereço
    const limpo = new URL(location.href); limpo.searchParams.delete('b');
    try { history.replaceState(null, '', limpo.pathname + limpo.search + limpo.hash); } catch {}
    novaEntrada();
    let j; try { j = await api('entrar_bilhete', { bilhete: b }); } catch { j = { ok: false, motivo: 'rede' }; }
    if (j.ok) return entrou(j);
    return irEntrada(j.motivo === 'rede' ? '📵 Sem internet' : '⌛ O link já foi usado. Entra com o código.');
  }
  if (!entrada) return irEntrada();
  irRaiz(dados.lingua ? 'inicio' : 'linguas', dados.lingua ? undefined : { onb: 1 });
  let j; try { j = await api('estado'); } catch { j = null; }
  if (j && j.ok) { aplicarEstado(j); await lerProgresso(); if (!ligado && tela && tela.nome !== 'aula') desenhar(); agendarLembrete(); }
  else if (j && j.motivo === 'sem_conta') irEntrada();
}
arrancar();

// ganchos só para os testes automáticos (não mudam nada para quem usa)
window.__professora = {
  dados: () => dados, log: () => log, cartao: () => cartaoAtual, tela: () => tela && tela.nome, estadoServ: () => est,
  estado: () => ({ ligado, pronto, sessao, segHoje, limiteSeg, tentativas, handle: !!handle, turnos, aFalar: aFalar(), estado: $('estadoTxt').textContent, modo }),
  pulsoAgora: () => pulso(), fecharLigacao: () => { try { ws?.close(4001, 'teste'); } catch {} },
  dizerTexto: (t) => { if (pronto && ws?.readyState === 1) { log.push({ quem: 'aluno', txt: '(texto) ' + t }); lado = 'texto'; ws.send(JSON.stringify({ realtimeInput: { text: t } })); } },
};
})();
