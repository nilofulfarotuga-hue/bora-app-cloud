// Tradutor Bora v2 — conversa frente a frente, dois modos:
//  • Poupança (por defeito, grátis): reconhecimento de voz do telemóvel + tradução de texto no servidor + voz do telemóvel.
//  • Voz natural (premium, minutos contados): Gemini Live, como a v1 (espera a pessoa acabar e traduz em voz alta).
// Servidor: docs/ferramentas/CONTRATO-SERVIDOR.md. Com ?simular=1 o servidor é imitado dentro da página (só para testes).
'use strict';
(() => {
const SERVIDOR = 'https://ojykpzwqrtusfeakzrna.supabase.co/functions/v1/ferramentas';
const SUPA_URL = 'https://ojykpzwqrtusfeakzrna.supabase.co';
const SUPA_CHAVE_PUBLICA = 'sb_publishable_ylfhSuS2D_JoKmtFY-x6-A_DlOgHhVP';
const SUPA_JS = 'https://cdn.jsdelivr.net/npm/@supabase/supabase-js@2.45.4/+esm';
const WSURL = 'wss://generativelanguage.googleapis.com/ws/google.ai.generativelanguage.v1beta.GenerativeService.BidiGenerateContentConstrained';
const WORKLET = "class Cap extends AudioWorkletProcessor{process(i){const c=i[0]&&i[0][0];if(c)this.port.postMessage(c.slice(0));return true}}registerProcessor('cap',Cap)";
const LINK_CRIAR_CONTA = 'https://boraguarda.com/app';

const params = new URLSearchParams(location.search);
const SIMULAR = params.get('simular') === '1';
const $ = (s, el = document) => el.querySelector(s);
const $$ = (s, el = document) => [...el.querySelectorAll(s)];
const espera = (ms) => new Promise((r) => setTimeout(r, ms));
const ls = {
  ler(k, d) { try { const v = localStorage.getItem(k); return v == null ? d : JSON.parse(v); } catch { return d; } },
  gravar(k, v) { try { localStorage.setItem(k, JSON.stringify(v)); } catch {} },
  tirar(k) { try { localStorage.removeItem(k); } catch {} },
};

// ------------------------------------------------------------------ línguas
// c = código BCP47 (reconhecimento e voz), n = nome na própria língua, pt = nome em português, en = nome para a instrução do Gemini,
// f = bandeira, d = "toque no microfone e fale" na própria língua (para o lado da outra pessoa).
const L = [
  ['pt-PT', 'Português', 'Português (Portugal)', 'European Portuguese', '🇵🇹', 'Toque no microfone e fale'],
  ['pt-BR', 'Português (Brasil)', 'Português do Brasil', 'Brazilian Portuguese', '🇧🇷', 'Toque no microfone e fale'],
  ['en-GB', 'English', 'Inglês', 'English', '🇬🇧', 'Tap the microphone and speak'],
  ['fr-FR', 'Français', 'Francês', 'French', '🇫🇷', 'Touchez le micro et parlez'],
  ['es-ES', 'Español', 'Espanhol', 'Spanish', '🇪🇸', 'Toca el micrófono y habla'],
  ['uk-UA', 'Українська', 'Ucraniano', 'Ukrainian', '🇺🇦', 'Торкніться мікрофона і говоріть'],
  ['ne-NP', 'नेपाली', 'Nepalês', 'Nepali', '🇳🇵', 'माइक्रोफोन थिच्नुहोस् र बोल्नुहोस्'],
  ['hi-IN', 'हिन्दी', 'Hindi', 'Hindi', '🇮🇳', 'माइक्रोफ़ोन दबाएँ और बोलें'],
  ['ar-SA', 'العربية', 'Árabe', 'Arabic', '🇸🇦', 'المس الميكروفون وتكلم'],
  ['ur-PK', 'اردو', 'Urdu', 'Urdu', '🇵🇰', 'مائیکروفون دبائیں اور بولیں'],
  ['bn-BD', 'বাংলা', 'Bengali', 'Bengali', '🇧🇩', 'মাইক্রোফোনে চাপ দিন এবং বলুন'],
  ['pa-IN', 'ਪੰਜਾਬੀ', 'Punjabi', 'Punjabi', '🇮🇳', 'ਮਾਈਕ੍ਰੋਫ਼ੋਨ ਦਬਾਓ ਅਤੇ ਬੋਲੋ'],
  ['de-DE', 'Deutsch', 'Alemão', 'German', '🇩🇪', 'Tippen Sie auf das Mikrofon und sprechen Sie'],
  ['it-IT', 'Italiano', 'Italiano', 'Italian', '🇮🇹', 'Tocca il microfono e parla'],
  ['ro-RO', 'Română', 'Romeno', 'Romanian', '🇷🇴', 'Atingeți microfonul și vorbiți'],
  ['ru-RU', 'Русский', 'Russo', 'Russian', '🇷🇺', 'Нажмите на микрофон и говорите'],
  ['zh-CN', '中文', 'Chinês', 'Mandarin Chinese', '🇨🇳', '点击麦克风说话'],
  ['en-US', 'English (US)', 'Inglês (EUA)', 'American English', '🇺🇸', 'Tap the microphone and speak'],
  ['tr-TR', 'Türkçe', 'Turco', 'Turkish', '🇹🇷', 'Mikrofona dokunun ve konuşun'],
  ['pl-PL', 'Polski', 'Polaco', 'Polish', '🇵🇱', 'Dotknij mikrofonu i mów'],
  ['nl-NL', 'Nederlands', 'Neerlandês', 'Dutch', '🇳🇱', 'Tik op de microfoon en spreek'],
  ['bg-BG', 'Български', 'Búlgaro', 'Bulgarian', '🇧🇬', 'Докоснете микрофона и говорете'],
  ['fa-IR', 'فارسی', 'Persa', 'Persian', '🇮🇷', 'میکروفون را لمس کنید و صحبت کنید'],
  ['vi-VN', 'Tiếng Việt', 'Vietnamita', 'Vietnamese', '🇻🇳', 'Chạm vào micrô và nói'],
  ['th-TH', 'ไทย', 'Tailandês', 'Thai', '🇹🇭', 'แตะไมโครโฟนแล้วพูด'],
  ['id-ID', 'Bahasa Indonesia', 'Indonésio', 'Indonesian', '🇮🇩', 'Ketuk mikrofon dan bicara'],
  ['fil-PH', 'Filipino', 'Filipino', 'Filipino', '🇵🇭', 'Pindutin ang mikropono at magsalita'],
  ['ja-JP', '日本語', 'Japonês', 'Japanese', '🇯🇵', 'マイクをタップして話してください'],
  ['ko-KR', '한국어', 'Coreano', 'Korean', '🇰🇷', '마이크를 누르고 말하세요'],
  ['el-GR', 'Ελληνικά', 'Grego', 'Greek', '🇬🇷', 'Αγγίξτε το μικρόφωνο και μιλήστε'],
  ['he-IL', 'עברית', 'Hebraico', 'Hebrew', '🇮🇱', 'גע במיקרופון ודבר'],
  ['cs-CZ', 'Čeština', 'Checo', 'Czech', '🇨🇿', 'Klepněte na mikrofon a mluvte'],
  ['hu-HU', 'Magyar', 'Húngaro', 'Hungarian', '🇭🇺', 'Érintse meg a mikrofont, és beszéljen'],
  ['sv-SE', 'Svenska', 'Sueco', 'Swedish', '🇸🇪', 'Tryck på mikrofonen och prata'],
  ['da-DK', 'Dansk', 'Dinamarquês', 'Danish', '🇩🇰', 'Tryk på mikrofonen og tal'],
  ['nb-NO', 'Norsk', 'Norueguês', 'Norwegian', '🇳🇴', 'Trykk på mikrofonen og snakk'],
  ['fi-FI', 'Suomi', 'Finlandês', 'Finnish', '🇫🇮', 'Napauta mikrofonia ja puhu'],
  ['ka-GE', 'ქართული', 'Georgiano', 'Georgian', '🇬🇪', 'შეეხეთ მიკროფონს და ილაპარაკეთ'],
  ['ta-IN', 'தமிழ்', 'Tâmil', 'Tamil', '🇮🇳', 'மைக்ரோஃபோனைத் தொட்டு பேசுங்கள்'],
  ['gu-IN', 'ગુજરાતી', 'Guzerate', 'Gujarati', '🇮🇳', 'માઇક્રોફોન દબાવો અને બોલો'],
  ['mr-IN', 'मराठी', 'Marati', 'Marathi', '🇮🇳', 'मायक्रोफोन दाबा आणि बोला'],
  ['si-LK', 'සිංහල', 'Cingalês', 'Sinhala', '🇱🇰', 'මයික්‍රොෆෝනය ස්පර්ශ කර කතා කරන්න'],
  ['ms-MY', 'Bahasa Melayu', 'Malaio', 'Malay', '🇲🇾', 'Ketik mikrofon dan bercakap'],
  ['sw-KE', 'Kiswahili', 'Suaíli', 'Swahili', '🇰🇪', 'Gusa maikrofoni na uzungumze'],
  ['am-ET', 'አማርኛ', 'Amárico', 'Amharic', '🇪🇹', 'ማይክሮፎኑን ይንኩ እና ይናገሩ'],
  ['ca-ES', 'Català', 'Catalão', 'Catalan', '🇪🇸', 'Toca el micròfon i parla'],
  ['gl-ES', 'Galego', 'Galego', 'Galician', '🇪🇸', 'Toca o micrófono e fala'],
].map(([c, n, pt, en, f, d]) => ({ c, n, pt, en, f, d }));
const PRINCIPAIS_DELE = ['en-GB', 'fr-FR', 'es-ES', 'uk-UA', 'ne-NP', 'hi-IN', 'ar-SA', 'de-DE', 'it-IT', 'ro-RO', 'ur-PK', 'zh-CN'];
const RTL = /^(ar|ur|fa|he)/;
function lingua(c) {
  if (!c) return null;
  const x = L.find((l) => l.c.toLowerCase() === String(c).toLowerCase());
  if (x) return x;
  const base = String(c).toLowerCase().split(/[-_]/)[0];
  if (base === 'pt') return L[0];
  return L.find((l) => l.c.toLowerCase().startsWith(base + '-')) || null;
}
const mesmaLingua = (a, b) => !!a && !!b && String(a).toLowerCase().split(/[-_]/)[0] === String(b).toLowerCase().split(/[-_]/)[0];

// ------------------------------------------------------------------ preferências, histórico
const prefs = Object.assign(
  { minha: 'pt-PT', outra: 'auto', detetada: null, modo: 'poupanca', recentes: [], vel: 1, espera: 1300, alternar: true },
  ls.ler('tradutor-v2-prefs', {})
);
const guardarPrefs = () => ls.gravar('tradutor-v2-prefs', prefs);
let historico = ls.ler('tradutor-v2-historico', []);
let favAtualizado = ls.ler('tradutor-v2-fav-em', 0);
const guardarHistorico = () => { if (historico.length > 400) historico = historico.filter((h, i) => h.fav || i >= historico.length - 400); ls.gravar('tradutor-v2-historico', historico); };
const outraEfetiva = () => (prefs.outra === 'auto' ? prefs.detetada : prefs.outra);

// ------------------------------------------------------------------ servidor (e o servidor imitado)
function obterEntrada() {
  let e = ls.ler('bora-entrada', null);
  if (typeof e === 'string' && /^[0-9a-f]{64}$/.test(e)) return e;
  try { const raw = localStorage.getItem('bora-entrada'); if (raw && /^[0-9a-f]{64}$/.test(raw)) return raw; } catch {}
  const b = new Uint8Array(32); crypto.getRandomValues(b);
  e = [...b].map((x) => x.toString(16).padStart(2, '0')).join('');
  try { localStorage.setItem('bora-entrada', e); } catch {}
  return e;
}
let entrada = obterEntrada();
let estadoConta = null;

async function api(action, extra = {}) {
  const corpo = { action, entrada, ...extra };
  if (SIMULAR) return simServidor(corpo);
  try {
    const r = await fetch(/^pacote_/.test(action) ? SERVIDOR + '-pacote' : SERVIDOR, { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(corpo) });
    const j = await r.json().catch(() => null);
    return j && typeof j === 'object' ? j : { ok: false, motivo: 'servidor' };
  } catch { return { ok: false, motivo: 'rede' }; }
}

// --- servidor imitado (?simular=1&minutos=N para começar com N minutos de voz natural; &pacote=0 &tokens=0 &convite=0 desligam saídas)
const SIM = ls.ler('tradutor-sim', null) || { conta: false, seg: 0, extra: 0, saldo: 240, pedidos: 0, progresso: null, confirmar: 0, sessoes: 0 };
if (SIMULAR && params.has('minutos')) { SIM.seg = Math.max(0, 600 - Number(params.get('minutos')) * 60); SIM.extra = 0; }
const simGuardar = () => ls.gravar('tradutor-sim', SIM);
const SIM_FRASES = [
  ['Olá, onde fica a farmácia?', 'Hello, where is the pharmacy?'],
  ['Bom dia, tem alergias?', 'Good morning, do you have any allergies?'],
  ['Onde deixo a encomenda?', 'Where should I leave the parcel?'],
  ['Fica a cinco minutos daqui, sempre em frente.', "It's five minutes from here, straight ahead."],
  ['Obrigado, até logo.', 'Thank you, see you later.'],
  ['Pode repetir mais devagar?', 'Can you repeat that more slowly?'],
];
function simEstado() {
  const off = (k) => params.get(k) === '0';
  return {
    ok: true, nome: 'Ana', bloqueado: false,
    professora: { ligada: true, segundos_hoje: 0, limite_segundos: 600 },
    tradutor_premium: { ligado: !off('premium'), segundos_hoje: SIM.seg, limite_segundos: 600 + SIM.extra },
    tradutor_poupanca: { ligado: true, pedidos_hoje: SIM.pedidos, limite_pedidos: 0 },
    tokens: { saldo: SIM.saldo, usaveis: Math.floor(SIM.saldo / 2) },
    pagar_tokens: { ligado: !off('tokens'), tokens_por_minuto: 5, opcoes: [10, 30] },
    pacote: { ligado: !off('pacote'), minutos: 60, preco_cents: 199 },
    convite: { ligado: !off('convite'), minutos: 20, codigo: 'BORA-ANA-1A2B', link: 'https://boraguarda.com/c/BORA-ANA-1A2B' },
    bonus: null,
  };
}
function simTraduz(texto, de, para) {
  const t = texto.trim().toLowerCase();
  for (const [pt, en] of SIM_FRASES) {
    if (pt.toLowerCase() === t) return mesmaLingua(para, 'pt') ? pt : en;
    if (en.toLowerCase() === t) return mesmaLingua(para, 'pt') ? pt : en;
  }
  return `[${(para || '?').split('-')[0]}] ${texto}`;
}
const simDetecta = (t) => (/[ãõçáéíóú]|\b(você|onde|obrigad|olá|tem|fica)\b/i.test(t) ? 'pt-PT' : /[¿¡ñ]/.test(t) ? 'es-ES' : 'en-GB');
async function simServidor(c) {
  await espera(90);
  const restante = () => 600 + SIM.extra - SIM.seg;
  const comConta = (f) => (SIM.conta ? f() : { ok: false, motivo: 'sem_conta' });
  let r;
  switch (c.action) {
    case 'estado': r = comConta(simEstado); break;
    case 'entrar_codigo': if (c.codigo === '123456') { SIM.conta = true; r = simEstado(); } else r = { ok: false, motivo: 'codigo' }; break;
    case 'entrar_bilhete': if (/^[0-9a-f]{32}$/.test(c.bilhete || '')) { SIM.conta = true; r = simEstado(); } else r = { ok: false, motivo: 'bilhete' }; break;
    case 'entrar_senha': if (c.jwt) { SIM.conta = true; r = simEstado(); } else r = { ok: false, motivo: 'senha' }; break;
    case 'sair': SIM.conta = false; r = { ok: true }; break;
    case 'traduzir': r = comConta(() => { SIM.pedidos++; return { ok: true, traducao: simTraduz(c.texto, c.de, c.para), de_detectado: c.de === 'auto' ? simDetecta(c.texto) : c.de }; }); break;
    case 'token': r = comConta(() => {
      if (params.get('premium') === '0') return { ok: false, motivo: 'desligado' };
      if (restante() <= 0) return { ok: false, motivo: 'limite_dia' };
      SIM.sessoes++; SIM.seg += 0; return { ok: true, token: 'simulado', sessao: 'sim-' + SIM.sessoes, modelo: 'models/gemini-4-live', sessao_segundos: Math.min(900, restante()), restante_segundos: restante(), segundos_hoje: SIM.seg, limite_segundos: 600 + SIM.extra };
    }); break;
    case 'pulso': r = comConta(() => { SIM.seg += Math.max(0, Math.round(c.segundos || 0)); return { ok: true, restante_segundos: restante(), segundos_hoje: SIM.seg, limite_segundos: 600 + SIM.extra, desligado: false }; }); break;
    case 'progresso_ler': r = comConta(() => ({ ok: true, dados: SIM.progresso, atualizado_em: SIM.progresso?.atualizado_em || null })); break;
    case 'progresso_guardar': r = comConta(() => { SIM.progresso = c.dados; return { ok: true }; }); break;
    case 'pagar_tokens': r = comConta(() => {
      const custo = (c.minutos || 0) * 5;
      if (custo > SIM.saldo) return { ok: false, motivo: 'saldo' };
      if (custo > Math.floor(SIM.saldo / 2)) return { ok: false, motivo: 'metade' };
      SIM.saldo -= custo; SIM.extra += c.minutos * 60; return { ok: true, minutos: c.minutos, tokens_gastos: custo, estado: simEstado() };
    }); break;
    case 'pacote_mbway': r = comConta(() => (/^\+3519\d{8}$/.test(c.telefone || '') ? (SIM.confirmar = 0, { ok: true, payment_intent_id: 'pi_simulado' }) : { ok: false, motivo: 'telefone' })); break;
    case 'pacote_confirmar': r = comConta(() => { SIM.confirmar++; if (SIM.confirmar < 2) return { ok: false, motivo: 'pendente' }; SIM.extra += 3600; return { ok: true, minutos: 60 }; }); break;
    default: r = { ok: false, motivo: 'acao' };
  }
  simGuardar();
  sim.chamadas.push({ action: c.action, ok: r.ok, motivo: r.motivo || null });
  return JSON.parse(JSON.stringify(r));
}
const sim = { chamadas: [] };

// ------------------------------------------------------------------ ecrãs e avisos
const ecras = { arranque: $('#ecra-arranque'), entrar: $('#ecra-entrar'), conversa: $('#ecra-conversa') };
let ecraAtual = 'arranque';
function mostrarEcra(n) { ecraAtual = n; for (const [k, el] of Object.entries(ecras)) el.hidden = k !== n; }
let avisoTimer = 0;
function aviso(txt, ms = 4500) {
  const el = $('#aviso');
  el.textContent = txt; el.hidden = false;
  clearTimeout(avisoTimer); avisoTimer = setTimeout(() => { el.hidden = true; }, ms);
}
const vibrar = (ms = 25) => { try { navigator.vibrate?.(ms); } catch {} };
function abrir(dlg) { if (!dlg.open) { try { dlg.showModal(); } catch { dlg.setAttribute('open', ''); } } }
function fechar(dlg) { if (dlg.open) dlg.close(); }
$$('dialog').forEach((d) => {
  d.addEventListener('click', (e) => { if (e.target.closest('[data-fechar]')) fechar(d); else if (e.target === d && d.classList.contains('baixa')) fechar(d); });
});

// ------------------------------------------------------------------ voz do telemóvel (speechSynthesis)
let vozes = [];
const temVoz = 'speechSynthesis' in window;
function carregarVozes() { try { vozes = speechSynthesis.getVoices() || []; } catch { vozes = []; } }
if (temVoz) { carregarVozes(); speechSynthesis.addEventListener?.('voiceschanged', carregarVozes); }
function melhorVoz(lang) {
  if (!vozes.length) carregarVozes();
  const alvo = String(lang).toLowerCase(), base = alvo.split('-')[0];
  let melhor = null, pontos = -99;
  for (const v of vozes) {
    const vl = String(v.lang || '').toLowerCase().replace('_', '-');
    if (vl.split('-')[0] !== base) continue;
    let p = 0;
    if (vl === alvo) p += 6;
    if (/natural|neural|enhanced|premium|siri|wavenet|online/i.test(v.name)) p += 4;
    if (/google/i.test(v.name)) p += 3;
    if (/compact|eloquence|espeak/i.test(v.name)) p -= 4;
    if (v.localService) p += 1;
    if (v.default) p += 0.5;
    if (p > pontos) { pontos = p; melhor = v; }
  }
  return melhor;
}
let aFalarTTS = false, ttsGuarda = 0, ttsSeq = 0;
const semVozAvisada = new Set();
function falar(texto, lang, fim) {
  const seq = ++ttsSeq;
  const acabar = () => { if (seq !== ttsSeq) return; clearTimeout(ttsGuarda); aFalarTTS = false; atualizarMics(); fim?.(); };
  if (!temVoz || !texto) { setTimeout(acabar, 0); return; }
  try { speechSynthesis.cancel(); } catch {}
  const u = new SpeechSynthesisUtterance(texto);
  u.lang = lang; u.rate = prefs.vel; u.volume = 1; u.pitch = 1;
  const v = melhorVoz(lang);
  if (v) u.voice = v;
  else if (vozes.length && !semVozAvisada.has(lang)) semVozAvisada.add(lang), aviso(`Este telemóvel não tem voz em ${lingua(lang)?.pt || lang}. Mostre o texto.`);
  u.onend = acabar; u.onerror = acabar;
  aFalarTTS = true; atualizarMics();
  // alguns telemóveis nunca chamam onend: guarda pelo tamanho do texto
  ttsGuarda = setTimeout(acabar, 2500 + texto.length * 110 / prefs.vel);
  try { speechSynthesis.speak(u); } catch { acabar(); }
}
function calarTTS() { ttsSeq++; clearTimeout(ttsGuarda); aFalarTTS = false; try { speechSynthesis.cancel(); } catch {} }

// ------------------------------------------------------------------ ENTRAR
const caixas = $$('#caixas input');
function codigoEscrito() { return caixas.map((i) => i.value).join(''); }
function atualizarCodigo() { $('#entrar-codigo').disabled = !/^\d{6}$/.test(codigoEscrito()); }
caixas.forEach((inp, i) => {
  inp.addEventListener('input', () => {
    const d = inp.value.replace(/\D/g, '');
    if (d.length > 1) { // colou o código todo
      d.slice(0, 6).split('').forEach((x, k) => { if (caixas[i + k]) caixas[i + k].value = x; });
      caixas[Math.min(5, i + d.length - 1)].focus();
    } else { inp.value = d; if (d && caixas[i + 1]) caixas[i + 1].focus(); }
    $('#codigo-erro').textContent = '';
    atualizarCodigo();
    if (/^\d{6}$/.test(codigoEscrito())) $('#form-codigo').requestSubmit();
  });
  inp.addEventListener('keydown', (e) => { if (e.key === 'Backspace' && !inp.value && caixas[i - 1]) { caixas[i - 1].focus(); caixas[i - 1].value = ''; atualizarCodigo(); } });
  inp.addEventListener('focus', () => inp.select());
});
let aEntrar = false;
$('#form-codigo').addEventListener('submit', async (e) => {
  e.preventDefault();
  const codigo = codigoEscrito();
  if (!/^\d{6}$/.test(codigo) || aEntrar) return;
  aEntrar = true; $('#entrar-codigo').disabled = true;
  const r = await api('entrar_codigo', { codigo });
  aEntrar = false;
  if (r.ok) return entrou(r);
  const msg = r.motivo === 'rede' ? 'Sem internet. Ligue os dados ou o Wi-Fi e tente outra vez.' : r.motivo === 'bloqueado' ? 'Esta conta está bloqueada. Fale com o Bora.' : 'Código errado ou fora de prazo. Peça um novo na app Bora.';
  $('#codigo-erro').textContent = msg; falar(msg, 'pt-PT');
  caixas.forEach((i) => (i.value = '')); caixas[0].focus(); atualizarCodigo();
});
$('#form-senha').addEventListener('submit', async (e) => {
  e.preventDefault();
  const email = $('#senha-email').value.trim(), senha = $('#senha-senha').value;
  const erro = $('#senha-erro');
  if (!email || !senha) { erro.textContent = 'Escreva o email e a senha da conta Bora.'; return; }
  erro.textContent = 'A entrar…';
  let r;
  if (SIMULAR) r = await api('entrar_senha', { jwt: 'simulado' });
  else {
    try {
      const { createClient } = await import(SUPA_JS);
      const sb = createClient(SUPA_URL, SUPA_CHAVE_PUBLICA, { auth: { persistSession: false, autoRefreshToken: false, detectSessionInUrl: false } });
      const { data, error } = await sb.auth.signInWithPassword({ email, password: senha });
      if (error || !data?.session) { erro.textContent = 'Email ou senha errados.'; return; }
      r = await api('entrar_senha', { jwt: data.session.access_token });
      sb.auth.signOut().catch(() => {});
    } catch { erro.textContent = 'Sem internet. Tente outra vez.'; return; }
  }
  if (r.ok) { erro.textContent = ''; $('#senha-senha').value = ''; return entrou(r); }
  erro.textContent = r.motivo === 'bloqueado' ? 'Esta conta está bloqueada. Fale com o Bora.' : 'Não consegui entrar com esta conta.';
});
const TXT_ENTRAR = 'Para entrar, abra a app Bora no seu telemóvel. Toque em Ferramentas e depois em Entrar noutro aparelho. Escreva aqui os seis números que aparecem. Se ainda não tem conta, toque em Criar conta no Bora.';
let entrarFalado = false;
$('#entrar-ouvir').addEventListener('click', () => {
  entrarFalado = true;
  const b = $('#entrar-ouvir');
  if (aFalarTTS) { calarTTS(); b.classList.remove('a-falar'); return; }
  b.classList.add('a-falar');
  falar(TXT_ENTRAR, 'pt-PT', () => b.classList.remove('a-falar'));
});
// quem não sabe ler: ao primeiro toque no ecrã de entrada, a página explica-se em voz alta
ecras.entrar.addEventListener('pointerdown', (e) => {
  if (entrarFalado || e.target.closest('input, button, a, summary')) return;
  entrarFalado = true; $('#entrar-ouvir').click(); entrarFalado = true;
}, { passive: true });

function mostrarEntrar(msg) {
  pararTudo();
  mostrarEcra('entrar');
  $('#codigo-erro').textContent = msg || '';
  caixas.forEach((i) => (i.value = '')); atualizarCodigo();
}
async function entrou(estado) {
  estadoConta = estado;
  if (estado.bloqueado) return mostrarEntrar('Esta conta está bloqueada. Fale com o Bora.');
  $('#menu-nome').textContent = estado.nome ? `(${estado.nome})` : '';
  mostrarEcra('conversa');
  if (prefs.modo === 'premium' && !premiumLigadoNoServidor()) prefs.modo = 'poupanca';
  desenharTudo();
  if (estado.bonus?.minutos) aviso(`Ganhou mais ${estado.bonus.minutos} minutos com o convite.`);
  lerProgresso();
}
async function atualizarEstado() { const r = await api('estado'); if (r.ok) { estadoConta = r; desenharModo(); } else if (r.motivo === 'sem_conta') mostrarEntrar(); return r; }

// ------------------------------------------------------------------ progresso (favoritas no servidor)
let progressoTimer = 0;
function dadosProgresso() {
  return { favoritas: historico.filter((h) => h.fav).slice(-150), minha: prefs.minha, outra: prefs.outra, recentes: prefs.recentes, atualizado_em: favAtualizado || Date.now() };
}
function guardarProgresso() {
  clearTimeout(progressoTimer);
  progressoTimer = setTimeout(() => { api('progresso_guardar', { ferramenta: 'tradutor', dados: dadosProgresso() }); }, SIMULAR ? 150 : 1500);
}
async function lerProgresso() {
  const r = await api('progresso_ler', { ferramenta: 'tradutor' });
  const d = r.ok && r.dados;
  if (!d || !Array.isArray(d.favoritas)) return;
  if ((d.atualizado_em || 0) <= favAtualizado) { if ((d.atualizado_em || 0) < favAtualizado) guardarProgresso(); return; }
  const ids = new Set(d.favoritas.map((f) => f.id));
  historico.forEach((h) => { h.fav = ids.has(h.id); });
  for (const f of d.favoritas) if (!historico.some((h) => h.id === f.id)) historico.push({ ...f, fav: true });
  historico.sort((a, b) => a.t - b.t);
  favAtualizado = d.atualizado_em; ls.gravar('tradutor-v2-fav-em', favAtualizado);
  guardarHistorico(); desenharFalas();
}
function marcarFav(id, fav) {
  const h = historico.find((x) => x.id === id);
  if (!h) return;
  h.fav = fav ?? !h.fav;
  favAtualizado = Date.now(); ls.gravar('tradutor-v2-fav-em', favAtualizado);
  guardarHistorico(); guardarProgresso(); vibrar(15);
  aviso(h.fav ? 'Frase guardada nas favoritas.' : 'Tirada das favoritas.', 2200);
  desenharFalas();
  if ($('#dlg-historico').open) desenharHistorico();
  return h.fav;
}

// ------------------------------------------------------------------ desenhar a conversa
function textoPara(h, lado) {
  // lado 'minha' lê na minha língua; 'outra' lê na língua da outra pessoa
  const meu = h.quem === 'eu';
  if (lado === 'minha') return meu ? { txt: h.original, dele: false, lang: h.de } : { txt: h.traducao, dele: true, lang: h.para };
  return meu ? { txt: h.traducao, dele: true, lang: h.para } : { txt: h.original, dele: false, lang: h.de };
}
function desenharLado(lado) {
  const caixa = $('#falas-' + lado);
  const ultimos = historico.filter((h) => !h.apagada).slice(-14);
  caixa.textContent = '';
  if (!ultimos.length && !aoVivo[lado]) {
    const v = document.createElement('p'); v.className = 'vazio';
    if (lado === 'minha') { v.innerHTML = 'Toque no microfone e fale.<small>Quando parar de falar, eu digo a tradução em voz alta.</small>'; }
    else { const l = lingua(outraEfetiva()); v.textContent = l ? l.d : 'Tap the microphone and speak'; if (l) v.lang = l.c; if (l && RTL.test(l.c)) v.dir = 'rtl'; }
    caixa.append(v); return;
  }
  ultimos.forEach((h, i) => {
    const t = textoPara(h, lado);
    const el = document.createElement('div');
    el.className = 'fala ' + (t.dele ? 'dele' : 'meu') + (i < ultimos.length - 2 ? ' antiga' : '') + (h.erro || (t.dele && !t.txt) ? ' pendente' : '');
    el.dataset.id = h.id;
    const quem = document.createElement('span'); quem.className = 'fala-quem';
    if (h.fav) quem.innerHTML = '<svg><use href="#i-estrela-cheia"/></svg>';
    if (lado === 'minha') quem.append(t.dele ? 'A outra pessoa' : 'Eu');
    const txt = document.createElement('span'); txt.className = 'fala-txt';
    txt.textContent = t.txt || (h.erro ? '' : '…');
    if (t.lang) { txt.lang = t.lang; if (RTL.test(t.lang)) txt.dir = 'rtl'; }
    el.append(quem, txt);
    if (h.erro && t.dele) { const e = document.createElement('span'); e.className = 'fala-erro'; e.textContent = lado === 'minha' ? 'Não consegui traduzir. Toque para tentar outra vez.' : '⟳'; el.append(e); }
    caixa.append(el);
  });
  if (aoVivo[lado]) {
    const el = document.createElement('div'); el.className = 'fala meu ao-vivo';
    el.innerHTML = '<span class="fala-quem"></span><span class="fala-txt"></span>';
    el.lastChild.textContent = aoVivo[lado];
    caixa.append(el);
  }
  caixa.scrollTop = caixa.scrollHeight;
}
const aoVivo = { minha: '', outra: '' };
function desenharFalas() { desenharLado('minha'); desenharLado('outra'); }
function desenharChips() {
  for (const lado of ['minha', 'outra']) {
    const chip = $(`.chip-lingua[data-lado="${lado}"]`);
    const auto = lado === 'outra' && prefs.outra === 'auto';
    const l = lingua(lado === 'minha' ? prefs.minha : outraEfetiva());
    chip.classList.toggle('auto', auto && !l);
    const band = chip.querySelector('.chip-bandeira'), nome = chip.querySelector('.chip-nome');
    if (auto && !l) { band.innerHTML = '<svg><use href="#i-globo"/></svg>'; nome.textContent = 'Descobrir'; }
    else { band.textContent = l?.f || ''; nome.textContent = l ? l.n : '?'; }
    chip.setAttribute('aria-label', (lado === 'minha' ? 'A minha língua: ' : 'Língua da outra pessoa: ') + (auto && !l ? 'descobrir sozinho' : l?.pt || ''));
  }
}
function premiumLigadoNoServidor() { return estadoConta?.tradutor_premium?.ligado !== false; }
function segundosPremium() {
  if (live.ligado && live.restante != null) return Math.max(0, live.restante);
  const p = estadoConta?.tradutor_premium; if (!p) return 600;
  return Math.max(0, (p.limite_segundos || 0) - (p.segundos_hoje || 0));
}
function desenharModo() {
  $$('.modo-op').forEach((b) => b.setAttribute('aria-checked', String(b.dataset.modo === prefs.modo)));
  const prem = $('.modo-op[data-modo="premium"]');
  prem.classList.toggle('indisponivel', !premiumLigadoNoServidor());
  const s = segundosPremium();
  $('#modo-minutos').textContent = !premiumLigadoNoServidor() ? 'indisponível' : s <= 0 ? 'acabou hoje' : s < 60 ? `${s} s` : `${Math.floor(s / 60)} min`;
}
function desenharTudo() { desenharChips(); desenharModo(); desenharFalas(); atualizarMics(); }

// ------------------------------------------------------------------ estado dos microfones
let ouvindo = null;      // lado que o reconhecimento está a ouvir (poupança)
let traduzindo = null;   // lado cuja frase está a ser traduzida
let conversaAtiva = false;
function estadoLado(lado, txt, forte) { const p = $(`.estado-lado[data-lado="${lado}"]`); p.textContent = txt || ''; p.classList.toggle('forte', !!forte); }
function atualizarMics() {
  for (const lado of ['minha', 'outra']) {
    const b = $(`.mic[data-lado="${lado}"]`);
    const premiumAtivo = prefs.modo === 'premium' && live.ligado;
    const aOuvir = premiumAtivo ? live.pronto && !liveAFalar() : ouvindo === lado;
    const aFalarAqui = premiumAtivo ? liveAFalar() : aFalarTTS && falaPara === lado;
    b.classList.toggle('ouvir', !!aOuvir);
    b.classList.toggle('traduzir', !premiumAtivo && traduzindo === lado || (premiumAtivo && !live.pronto));
    b.classList.toggle('falar', !!aFalarAqui);
    b.classList.toggle('chamar', !premiumAtivo && !ouvindo && !traduzindo && !aFalarTTS && conversaAtiva && proximoLado === lado);
    if (!aOuvir) b.classList.remove('esperar');
    b.querySelector('.mic-icone use').setAttribute('href', aOuvir ? '#i-parar' : '#i-mic');
    b.setAttribute('aria-pressed', String(!!aOuvir));
  }
  $('#metade-minha').classList.toggle('ativa', ouvindo === 'minha');
  // textos de estado (o lado da outra pessoa só mostra o que se entende sem ler português)
  if (prefs.modo === 'premium' && live.ligado) {
    const t = !live.pronto ? 'A ligar a voz natural…' : liveAFalar() ? 'A dizer a tradução' : 'A ouvir. Fale à vontade, os dois.';
    estadoLado('minha', t, true); estadoLado('outra', live.pronto && !liveAFalar() ? '• • •' : '');
    return;
  }
  const m = ouvindo === 'minha' ? 'A ouvir… fale à vontade' : traduzindo === 'minha' ? 'A traduzir…' : aFalarTTS && falaPara === 'outra' ? 'A dizer a tradução à outra pessoa' : aFalarTTS && falaPara === 'minha' ? 'A dizer a tradução' : ouvindo === 'outra' ? 'A ouvir a outra pessoa…' : conversaAtiva && proximoLado === 'minha' ? 'A sua vez: toque e fale' : '';
  estadoLado('minha', m, ouvindo === 'minha');
  estadoLado('outra', ouvindo === 'outra' ? '• • •' : traduzindo === 'outra' ? '…' : '');
}

// ------------------------------------------------------------------ MODO POUPANÇA: reconhecimento de voz do telemóvel
const Reconhecer = window.SpeechRecognition || window.webkitSpeechRecognition;
let rec = null, finais = [], interino = '', silencioTimer = 0, recInicio = 0, falaPara = null, proximoLado = null, semVozSeguidas = 0;
function juntarFinais(lista) {
  // O Chrome do Android em modo contínuo repete o texto anterior em cada resultado final: fica só a versão mais comprida.
  return lista.reduce((acc, f) => {
    f = f.trim(); if (!f) return acc; if (!acc) return f;
    const a = acc.toLowerCase(), b = f.toLowerCase();
    if (b.startsWith(a)) return f;
    if (a.endsWith(b) || a.includes(b)) return acc;
    return acc + ' ' + f;
  }, '');
}
const textoReconhecido = () => juntarFinais([...finais, interino]);
function armarSilencio(lado) {
  clearTimeout(silencioTimer);
  const b = $(`.mic[data-lado="${lado}"]`);
  b.style.setProperty('--espera', prefs.espera + 'ms');
  b.classList.remove('esperar'); void b.offsetWidth; b.classList.add('esperar');
  silencioTimer = setTimeout(() => { if (ouvindo === lado && textoReconhecido()) acabarDeOuvir(lado); }, prefs.espera);
}
function ouvir(lado) {
  pararDeOuvir();
  calarTTS();
  if (!Reconhecer) return semReconhecimento(lado);
  if (lado === 'outra' && !outraEfetiva()) { pedirLinguaDele(() => ouvir('outra')); return; }
  if (lado === 'minha' && !outraEfetiva()) { pedirLinguaDele(() => ouvir('minha')); aviso('Peça à outra pessoa para tocar na língua dela.'); return; }
  const lang = lado === 'minha' ? prefs.minha : outraEfetiva();
  const r = new Reconhecer();
  rec = r; ouvindo = lado; finais = []; interino = ''; recInicio = Date.now(); conversaAtiva = true; aoVivo[lado] = '';
  r.lang = lang; r.continuous = true; r.interimResults = true; r.maxAlternatives = 1;
  r.onresult = (e) => {
    if (rec !== r) return;
    const f = []; let i2 = '';
    for (let i = 0; i < e.results.length; i++) { const t = e.results[i][0]?.transcript || ''; if (e.results[i].isFinal) f.push(t); else i2 += t; }
    finais = f; interino = i2;
    aoVivo[lado] = textoReconhecido(); desenharLado(lado); desenharLado(lado === 'minha' ? 'outra' : 'minha');
    armarSilencio(lado);
  };
  r.onerror = (e) => {
    if (rec !== r) return;
    const erro = e.error;
    if (erro === 'no-speech' || erro === 'aborted') return;
    rec = null; ouvindo = null; aoVivo[lado] = ''; atualizarMics(); desenharFalas();
    if (erro === 'not-allowed' || erro === 'service-not-allowed') aviso('O microfone está bloqueado. Toque no cadeado ao lado do endereço e permita o microfone.', 7000);
    else if (erro === 'network') aviso('O reconhecimento de voz precisa de internet. Pode escrever.', 6000);
    else if (erro === 'language-not-supported') { aviso(`Este telemóvel não percebe ${lingua(lang)?.pt || lang} por voz. Escreva, ou use a Voz natural.`, 7000); abrirEscrever(lado); }
    else aviso('Não consegui ouvir. Toque no microfone outra vez.');
  };
  r.onend = () => {
    if (rec !== r) return;
    if (textoReconhecido()) { acabarDeOuvir(lado); return; }
    // o telemóvel parou sozinho sem ouvir nada: volta a ouvir durante 12 s, depois descansa
    if (Date.now() - recInicio < 12000) { try { r.start(); return; } catch {} }
    rec = null; ouvindo = null; semVozSeguidas++;
    if (semVozSeguidas >= 2) conversaAtiva = false;
    proximoLado = lado; atualizarMics();
  };
  try { r.start(); vibrar(); } catch { rec = null; ouvindo = null; aviso('Não consegui ligar o microfone. Toque outra vez.'); }
  // o Safari não fecha sozinho: se em 12 s ninguém disser nada, descansa e o botão pede um toque
  setTimeout(() => { if (rec === r && !textoReconhecido()) { pararDeOuvir(); proximoLado = lado; atualizarMics(); desenharFalas(); } }, 12000);
  atualizarMics(); desenharFalas();
}
function pararDeOuvir() {
  clearTimeout(silencioTimer);
  const r = rec; rec = null;
  if (ouvindo) aoVivo[ouvindo] = '';
  ouvindo = null;
  try { r?.abort(); } catch {}
  $$('.mic').forEach((b) => b.classList.remove('esperar'));
}
function acabarDeOuvir(lado) {
  const texto = textoReconhecido();
  clearTimeout(silencioTimer);
  const r = rec; rec = null; ouvindo = null; aoVivo[lado] = '';
  try { r?.stop(); } catch {}
  vibrar(15); semVozSeguidas = 0;
  concluirFala(lado, texto);
}
function semReconhecimento(lado) {
  aviso('Este navegador não reconhece voz. Escreva a frase, ou use a Voz natural.', 7000);
  abrirEscrever(lado);
}

// tradução de uma frase (poupança e texto escrito)
let seqId = 0;
const novoId = () => Date.now().toString(36) + '-' + (++seqId).toString(36);
async function concluirFala(lado, texto, deEscrita = false) {
  texto = (texto || '').trim().slice(0, 1000);
  atualizarMics();
  if (!texto) { desenharFalas(); return; }
  const outra = outraEfetiva();
  const de = lado === 'minha' ? prefs.minha : outra || 'auto';
  let para = lado === 'minha' ? outra : prefs.minha;
  if (!para) para = 'en-GB';
  const h = { id: novoId(), t: Date.now(), quem: lado === 'minha' ? 'eu' : 'outro', original: texto, traducao: '', de, para, modo: 'poupanca', fav: false };
  historico.push(h); traduzindo = lado; desenharFalas(); atualizarMics();
  await traduzirEntrada(h, deEscrita && lado === 'outra' && prefs.outra === 'auto');
}
async function traduzirEntrada(h, detetar) {
  const lado = h.quem === 'eu' ? 'minha' : 'outra';
  traduzindo = lado; h.erro = false; atualizarMics();
  const r = await api('traduzir', { texto: h.original, de: detetar ? 'auto' : h.de, para: h.para });
  traduzindo = null;
  if (!r.ok || !r.traducao) {
    if (r.motivo === 'sem_conta') return mostrarEntrar('A sessão acabou. Entre outra vez.');
    h.erro = true; guardarHistorico(); desenharFalas(); atualizarMics();
    aviso(r.motivo === 'rede' ? 'Sem internet: não consegui traduzir.' : 'Não consegui traduzir. Toque na frase para tentar outra vez.');
    return;
  }
  h.traducao = String(r.traducao).trim();
  if (r.de_detectado) {
    const ld = lingua(r.de_detectado);
    if (ld) {
      h.de = ld.c;
      if (lado === 'outra' && prefs.outra === 'auto' && !mesmaLingua(ld.c, prefs.minha)) { prefs.detetada = ld.c; guardarPrefs(); desenharChips(); }
    }
  }
  guardarHistorico(); desenharFalas();
  // diz a tradução para quem a vai ouvir e, se a conversa está a decorrer, passa a vez
  const ouvinte = lado === 'minha' ? 'outra' : 'minha';
  falaPara = ouvinte; proximoLado = ouvinte;
  falar(h.traducao, h.para, () => {
    falaPara = null;
    if (prefs.modo === 'poupanca' && prefs.alternar && conversaAtiva && !ouvindo && Reconhecer && ecraAtual === 'conversa' && !document.hidden && !algumDialogo()) ouvir(ouvinte);
    else atualizarMics();
  });
}
const algumDialogo = () => $$('dialog').some((d) => d.open) || !$('#escolher-dele').hidden;

// escolher a língua da outra pessoa (aparece no lado dela, virada para ela)
let depoisDeEscolherDele = null;
function pedirLinguaDele(depois) {
  depoisDeEscolherDele = depois;
  const g = $('#escolher-dele-grelha'); g.textContent = '';
  const ordem = [...new Set([...prefs.recentes, ...PRINCIPAIS_DELE])].map(lingua).filter((l) => l && !mesmaLingua(l.c, prefs.minha)).slice(0, 10);
  for (const l of ordem) {
    const b = document.createElement('button'); b.type = 'button'; b.dataset.c = l.c;
    b.innerHTML = `<span></span><span></span>`; b.firstChild.textContent = l.f; b.lastChild.textContent = l.n; b.lastChild.lang = l.c;
    g.append(b);
  }
  $('#escolher-dele').hidden = false;
  if (!$('#metade-outra').classList.contains('rodada')) $('#metade-outra').classList.add('rodada');
}
$('#escolher-dele-grelha').addEventListener('click', (e) => {
  const b = e.target.closest('button[data-c]'); if (!b) return;
  escolherLingua('outra', b.dataset.c, true);
  $('#escolher-dele').hidden = true;
  const f = depoisDeEscolherDele; depoisDeEscolherDele = null; f?.();
});

// ------------------------------------------------------------------ MODO VOZ NATURAL: Gemini Live
const live = { ligado: false, pronto: false, ws: null, sessao: null, modelo: null, restante: null, ultimoPulso: 0, pulsoTimer: 0, relogio: 0, tentativas: 0, fimPedido: false, simulado: false };
let stream = null, ctxIn = null, ctxOut = null, noCap = null, wake = null;
let fila = new Float32Array(0), saida = [], nivel = 0, tFim = 0, fontes = [], turno = null;
const AC = window.AudioContext || window.webkitAudioContext;
const liveAFalar = () => !!ctxOut && ctxOut.currentTime < tFim + 0.45;
function nomeEn(c) { const l = lingua(c); return l ? l.en : 'English'; }
function instrucaoLive() {
  const minha = nomeEn(prefs.minha);
  const outra = outraEfetiva();
  const auto = prefs.outra === 'auto';
  const outraTxt = outra ? nomeEn(outra) + (auto ? ' (detected so far; it may change)' : '') : 'another language you will discover when they speak (assume English until you hear otherwise)';
  return `You are a live consecutive interpreter running on a phone. You are NOT an assistant and you never talk for yourself.
Two people share this phone, face to face. Person A speaks ${minha}. Person B speaks ${outraTxt}.
Wait until the speaker has completely finished, then:
- If they spoke ${minha}: say ONLY the faithful translation into person B's language${outra ? ' (' + nomeEn(outra) + ')' : ''}.
- If they spoke any other language: say ONLY the faithful translation into ${minha}.${auto ? " From then on, treat that language as person B's language." : ''}
Rules: never answer questions, never give opinions, never greet, never add explanations, never say "he said" or "she says". A question is translated as a question. Keep the speaker's first person, tone and meaning, in short natural spoken sentences. Keep names of people, shops, streets and dishes as they are (for example "Bora"). If you only hear noise, a cough or unclear sounds, stay completely silent.`;
}
function decodificar(b64) {
  const bin = atob(b64), n = Math.floor(bin.length / 2), f = new Float32Array(n);
  for (let i = 0; i < n; i++) { let v = bin.charCodeAt(2 * i) | (bin.charCodeAt(2 * i + 1) << 8); if (v >= 32768) v -= 65536; f[i] = v / 32768; }
  return f;
}
function tocarF32(f) {
  if (!ctxOut || !f.length) return;
  const buf = ctxOut.createBuffer(1, f.length, 24000); buf.copyToChannel(f, 0);
  const s = ctxOut.createBufferSource(); s.buffer = buf; s.connect(ctxOut.destination);
  const t = Math.max(ctxOut.currentTime + 0.04, tFim); s.start(t); tFim = t + buf.duration;
  fontes.push(s); s.onended = () => { fontes = fontes.filter((x) => x !== s); };
}
function calarLive() { fontes.forEach((s) => { try { s.stop(); } catch {} }); fontes = []; tFim = 0; }
function b64(i16) { const u = new Uint8Array(i16.buffer); let s = ''; for (let i = 0; i < u.length; i += 0x8000) s += String.fromCharCode.apply(null, u.subarray(i, i + 0x8000)); return btoa(s); }
function aoFrame(f) {
  if (!ctxIn) return; // depois de parar ainda chegam blocos do worklet que estavam na fila
  let q = 0; for (let i = 0; i < f.length; i++) q += f[i] * f[i];
  nivel = Math.max(nivel * 0.85, Math.min(1, Math.sqrt(q / f.length) * 6));
  const r = ctxIn.sampleRate / 16000;
  const tudo = new Float32Array(fila.length + f.length); tudo.set(fila); tudo.set(f, fila.length);
  let i = 0;
  while ((i + 1) * r <= tudo.length) { const a = Math.floor(i * r), b = Math.floor((i + 1) * r); let s = 0; for (let k = a; k < b; k++) s += tudo[k]; saida.push(s / Math.max(1, b - a)); i++; }
  fila = tudo.slice(Math.floor(i * r));
  while (saida.length >= 1600) {
    const bloco = saida.splice(0, 1600);
    if (!live.pronto || liveAFalar() || live.ws?.readyState !== 1 || live.fimPedido) continue; // não ouve enquanto a tradução toca
    const i16 = new Int16Array(bloco.length);
    for (let k = 0; k < bloco.length; k++) i16[k] = Math.max(-1, Math.min(1, bloco[k])) * 0x7fff;
    live.ws.send(JSON.stringify({ realtimeInput: { audio: { data: b64(i16), mimeType: 'audio/pcm;rate=16000' } } }));
  }
}
let falaAnterior = null;
function animaLive() {
  if (!live.ligado) { $$('.mic').forEach((b) => b.style.setProperty('--n', 0)); return; }
  const fala = liveAFalar();
  if (fala !== falaAnterior) { falaAnterior = fala; atualizarMics(); }
  $$('.mic').forEach((b) => b.style.setProperty('--n', fala ? 0 : nivel.toFixed(3)));
  requestAnimationFrame(animaLive);
}
// português? (para saber de que lado veio a frase)
function ehMinha(texto, code) {
  if (code) return mesmaLingua(code, prefs.minha);
  if (!mesmaLingua(prefs.minha, 'pt')) return false;
  const s = ' ' + texto.toLowerCase().replace(/[.,!?;:]/g, ' ') + ' ';
  if (/[ãõç]/.test(s)) return true;
  const w = [' você ', ' não ', ' é ', ' está ', ' isso ', ' obrigad', ' sim ', ' com ', ' uma ', ' eu ', ' tem ', ' fica ', ' onde ', ' quanto ', ' muito ', ' aqui ', ' agora ', ' também ', ' olá ', ' bom dia '];
  return w.filter((x) => s.includes(x)).length >= 2;
}
function turnoNovo() { turno = { orig: '', trad: '', codIn: '', codOut: '', h: null }; return turno; }
function turnoDesenhar(t) {
  const eu = t.orig ? ehMinha(t.orig, t.codIn) : t.trad ? !ehMinha(t.trad, t.codOut) : true;
  if (!t.h) { t.h = { id: novoId(), t: Date.now(), quem: 'eu', original: '', traducao: '', de: '', para: '', modo: 'premium', fav: false }; historico.push(t.h); }
  const outra = outraEfetiva() || 'en-GB';
  Object.assign(t.h, { quem: eu ? 'eu' : 'outro', original: t.orig.trim(), traducao: t.trad.trim(), de: eu ? prefs.minha : (lingua(t.codIn)?.c || outra), para: eu ? (lingua(t.codOut)?.c || outra) : prefs.minha });
  desenharFalas();
}
function turnoFechar() {
  const t = turno; turno = null;
  if (!t) return;
  if (!t.trad && !t.orig) { if (t.h) historico = historico.filter((x) => x !== t.h); desenharFalas(); return; }
  turnoDesenhar(t);
  if (t.h.quem === 'outro' && prefs.outra === 'auto' && t.h.de && !mesmaLingua(t.h.de, prefs.minha)) { prefs.detetada = t.h.de; guardarPrefs(); desenharChips(); }
  guardarHistorico();
}
function aoMensagemLive(m) {
  if (m.setupComplete) { live.pronto = true; live.tentativas = 0; atualizarMics(); return; }
  if (m.sessionResumptionUpdate?.resumable && m.sessionResumptionUpdate.newHandle) live.handle = m.sessionResumptionUpdate.newHandle;
  const sc = m.serverContent; if (!sc) return;
  if (sc.interrupted) calarLive();
  if (sc.inputTranscription?.text) { const t = turno || turnoNovo(); t.orig += sc.inputTranscription.text; if (sc.inputTranscription.languageCode) t.codIn = sc.inputTranscription.languageCode; turnoDesenhar(t); }
  for (const p of sc.modelTurn?.parts ?? []) if (p.inlineData?.data && /audio/.test(p.inlineData.mimeType || '')) { const f = decodificar(p.inlineData.data); turno || turnoNovo(); tocarF32(f); }
  if (sc.outputTranscription?.text) { const t = turno || turnoNovo(); t.trad += sc.outputTranscription.text; if (sc.outputTranscription.languageCode) t.codOut = sc.outputTranscription.languageCode; turnoDesenhar(t); }
  if (sc.turnComplete) { turnoFechar(); if (live.fimPedido) verFimPremium(); }
}
async function comecarPremium() {
  if (!premiumLigadoNoServidor()) { voltarPoupanca('A voz natural está desligada hoje. Continuo em Poupança.'); return; }
  pararDeOuvir(); calarTTS();
  live.ligado = true; live.pronto = false; live.fimPedido = false; live.tentativas = 0; live.handle = null; conversaAtiva = true;
  atualizarMics();
  if (!AC && !SIMULAR) { live.ligado = false; return voltarPoupanca('Este navegador não consegue tocar a voz natural. Continuo em Poupança.'); }
  if (AC) { ctxOut = ctxOut || new AC(); try { await ctxOut.resume(); } catch {} }
  if (!SIMULAR) {
    try {
      try { if (navigator.audioSession) navigator.audioSession.type = 'play-and-record'; } catch {}
      stream = await navigator.mediaDevices.getUserMedia({ audio: { echoCancellation: true, noiseSuppression: true, autoGainControl: true, channelCount: 1 } });
      ctxIn = new AC();
      await ctxIn.audioWorklet.addModule(URL.createObjectURL(new Blob([WORKLET], { type: 'application/javascript' })));
      const src = ctxIn.createMediaStreamSource(stream);
      noCap = new AudioWorkletNode(ctxIn, 'cap');
      const mudo = ctxIn.createGain(); mudo.gain.value = 0;
      src.connect(noCap); noCap.connect(mudo); mudo.connect(ctxIn.destination);
      noCap.port.onmessage = (e) => aoFrame(e.data);
    } catch {
      pararPremium(); aviso('O microfone está bloqueado. Toque no cadeado ao lado do endereço e permita o microfone.', 7000); return;
    }
  }
  try { wake = await navigator.wakeLock?.request('screen'); } catch {}
  requestAnimationFrame(animaLive);
  ligarLive();
}
async function ligarLive() {
  if (!live.ligado) return;
  const r = await api('token', { ferramenta: 'tradutor_premium' });
  if (!live.ligado) return;
  if (!r.ok) {
    if (r.motivo === 'limite_dia') { pararPremium(); await atualizarEstado(); return mostrarSaidas(); }
    if (r.motivo === 'sem_conta') return mostrarEntrar('A sessão acabou. Entre outra vez.');
    const msg = { limite_total: 'O Bora chegou ao limite de voz natural de hoje. Volte amanhã.', limite_sessoes: 'Há muitas ligações abertas na sua conta.', desligado: 'A voz natural está desligada agora.', bloqueado: 'Esta conta está bloqueada.', rede: 'Sem internet para a voz natural.' }[r.motivo] || 'A voz natural falhou.';
    return voltarPoupanca(msg + ' Passei para o modo Poupança.');
  }
  live.sessao = r.sessao; live.modelo = r.modelo; live.restante = r.restante_segundos; live.ultimoPulso = Date.now();
  if (estadoConta?.tradutor_premium) Object.assign(estadoConta.tradutor_premium, { segundos_hoje: r.segundos_hoje, limite_segundos: r.limite_segundos });
  clearInterval(live.pulsoTimer); live.pulsoTimer = setInterval(pulso, 30000);
  clearInterval(live.relogio); live.relogio = setInterval(() => { if (live.restante != null && live.pronto) { live.restante = Math.max(0, live.restante - 1); desenharModo(); if (live.restante <= 0 && !live.fimPedido) pulso(); } }, 1000);
  desenharModo();
  if (SIMULAR) { live.simulado = true; setTimeout(() => aoMensagemLive({ setupComplete: {} }), 150); return; }
  const sock = new WebSocket(WSURL + '?access_token=' + encodeURIComponent(r.token));
  live.ws = sock;
  sock.onopen = () => sock.send(JSON.stringify({ setup: {
    model: r.modelo,
    generationConfig: { responseModalities: ['AUDIO'] },
    systemInstruction: { parts: [{ text: instrucaoLive() }] },
    inputAudioTranscription: {}, outputAudioTranscription: {},
    realtimeInputConfig: { automaticActivityDetection: { silenceDurationMs: prefs.espera >= 2000 ? 1400 : 800, prefixPaddingMs: 200 } },
    contextWindowCompression: { slidingWindow: {} },
    sessionResumption: live.handle ? { handle: live.handle } : {},
  } }));
  sock.onmessage = async (e) => { let m; try { m = JSON.parse(typeof e.data === 'string' ? e.data : await e.data.text()); } catch { return; } if (live.ws === sock) aoMensagemLive(m); };
  sock.onclose = (e) => {
    if (live.ws !== sock) return;
    live.pronto = false; live.ws = null; atualizarMics();
    if (!live.ligado || live.fimPedido) return;
    if (e.code === 1008 || e.code === 1007) live.handle = null;
    live.tentativas++;
    // cada ligação nova conta pelo menos 60 s: religa poucas vezes e depois passa à Poupança
    if (live.tentativas > 2) return voltarPoupanca('A voz natural falhou. Passei para o modo Poupança.');
    setTimeout(ligarLive, 800 * live.tentativas);
  };
}
async function pulso() {
  if (!live.ligado || !live.sessao) return;
  const agora = Date.now(), segundos = Math.round((agora - live.ultimoPulso) / 1000);
  live.ultimoPulso = agora;
  const r = await api('pulso', { sessao: live.sessao, segundos });
  if (!r.ok) { if (r.motivo === 'sem_conta') mostrarEntrar('A sessão acabou. Entre outra vez.'); return; }
  live.restante = r.restante_segundos;
  if (estadoConta?.tradutor_premium) Object.assign(estadoConta.tradutor_premium, { segundos_hoje: r.segundos_hoje, limite_segundos: r.limite_segundos });
  desenharModo();
  if (r.desligado) return voltarPoupanca('A voz natural foi desligada. Passei para o modo Poupança.');
  if (r.restante_segundos <= 0) pedirFimPremium();
}
// acabaram os minutos: nunca cortar a meio de uma frase
function pedirFimPremium() {
  if (live.fimPedido) return;
  live.fimPedido = true;
  verFimPremium();
  setTimeout(() => { if (live.ligado && live.fimPedido) fimPremium(); }, 25000);
}
function verFimPremium() {
  if (!live.ligado) return;
  if (turno && (turno.orig || turno.trad)) return; // ainda há frase a decorrer: espera o turnComplete
  if (liveAFalar()) { setTimeout(verFimPremium, 300); return; }
  fimPremium();
}
async function fimPremium() {
  pararPremium();
  await atualizarEstado();
  mostrarSaidas();
}
function pararPremium() {
  live.ligado = false; live.pronto = false; live.fimPedido = false; live.simulado = false;
  clearInterval(live.pulsoTimer); clearInterval(live.relogio);
  if (live.sessao && live.ultimoPulso) { const s = Math.round((Date.now() - live.ultimoPulso) / 1000); if (s > 0) api('pulso', { sessao: live.sessao, segundos: s }); }
  live.sessao = null; live.restante = null;
  const s = live.ws; live.ws = null; try { s?.close(); } catch {}
  stream?.getTracks().forEach((t) => t.stop()); stream = null;
  try { ctxIn?.close(); } catch {} ctxIn = null; noCap = null;
  fila = new Float32Array(0); saida = []; calarLive();
  if (turno) turnoFechar();
  try { wake?.release(); } catch {} wake = null;
  conversaAtiva = false;
  atualizarMics(); desenharModo();
}
function voltarPoupanca(msg) {
  if (live.ligado) pararPremium();
  prefs.modo = 'poupanca'; guardarPrefs(); desenharModo(); atualizarMics();
  if (msg) aviso(msg, 6000);
}

// ------------------------------------------------------------------ AS 3 SAÍDAS
let pagamento = null;
function mostrarSaidas() {
  const e = estadoConta || {};
  const lista = $('#saidas-lista'); lista.textContent = '';
  const ditos = ['Acabaram os minutos de voz natural de hoje. O modo Poupança continua grátis e sem limite.'];
  const cartao = (icone, titulo, texto) => {
    const d = document.createElement('div'); d.className = 'saida';
    d.innerHTML = `<div class="saida-cab"><span class="saida-icone"><svg><use href="#${icone}"/></svg></span><div><h3></h3><p></p></div></div><div class="saida-botoes"></div>`;
    d.querySelector('h3').textContent = titulo; d.querySelector('p').textContent = texto;
    lista.append(d); return d;
  };
  const botao = (d, txt, fn) => { const b = document.createElement('button'); b.type = 'button'; b.textContent = txt; b.onclick = () => fn(b); d.querySelector('.saida-botoes').append(b); return b; };
  // a) indicar um amigo
  if (e.convite?.ligado && e.convite.link) {
    const d = cartao('i-presente', 'Indicar um amigo', `Quando o seu amigo entrar pelo seu convite e fizer a primeira aula ou tradução, ganham os dois mais ${e.convite.minutos || 20} minutos hoje.`);
    d.dataset.saida = 'a';
    botao(d, 'Enviar o convite', () => partilhar({ title: 'Tradutor Bora', text: 'Experimenta o Tradutor Bora: falas com qualquer pessoa, cada um na sua língua.', url: e.convite.link }, 'Convite copiado. Cole-o numa mensagem.'));
    ditos.push('Pode indicar um amigo: ganham os dois mais minutos.');
  }
  // b) usar tokens
  if (e.pagar_tokens?.ligado) {
    const usaveis = e.tokens?.usaveis ?? Math.floor((e.tokens?.saldo || 0) / 2), /* só para mostrar: quem decide é o servidor */ porMin = e.pagar_tokens.tokens_por_minuto || 5;
    const d = cartao('i-moeda', 'Usar os meus tokens', `Tem ${usaveis} tokens para usar agora (metade do seu saldo).`);
    d.dataset.saida = 'b';
    for (const min of e.pagar_tokens.opcoes || [10, 30]) {
      botao(d, `+${min} minutos — ${min * porMin} tokens`, async (b) => {
        b.disabled = true;
        const r = await api('pagar_tokens', { ferramenta: 'tradutor_premium', minutos: min });
        b.disabled = false;
        if (r.ok) { if (r.estado) estadoConta = r.estado; else await atualizarEstado(); fechar($('#dlg-saidas')); prefs.modo = 'premium'; guardarPrefs(); desenharModo(); aviso(`Mais ${r.minutos || min} minutos de voz natural. Toque no microfone.`, 5000); falar(`Pronto. Tem mais ${r.minutos || min} minutos.`, 'pt-PT'); return; }
        const msg = { saldo: 'Não tem tokens suficientes.', metade: 'Só pode usar metade dos seus tokens de cada vez.', desligado: 'Esta opção está desligada agora.' }[r.motivo] || 'Não consegui usar os tokens. Tente outra vez.';
        mensagemSaida(d, msg);
        if (r.motivo === 'desligado') d.remove();
      });
    }
    ditos.push('Pode usar os seus tokens.');
  }
  // c) comprar 1 hora por MB WAY
  if (e.pacote?.ligado) {
    const preco = ((e.pacote.preco_cents || 199) / 100).toFixed(2).replace('.', ',');
    const horas = (e.pacote.minutos || 60) === 60 ? '1 hora' : `${e.pacote.minutos} minutos`;
    const d = cartao('i-telemovel', `Comprar ${horas} — ${preco} €`, 'Paga com MB WAY. Os minutos ficam para hoje.');
    d.dataset.saida = 'c';
    botao(d, 'Pagar com MB WAY', (b) => {
      b.remove();
      const t = document.createElement('div'); t.className = 'telefone';
      t.innerHTML = '<span>+351</span><input inputmode="numeric" pattern="[0-9]*" maxlength="9" placeholder="912 345 678" aria-label="Número MB WAY" autocomplete="tel-national">';
      d.insertBefore(t, d.querySelector('.saida-botoes'));
      const inp = t.querySelector('input'); inp.focus();
      falar('Escreva o seu número MB WAY.', 'pt-PT');
      botao(d, 'Pedir o pagamento', async (b2) => {
        const num = inp.value.replace(/\D/g, '');
        if (!/^9\d{8}$/.test(num)) { mensagemSaida(d, 'Escreva os 9 números do telemóvel, começando por 9.'); return; }
        b2.disabled = true;
        const r = await api('pacote_mbway', { ferramenta: 'tradutor_premium', telefone: '+351' + num });
        if (!r.ok) { b2.disabled = false; mensagemSaida(d, 'Não consegui pedir o pagamento. Confirme o número.'); return; }
        const m = 'Abra a app MB WAY e aceite o pagamento.';
        mensagemSaida(d, m); falar(m, 'pt-PT');
        confirmarPacote(r.payment_intent_id, d, b2);
      });
    });
    ditos.push(`Ou pode comprar ${horas} por ${preco.replace(',', ' euros e ')} cêntimos.`);
  }
  abrir($('#dlg-saidas'));
  const texto = ditos.join(' ');
  $('#saidas-ouvir').onclick = () => falar(texto, 'pt-PT');
  falar(texto, 'pt-PT');
}
function mensagemSaida(d, txt) { let p = d.querySelector('.saida-msg'); if (!p) { p = document.createElement('p'); p.className = 'saida-msg'; p.setAttribute('role', 'status'); d.insertBefore(p, d.querySelector('.saida-botoes')); } p.textContent = txt; }
async function confirmarPacote(pi, d, b) {
  const meu = pagamento = { pi, inicio: Date.now() };
  while (pagamento === meu && Date.now() - meu.inicio < 180000) {
    await espera(SIMULAR ? 400 : 3000);
    if (pagamento !== meu) return;
    const r = await api('pacote_confirmar', { payment_intent_id: pi });
    if (r.ok) {
      pagamento = null; await atualizarEstado();
      fechar($('#dlg-saidas')); prefs.modo = 'premium'; guardarPrefs(); desenharModo();
      aviso(`Pagamento aceite: mais ${r.minutos || 60} minutos de voz natural.`, 6000); falar('Pagamento aceite. Já pode usar a voz natural.', 'pt-PT');
      return;
    }
    if (r.motivo === 'falhou') { pagamento = null; b.disabled = false; mensagemSaida(d, 'O pagamento não foi aceite. Pode tentar outra vez.'); return; }
  }
  if (pagamento === meu) { pagamento = null; b.disabled = false; mensagemSaida(d, 'O MB WAY não respondeu a tempo. Pode tentar outra vez.'); }
}
$('#saidas-continuar').addEventListener('click', () => { pagamento = null; calarTTS(); fechar($('#dlg-saidas')); voltarPoupanca('Modo Poupança: grátis e sem limite.'); });
$('#dlg-saidas').addEventListener('close', () => { pagamento = null; });

// ------------------------------------------------------------------ copiar e partilhar
async function copiar(txt, msg = 'Copiado.') {
  try { await navigator.clipboard.writeText(txt); aviso(msg, 2200); return true; }
  catch {
    const t = document.createElement('textarea'); t.value = txt; t.style.position = 'fixed'; t.style.opacity = '0'; document.body.append(t); t.select();
    let ok = false; try { ok = document.execCommand('copy'); } catch {} t.remove();
    aviso(ok ? msg : 'Não consegui copiar.', 2200); return ok;
  }
}
async function partilhar(dados, msgCopia) {
  if (navigator.share) { try { await navigator.share(dados); return; } catch (e) { if (e?.name === 'AbortError') return; } }
  copiar([dados.text, dados.url].filter(Boolean).join('\n'), msgCopia || 'Copiado. Cole onde quiser.');
}

// ------------------------------------------------------------------ ecrã inteiro (letra enorme)
let grandeId = null, grandeLado = 'outra';
function abrirGrande(id, lado) {
  const h = historico.find((x) => x.id === id); if (!h) return;
  if (h.erro) { traduzirEntrada(h, false); return; }
  grandeId = id; grandeLado = lado;
  const t = textoPara(h, lado);
  // mostra sempre a tradução (o que se quer mostrar a quem não percebe)
  const mostrar = t.dele ? t : textoPara(h, lado === 'minha' ? 'outra' : 'minha');
  const l = lingua(mostrar.lang);
  $('#grande-lingua').textContent = l ? `${l.f} ${l.n}` : '';
  const gt = $('#grande-texto'); gt.textContent = mostrar.txt || '…'; gt.lang = mostrar.lang || ''; gt.dir = RTL.test(mostrar.lang || '') ? 'rtl' : 'ltr';
  $('#grande-orig').textContent = (mostrar === t ? textoPara(h, lado === 'minha' ? 'outra' : 'minha') : t).txt || '';
  $('#grande-corpo').classList.toggle('rodado', lado === 'outra' && $('#metade-outra').classList.contains('rodada'));
  desenharBotaoFavGrande(h.fav);
  abrir($('#dlg-grande'));
}
function desenharBotaoFavGrande(fav) { const b = $('[data-g="fav"]'); b.classList.toggle('fav-on', !!fav); b.querySelector('use').setAttribute('href', fav ? '#i-estrela-cheia' : '#i-estrela'); b.querySelector('span').textContent = fav ? 'Guardada' : 'Guardar'; }
$('#dlg-grande').addEventListener('click', (e) => {
  const b = e.target.closest('[data-g]'); if (!b) return;
  const h = historico.find((x) => x.id === grandeId);
  const txt = $('#grande-texto').textContent, lang = $('#grande-texto').lang || 'pt-PT';
  switch (b.dataset.g) {
    case 'ouvir': falar(txt, lang); break;
    case 'fav': if (h) desenharBotaoFavGrande(marcarFav(h.id)); break;
    case 'copiar': copiar(txt); break;
    case 'partilhar': partilhar({ text: txt }); break;
    case 'rodar': $('#grande-corpo').classList.toggle('rodado'); break;
    case 'fechar': calarTTS(); fechar($('#dlg-grande')); break;
  }
});
['minha', 'outra'].forEach((lado) => $('#falas-' + lado).addEventListener('click', (e) => { const f = e.target.closest('.fala[data-id]'); if (f) abrirGrande(f.dataset.id, lado); }));

// ------------------------------------------------------------------ histórico
let filtroHist = 'tudo', apagarArmado = 0;
function desenharHistorico() {
  const ol = $('#hist-lista'); ol.textContent = '';
  const itens = historico.filter((h) => (filtroHist === 'fav' ? h.fav : true) && (h.traducao || h.original)).slice().reverse();
  $$('.separadores [data-filtro]').forEach((b) => b.setAttribute('aria-selected', String(b.dataset.filtro === filtroHist)));
  if (!itens.length) { const li = document.createElement('li'); li.className = 'hist-vazio'; li.textContent = filtroHist === 'fav' ? 'Ainda não tem frases favoritas. Toque na estrela de uma frase para a guardar.' : 'Ainda não há conversas.'; ol.append(li); }
  for (const h of itens) {
    const li = document.createElement('li'); li.className = 'hist-item'; li.dataset.id = h.id;
    const ld = lingua(h.de), lp = lingua(h.para);
    li.innerHTML = '<p class="h-trad"></p><p class="h-orig"></p><p class="h-meta"></p><div class="hist-acoes">' +
      `<button class="botao-icone ${h.fav ? 'fav-on' : ''}" type="button" data-h="fav" aria-label="${h.fav ? 'Tirar das favoritas' : 'Guardar nas favoritas'}"><svg><use href="#${h.fav ? 'i-estrela-cheia' : 'i-estrela'}"/></svg></button>` +
      '<button class="botao-icone" type="button" data-h="ouvir" aria-label="Ouvir outra vez"><svg><use href="#i-ouvir"/></svg></button>' +
      '<button class="botao-icone" type="button" data-h="copiar" aria-label="Copiar"><svg><use href="#i-copiar"/></svg></button>' +
      '<button class="botao-icone" type="button" data-h="partilhar" aria-label="Partilhar"><svg><use href="#i-partilhar"/></svg></button></div>';
    li.querySelector('.h-trad').textContent = h.traducao || '(sem tradução)';
    li.querySelector('.h-orig').textContent = h.original;
    li.querySelector('.h-meta').textContent = `${ld?.f || ''} ${ld?.pt || ''} → ${lp?.f || ''} ${lp?.pt || ''} · ${new Date(h.t).toLocaleString('pt-PT', { day: '2-digit', month: '2-digit', hour: '2-digit', minute: '2-digit' })}`;
    ol.append(li);
  }
  const b = $('#hist-apagar'); b.classList.remove('confirmar'); b.querySelector('span').textContent = 'Apagar histórico'; apagarArmado = 0;
  b.hidden = !historico.some((h) => !h.fav);
}
$('#hist-lista').addEventListener('click', (e) => {
  const li = e.target.closest('.hist-item'); if (!li) return;
  const h = historico.find((x) => x.id === li.dataset.id); if (!h) return;
  const b = e.target.closest('[data-h]');
  if (!b) { if (e.target.closest('.h-trad')) { fechar($('#dlg-historico')); abrirGrande(h.id, h.quem === 'eu' ? 'outra' : 'minha'); } return; }
  if (b.dataset.h === 'fav') marcarFav(h.id);
  else if (b.dataset.h === 'ouvir') falar(h.traducao, h.para);
  else if (b.dataset.h === 'copiar') copiar(h.traducao);
  else if (b.dataset.h === 'partilhar') partilhar({ text: `${h.original}\n${h.traducao}` });
});
$$('.separadores [data-filtro]').forEach((b) => b.addEventListener('click', () => { filtroHist = b.dataset.filtro; desenharHistorico(); }));
$('#hist-apagar').addEventListener('click', () => {
  const b = $('#hist-apagar');
  if (!apagarArmado) { apagarArmado = setTimeout(() => { apagarArmado = 0; b.classList.remove('confirmar'); b.querySelector('span').textContent = 'Apagar histórico'; }, 4000); b.classList.add('confirmar'); b.querySelector('span').textContent = 'Toque outra vez para apagar (as favoritas ficam)'; return; }
  clearTimeout(apagarArmado); apagarArmado = 0;
  historico = historico.filter((h) => h.fav); guardarHistorico();
  desenharHistorico(); desenharFalas(); aviso('Histórico apagado. As favoritas ficaram.', 3000);
});
function abrirHistorico() { filtroHist = 'tudo'; desenharHistorico(); abrir($('#dlg-historico')); }

// ------------------------------------------------------------------ escolher línguas
let linguasLado = 'outra';
function abrirLinguas(lado) {
  linguasLado = lado;
  $('#linguas-titulo').textContent = lado === 'minha' ? 'A minha língua' : 'A língua da outra pessoa';
  $('#linguas-auto').hidden = lado === 'minha';
  $('#linguas-auto').setAttribute('aria-pressed', String(lado === 'outra' && prefs.outra === 'auto'));
  $('#linguas-procurar').value = '';
  desenharListaLinguas('');
  abrir($('#dlg-linguas'));
}
function desenharListaLinguas(q) {
  const caixa = $('#linguas-lista'); caixa.textContent = '';
  const atual = linguasLado === 'minha' ? prefs.minha : prefs.outra;
  const norm = (s) => s.toLowerCase().normalize('NFD').replace(/[̀-ͯ]/g, '');
  const nq = norm(q.trim());
  const filtra = (l) => !nq || norm(l.n).includes(nq) || norm(l.pt).includes(nq) || norm(l.en).includes(nq) || l.c.toLowerCase().startsWith(nq);
  const grupo = (titulo, lista) => {
    if (!lista.length) return;
    const h = document.createElement('p'); h.className = 'linguas-grupo'; h.textContent = titulo; caixa.append(h);
    for (const l of lista) {
      const b = document.createElement('button'); b.type = 'button'; b.className = 'lingua-op'; b.dataset.c = l.c;
      if (l.c === atual) b.setAttribute('aria-current', 'true');
      b.innerHTML = '<span class="bandeira"></span><span><b></b><small></small></span>' + (l.c === atual ? '<span class="visto"><svg><use href="#i-check"/></svg></span>' : '');
      b.querySelector('.bandeira').textContent = l.f; b.querySelector('b').textContent = l.n; b.querySelector('b').lang = l.c; b.querySelector('small').textContent = l.pt;
      caixa.append(b);
    }
  };
  const recentes = nq ? [] : prefs.recentes.map(lingua).filter(Boolean);
  grupo('Recentes', recentes);
  grupo(nq ? 'Resultados' : 'Todas', L.filter(filtra).filter((l) => !recentes.includes(l)));
  if (nq && !caixa.children.length) { const p = document.createElement('p'); p.className = 'hist-vazio'; p.textContent = 'Não encontrei essa língua.'; caixa.append(p); }
}
$('#linguas-procurar').addEventListener('input', (e) => desenharListaLinguas(e.target.value));
$('#linguas-lista').addEventListener('click', (e) => { const b = e.target.closest('.lingua-op'); if (!b) return; escolherLingua(linguasLado, b.dataset.c); fechar($('#dlg-linguas')); });
$('#linguas-auto').addEventListener('click', () => { prefs.outra = 'auto'; prefs.detetada = null; guardarPrefs(); linguasMudaram(); fechar($('#dlg-linguas')); aviso('Vou descobrir a língua da outra pessoa quando ela falar ou escrever.'); });
function escolherLingua(lado, c, deteccao = false) {
  if (lado === 'minha') prefs.minha = c;
  else if (deteccao && prefs.outra === 'auto') prefs.detetada = c;
  else { prefs.outra = c; prefs.detetada = null; }
  if (lado === 'outra') prefs.recentes = [c, ...prefs.recentes.filter((x) => x !== c)].slice(0, 5);
  guardarPrefs(); guardarProgresso(); linguasMudaram();
}
function linguasMudaram() {
  desenharChips(); desenharFalas();
  if (live.ligado && live.ws) { live.handle = null; const s = live.ws; live.ws = null; live.pronto = false; try { s.close(); } catch {} live.tentativas = 0; ligarLive(); }
}
function trocarLinguas() {
  const outra = outraEfetiva();
  if (!outra) { aviso('Primeiro escolha a língua da outra pessoa.'); abrirLinguas('outra'); return; }
  const minha = prefs.minha;
  prefs.minha = outra; prefs.outra = minha; prefs.detetada = null;
  guardarPrefs(); linguasMudaram(); vibrar(15);
  aviso(`Agora: ${lingua(prefs.minha)?.n} em baixo, ${lingua(prefs.outra)?.n} em cima.`, 2600);
}

// ------------------------------------------------------------------ escrever
function abrirEscrever(lado) {
  const f = $(`.escrever[data-lado="${lado}"]`);
  f.hidden = !f.hidden;
  if (!f.hidden) { const i = f.querySelector('input'); const l = lingua(lado === 'minha' ? prefs.minha : outraEfetiva()); if (lado === 'outra') i.placeholder = l?.c?.startsWith('en') || !l ? 'Type here' : '✎'; i.focus(); }
}
$$('.escrever').forEach((f) => f.addEventListener('submit', (e) => {
  e.preventDefault();
  const lado = f.dataset.lado, inp = f.querySelector('input'), t = inp.value.trim();
  if (!t) return;
  inp.value = '';
  pararDeOuvir();
  if (prefs.modo === 'premium' && live.ligado && live.pronto && live.ws?.readyState === 1) {
    if (turno) turnoFechar();
    const n = turnoNovo(); n.orig = t; turnoDesenhar(n);
    live.ws.send(JSON.stringify({ realtimeInput: { text: t } }));
    return;
  }
  conversaAtiva = false;
  concluirFala(lado, t, true);
}));

// ------------------------------------------------------------------ menu e definições
function desenharMenu() {
  $$('[data-vel]').forEach((b) => b.setAttribute('aria-checked', String(Number(b.dataset.vel) === prefs.vel)));
  $$('[data-espera]').forEach((b) => b.setAttribute('aria-checked', String(Number(b.dataset.espera) === prefs.espera)));
  $$('[data-alternar]').forEach((b) => b.setAttribute('aria-checked', String((b.dataset.alternar === '1') === prefs.alternar)));
}
$('#dlg-menu').addEventListener('click', async (e) => {
  const b = e.target.closest('button'); if (!b) return;
  if (b.dataset.vel) { prefs.vel = Number(b.dataset.vel); guardarPrefs(); desenharMenu(); falar(prefs.vel < 1 ? 'Vou falar mais devagar.' : 'Vou falar normal.', 'pt-PT'); }
  else if (b.dataset.espera) { prefs.espera = Number(b.dataset.espera); guardarPrefs(); desenharMenu(); }
  else if (b.dataset.alternar) { prefs.alternar = b.dataset.alternar === '1'; guardarPrefs(); desenharMenu(); }
  else if (b.dataset.acao === 'historico') { fechar($('#dlg-menu')); abrirHistorico(); }
  else if (b.dataset.acao === 'como') { falar(TXT_COMO, 'pt-PT'); }
  else if (b.dataset.acao === 'sair') { fechar($('#dlg-menu')); pararTudo(); await api('sair'); estadoConta = null; mostrarEntrar('Saiu da conta.'); }
});
const TXT_COMO = 'Em baixo é o seu lado, em cima é o lado da outra pessoa, virado para ela. Toque no microfone e fale. Quando parar de falar, eu digo a tradução em voz alta e passo a vez à outra pessoa. No modo Poupança é grátis. Na Voz natural, os dois podem falar à vontade, sem tocar, e a voz é mais bonita, mas os minutos são contados. Toque numa frase para a ver em letra grande.';

// ------------------------------------------------------------------ cliques da conversa
$('#ecra-conversa').addEventListener('click', (e) => {
  const b = e.target.closest('[data-acao]'); if (!b) return;
  const lado = b.dataset.lado;
  switch (b.dataset.acao) {
    case 'mic': return tocarMic(lado);
    case 'lingua': return abrirLinguas(lado);
    case 'escrever': return abrirEscrever(lado);
    case 'rodar': $('#metade-outra').classList.toggle('rodada'); return;
    case 'trocar': return trocarLinguas();
    case 'menu': desenharMenu(); return abrir($('#dlg-menu'));
    case 'historico': return abrirHistorico();
    case 'dele-mais': $('#escolher-dele').hidden = true; depoisDeEscolherDele = null; return abrirLinguas('outra');
  }
});
$$('.modo-op').forEach((b) => b.addEventListener('click', () => escolherModo(b.dataset.modo)));
function escolherModo(m) {
  if (m === prefs.modo) return;
  if (m === 'premium') {
    if (!premiumLigadoNoServidor()) { const t = 'A voz natural está desligada hoje. O modo Poupança continua grátis.'; aviso(t); falar(t, 'pt-PT'); return; }
    pararDeOuvir(); calarTTS(); conversaAtiva = false;
    prefs.modo = 'premium'; guardarPrefs(); desenharModo(); atualizarMics();
    if (segundosPremium() <= 0) { mostrarSaidas(); return; }
    const min = Math.floor(segundosPremium() / 60);
    aviso(`Voz natural: tem ${min} minutos hoje. Toque no microfone.`, 3500);
    return;
  }
  voltarPoupanca('Modo Poupança: grátis e sem limite.');
}
function tocarMic(lado) {
  ctxOut = ctxOut || (AC ? new AC() : null); try { ctxOut?.resume(); } catch {}
  if (prefs.modo === 'premium') {
    if (live.ligado) { pararPremium(); return; }
    return comecarPremium();
  }
  if (ouvindo === lado) { // segundo toque: acabou de falar (ou parar, se ainda não disse nada)
    if (textoReconhecido()) acabarDeOuvir(lado);
    else { pararDeOuvir(); conversaAtiva = false; atualizarMics(); desenharFalas(); }
    return;
  }
  if (aFalarTTS) calarTTS();
  semVozSeguidas = 0;
  ouvir(lado);
}
function pararTudo() { pararDeOuvir(); calarTTS(); if (live.ligado) pararPremium(); conversaAtiva = false; }

document.addEventListener('visibilitychange', async () => {
  if (document.hidden) { pararDeOuvir(); atualizarMics(); }
  else if (live.ligado && !wake) { try { wake = await navigator.wakeLock?.request('screen'); } catch {} }
});

// ------------------------------------------------------------------ imagens opcionais (img/lista.json diz quais existem)
fetch('img/lista.json').then((r) => (r.ok ? r.json() : [])).then((lista) => {
  if (!Array.isArray(lista)) return;
  $$('.img-slot').forEach((img) => {
    const f = lista.find((x) => x.slot === img.dataset.slot); if (!f) return;
    img.onload = () => { img.hidden = false; img.nextElementSibling?.setAttribute('hidden', ''); };
    img.src = 'img/' + f.ficheiro;
  });
}).catch(() => {});

// ------------------------------------------------------------------ arranque
async function arrancar() {
  const b = params.get('b');
  if (b) {
    params.delete('b');
    history.replaceState(null, '', location.pathname + (params.toString() ? '?' + params : '') + location.hash);
    const r = await api('entrar_bilhete', { bilhete: b });
    if (r.ok) return entrou(r);
  }
  const r = await api('estado');
  if (r.ok) return entrou(r);
  mostrarEntrar(r.motivo === 'rede' ? 'Sem internet. Ligue os dados ou o Wi-Fi.' : b ? 'O link do Bora já foi usado ou passou de prazo. Entre com o código.' : '');
}
if ('serviceWorker' in navigator && location.protocol !== 'file:') navigator.serviceWorker.register('sw.js').catch(() => {});

// ganchos só para os testes automáticos (não mudam nada sozinhos)
window.__tradutor = {
  estado: () => ({ ecra: ecraAtual, modo: prefs.modo, minha: prefs.minha, outra: prefs.outra, detetada: prefs.detetada, ouvindo, traduzindo, aFalar: aFalarTTS, premium: live.ligado, pronto: live.pronto, restante: live.restante, historico: historico.length, favoritas: historico.filter((h) => h.fav).length, reconhecimento: !!Reconhecer, saidas: $('#dlg-saidas').open }),
  ouviu: (lado, texto) => { if (prefs.modo === 'premium' && live.ligado) return simularLive(texto); aoVivo[lado] = ''; pararDeOuvir(); return concluirFala(lado, texto); },
  simularLive,
  forcarFimMinutos: () => { if (!SIMULAR) return false; SIM.seg = 600 + SIM.extra; simGuardar(); return pulso(); },
  progresso: () => (SIMULAR ? SIM.progresso : null),
  chamadas: () => sim.chamadas.slice(),
  historico: () => historico.slice(),
};
// imita uma volta do Gemini Live (só com ?simular=1)
async function simularLive(texto) {
  if (!SIMULAR || !live.ligado) return false;
  const minha = ehMinha(texto, null);
  const para = minha ? outraEfetiva() || 'en-GB' : prefs.minha;
  const trad = simTraduz(texto, 'auto', para);
  aoMensagemLive({ serverContent: { inputTranscription: { text: texto, languageCode: minha ? prefs.minha : simDetecta(texto) } } });
  await espera(60);
  aoMensagemLive({ serverContent: { outputTranscription: { text: trad, languageCode: para } } });
  await espera(60);
  aoMensagemLive({ serverContent: { turnComplete: true } });
  return true;
}
arrancar();
})();
