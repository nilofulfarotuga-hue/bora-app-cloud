/* Service worker da Vigia Facebook Bora (14/12/2026, missão robo-facebook-2026-12-14).
 * - Fala com o servidor local (127.0.0.1:8793) em nome do content script (sem CORS nem CSP da página).
 * - Mantém UM separador fixo do Business Suite (caixa de entrada da página Bora App Guarda), numa janela própria.
 *   Nunca abre nem toca em separadores do WhatsApp Web (abrir um 2.º separador do WhatsApp deixou o robô do
 *   WhatsApp cego duas vezes a 14/12).
 * - De 2 em 2 min acorda o content script ("ronda"). */
const SERVIDOR = 'http://127.0.0.1:8793';
const CAIXA = 'https://business.facebook.com/latest/inbox/all?asset_id=1230974540107256&business_id=1401256558818980';
const PADRAO_CAIXA = 'https://business.facebook.com/latest/inbox/*';
const ALARME_RONDA = 'vigia-fb-ronda';
const ALARME_SEPARADOR = 'vigia-fb-separador';
let abertoEm = 0;

async function pedir(metodo, caminho, corpo, ms) {
  const ac = new AbortController();
  const t = setTimeout(() => ac.abort(), ms || 20000);
  try {
    const r = await fetch(SERVIDOR + caminho, {
      method: metodo, signal: ac.signal,
      headers: corpo ? { 'Content-Type': 'application/json' } : undefined,
      body: corpo ? JSON.stringify(corpo) : undefined,
    });
    return await r.json();
  } finally { clearTimeout(t); }
}

chrome.runtime.onMessage.addListener((req, sender, sendResponse) => {
  (async () => {
    try {
      if (sender && sender.tab) chrome.tabs.update(sender.tab.id, { autoDiscardable: false }, () => void chrome.runtime.lastError);
      switch (req && req.tipo) {
        case 'saude': return sendResponse(await pedir('GET', '/saude', null, 8000));
        case 'pendentes': return sendResponse(await pedir('GET', '/pendentes', null, 8000));
        case 'evento': return sendResponse(await pedir('POST', '/evento', req.evento, 100000));
        case 'enviado': return sendResponse(await pedir('POST', '/enviado', req.dados, 8000));
        case 'base': return sendResponse(await pedir('POST', '/base', { feita: true }, 8000));
        case 'log': return sendResponse(await pedir('POST', '/log', { linha: req.linha }, 5000));
        case 'e2e': return sendResponse(await pedir('POST', '/e2e', req.dados, 8000));
        case 'diagnostico': return sendResponse(await pedir('POST', '/diagnostico', { ecra: req.ecra }, 15000));
        default: return sendResponse({ erro: 'pedido desconhecido' });
      }
    } catch (e) {
      sendResponse({ erro: (e && e.message) || String(e) });
    }
  })();
  return true;
});

function separadoresCaixa() {
  return new Promise((ok) => chrome.tabs.query({ url: PADRAO_CAIXA }, (ts) => { void chrome.runtime.lastError; ok(ts || []); }));
}

async function garantirSeparador() {
  const ts = await separadoresCaixa();
  if (ts.length) {
    // Um só: se houver mais (aberto à mão), fica o mais antigo e os outros não são tocados (o content script cala-se neles).
    return ts[0];
  }
  if (Date.now() - abertoEm < 3 * 60 * 1000) return null;
  abertoEm = Date.now();
  return new Promise((ok) => chrome.windows.create({ url: CAIXA, focused: false, state: 'normal' }, (w) => {
    void chrome.runtime.lastError;
    const tab = w && w.tabs && w.tabs[0];
    if (tab) chrome.tabs.update(tab.id, { pinned: true, autoDiscardable: false }, () => void chrome.runtime.lastError);
    pedir('POST', '/e2e', { passo: 'pc-abriu-separador', estado: 'ok', detalhe: 'não havia separador da caixa de entrada: abri um numa janela própria' }).catch(() => {});
    ok(tab || null);
  }));
}

async function ronda() {
  const tab = await garantirSeparador();
  if (!tab) return;
  chrome.tabs.sendMessage(tab.id, { tipo: 'ronda' }, () => void chrome.runtime.lastError);
}

chrome.runtime.onInstalled.addListener(() => {
  chrome.alarms.create(ALARME_RONDA, { periodInMinutes: 2, delayInMinutes: 0.2 });
  chrome.alarms.create(ALARME_SEPARADOR, { periodInMinutes: 1 });
});
chrome.runtime.onStartup.addListener(() => {
  chrome.alarms.create(ALARME_RONDA, { periodInMinutes: 2, delayInMinutes: 0.5 });
  chrome.alarms.create(ALARME_SEPARADOR, { periodInMinutes: 1 });
});
chrome.alarms.onAlarm.addListener((a) => {
  if (a.name === ALARME_RONDA) ronda();
  else if (a.name === ALARME_SEPARADOR) garantirSeparador();
});
