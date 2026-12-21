/* Service worker da Vigia Bora v11j (clicar_cdp = rato verdadeiro); v11i (separador a frente antes do arrasto); v11h (17/12/2026: input_cdp = ficheiro no input de anexo pelo depurador; v11g largar_cdp = nota de voz por arrasto verdadeiro pelo depurador); v9j (15/12/2026; v9i 14/12, whatsapp-sempre-ligado): faz as chamadas ao cerebro local (127.0.0.1:8790).
 * Corre com host_permissions -> sem CSP da pagina e sem CORS. O content.js pede por mensagem.
 * (Ficheiro renomeado a cada versao: o Chrome nao recarrega o worker de uma extensao descompactada
 *  so por o ficheiro mudar -- lição de 02/09.) */
const SERVIDOR = 'http://127.0.0.1:8790';

function comTimeout(ms) {
  const ac = new AbortController();
  const t = setTimeout(() => ac.abort(), ms);
  return { signal: ac.signal, fim: () => clearTimeout(t) };
}
async function get(caminho, ms) {
  const to = comTimeout(ms || 8000);
  try { const r = await fetch(SERVIDOR + caminho, { signal: to.signal }); return r.json(); }
  finally { to.fim(); }
}
async function post(caminho, corpo, ms) {
  const to = comTimeout(ms || 30000);
  try {
    const r = await fetch(SERVIDOR + caminho, { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(corpo), signal: to.signal });
    return r.json();
  } finally { to.fim(); }
}

// 08/12/2026 14:41: o separador do WhatsApp recarregado em segundo plano foi descartado pelo Chrome (poupanca de
// memoria) e a extensao ficou 7 min calada. Cada mensagem do content script volta a marcar o separador como nao
// descartavel (o Chrome esquece a marca quando o separador recarrega).
const naoDescartar = new Set();
function marcarNaoDescartavel(tabId) {
  if (tabId == null) return;
  chrome.tabs.update(tabId, { autoDiscardable: false }, () => {
    const erro = chrome.runtime.lastError;
    if (!erro && !naoDescartar.has(tabId)) { naoDescartar.add(tabId); post('/log', { versao: 'bg', linha: 'separador ' + tabId + ' marcado como nao descartavel' }, 5000).catch(() => {}); }
  });
}

chrome.runtime.onMessage.addListener((req, _sender, sendResponse) => {
  try { if (_sender && _sender.tab) marcarNaoDescartavel(_sender.tab.id); } catch (_) {}
  (async () => {
    try {
      if (!req || !req.tipo) return sendResponse({ erro: 'pedido desconhecido' });
      if (req.tipo === 'saude') return sendResponse(await get('/saude', 6000));
      if (req.tipo === 'pendentes') return sendResponse(await get('/pendentes', 6000));
      if (req.tipo === 'comandos') return sendResponse(await get('/comandos', 6000));
      if (req.tipo === 'evento') return sendResponse(await post('/evento', req.evento, 60000));
      if (req.tipo === 'enviado') return sendResponse(await post('/enviado', req.dados, 8000));
      if (req.tipo === 'comando_resultado') return sendResponse(await post('/comando_resultado', req.dados, 8000));
      if (req.tipo === 'censo') return sendResponse(await post('/censo', req.dados, 60000));
      if (req.tipo === 'log') return sendResponse(await post('/log', { linha: req.linha, versao: req.versao }, 5000));
      if (req.tipo === 'responder') return sendResponse(await post('/responder', { numero: req.numero, msg: req.msg, grupo: false }, 50000));
      if (req.tipo === 'lembretes') return sendResponse(await get('/lembretes', 8000));
      if (req.tipo === 'chamadas_config') return sendResponse(await get('/chamadas_config', 6000));
      if (req.tipo === 'chamada_evento') return sendResponse(await post('/chamada_evento', req.dados, 15000));
      // v9g (08/12/2026): versao nova no disco -> recarrega a extensao inteira (le de novo content.js e este
      // ficheiro), sem reiniciar o Chrome. O content.js recarrega a pagina logo a seguir.
      if (req.tipo === 'clicar_cdp') return sendResponse(await clicarCdp(_sender && _sender.tab ? _sender.tab.id : null, req));
      if (req.tipo === 'input_cdp') return sendResponse(await ficheiroNoInputCdp(_sender && _sender.tab ? _sender.tab.id : null, req));
      if (req.tipo === 'largar_cdp') return sendResponse(await largarPorCdp(_sender && _sender.tab ? _sender.tab.id : null, req));
      if (req.tipo === 'recarregar') { sendResponse({ ok: true }); setTimeout(() => chrome.runtime.reload(), 300); return; }
      sendResponse({ erro: 'pedido desconhecido: ' + req.tipo });
    } catch (e) {
      sendResponse({ erro: e.message || String(e) });
    }
  })();
  return true;
});

// Adendo 2 (08/12/2026): chamadas de voz do WhatsApp. O content script abre a porta 'chamada'; aqui liga-se a ponte do
// PC (ponte_chamadas.py, ws://127.0.0.1:8791) e passa-se o som nos dois sentidos (base64 na porta, binario no WebSocket).
// Um WebSocket com trafego mantem o service worker acordado.
const PONTE = 'ws://127.0.0.1:8791';
function b64(buf) { let s = ''; const u = new Uint8Array(buf); for (let i = 0; i < u.length; i += 0x8000) s += String.fromCharCode.apply(null, u.subarray(i, i + 0x8000)); return btoa(s); }
function deB64(t) { const s = atob(t); const u = new Uint8Array(s.length); for (let i = 0; i < s.length; i++) u[i] = s.charCodeAt(i); return u; }
chrome.runtime.onConnect.addListener((porta) => {
  if (porta.name !== 'chamada') return;
  let ws = null, aberto = false, acabou = false;
  const fim = (erro) => {
    if (acabou) return; acabou = true;
    try { porta.postMessage({ fim: true, erro: erro || null }); } catch (_) {}
    try { if (ws && aberto) ws.send(JSON.stringify({ fim: true })); ws && ws.close(); } catch (_) {}
  };
  porta.onMessage.addListener((m) => {
    if (m.abrir) {
      ws = new WebSocket(PONTE);
      ws.binaryType = 'arraybuffer';
      ws.onopen = () => { aberto = true; ws.send(JSON.stringify({ numero: m.numero || '', teste: !!m.teste })); };
      ws.onmessage = (e) => {
        if (typeof e.data === 'string') { try { const j = JSON.parse(e.data); if (j.fim) fim(j.erro); } catch (_) {} return; }
        try { porta.postMessage({ som: b64(e.data) }); } catch (_) {}
      };
      ws.onerror = () => fim(aberto ? 'ponte com erro' : 'ponte do PC em baixo');
      ws.onclose = () => fim(aberto ? null : 'ponte do PC em baixo');
    } else if (m.audio && ws && aberto) {
      try { ws.send(deB64(m.audio)); } catch (_) {}
    } else if (m.fim) {
      fim(null);
    }
  });
  porta.onDisconnect.addListener(() => { acabou = true; try { if (ws && aberto) ws.send(JSON.stringify({ fim: true })); ws && ws.close(); } catch (_) {} });
});

// v9o (08/12/2026 15:50): compasso para o content script. Num separador escondido o Chrome abranda os temporizadores
// da pagina para 1 vez por minuto; os do service worker nao. 4 batidas por segundo; o content script responde a cada
// uma, o que mantem o service worker acordado.
chrome.runtime.onConnect.addListener((porta) => {
  if (porta.name !== 'relogio') return;
  const t = setInterval(() => { try { porta.postMessage({ t: 1 }); } catch (_) { clearInterval(t); } }, 250);
  porta.onDisconnect.addListener(() => clearInterval(t));
});

// v9i (14/12/2026, whatsapp-sempre-ligado, B): de 13/12 23:53 a 14/12 07:54 o robo esteve calado porque nao havia
// nenhum separador do WhatsApp Web aberto (o Chrome estava aberto; o guardiao so abria o Chrome quando nao havia
// Chrome nenhum). Um alarme de 1 em 1 minuto (os alarmes acordam o service worker, mesmo adormecido): se nao houver
// nenhum separador de web.whatsapp.com, abre-se um numa janela normal propria (nunca dentro do grupo de outra sessao).
// No maximo um a cada 3 min, para nunca abrir separadores em cadeia enquanto o primeiro carrega.
const ALARME = 'vigia-separador-whatsapp';
const URL_WA = 'https://web.whatsapp.com/';
let abertoEm = 0;
async function separadoresWhatsApp() {
  return new Promise((ok) => chrome.tabs.query({ url: 'https://web.whatsapp.com/*' }, (ts) => { void chrome.runtime.lastError; ok(ts || []); }));
}
// v9j (15/12/2026): as 11:32 o separador aberto no arranque do Chrome existia mas estava morto (a extensao nunca la
// correu) e o robo ficou 10 min calado: aqui so se via se havia separador. Agora pergunta-se a cada um (ping); se
// nenhum responder, outra vez 20 s depois; se continuar, recarrega-se um. No maximo uma recarga em 3 min (a hora fica
// em storage.session porque o service worker adormece e esquece as variaveis).
const ESPERA_PING_MS = 20000, RECARGA_MS = 3 * 60 * 1000;
function pingar(id) {
  return new Promise((ok) => {
    const t = setTimeout(() => ok(false), 4000);
    try { chrome.tabs.sendMessage(id, { tipo: 'ping' }, (r) => { void chrome.runtime.lastError; clearTimeout(t); ok(!!(r && r.ok)); }); }
    catch (_) { clearTimeout(t); ok(false); }
  });
}
const algumVivo = async (ts) => (await Promise.all(ts.map((t) => pingar(t.id)))).some(Boolean);
async function ressuscitar(ts) {
  if (await algumVivo(ts)) return { ok: true, separadores: ts.length };
  await new Promise((r) => setTimeout(r, ESPERA_PING_MS));
  ts = await separadoresWhatsApp();
  if (!ts.length || await algumVivo(ts)) return { ok: true, separadores: ts.length };
  const g = (await chrome.storage.session.get('recarregadoEm')) || {};
  if (Date.now() - Number(g.recarregadoEm || 0) < RECARGA_MS) return { ok: false, espera: true };
  await chrome.storage.session.set({ recarregadoEm: Date.now() });
  const alvo = ts[ts.length - 1];
  chrome.tabs.reload(alvo.id, {}, () => {
    const erro = chrome.runtime.lastError;
    post('/log', { versao: 'bg-v9j', linha: 'separador ' + alvo.id + ' do WhatsApp Web aberto mas sem resposta -> ' + (erro ? 'nao consegui recarregar: ' + erro.message : 'recarregado') }, 5000).catch(() => {});
  });
  return { ok: true, recarregado: alvo.id };
}
async function garantirSeparador(origem) {
  const ts = await separadoresWhatsApp();
  if (ts.length) { for (const t of ts) marcarNaoDescartavel(t.id); return ressuscitar(ts); }
  if (Date.now() - abertoEm < 3 * 60 * 1000) return { ok: false, espera: true };
  abertoEm = Date.now();
  chrome.windows.create({ url: URL_WA, type: 'normal', focused: false }, (w) => {
    const erro = chrome.runtime.lastError;
    post('/log', { versao: 'bg-v9j', linha: erro ? ('nao consegui abrir o WhatsApp Web: ' + erro.message)
                                               : ('sem separador do WhatsApp Web -> aberto numa janela nova (' + origem + ')') }, 5000).catch(() => {});
  });
  return { ok: true, aberto: true };
}
chrome.alarms.create(ALARME, { periodInMinutes: 1, delayInMinutes: 0.1 });
chrome.alarms.onAlarm.addListener((a) => { if (a && a.name === ALARME) garantirSeparador('alarme').catch(() => {}); });
chrome.runtime.onStartup.addListener(() => { chrome.alarms.create(ALARME, { periodInMinutes: 1 }); garantirSeparador('arranque').catch(() => {}); });
chrome.runtime.onInstalled.addListener(() => { chrome.alarms.create(ALARME, { periodInMinutes: 1 }); garantirSeparador('instalada').catch(() => {}); });


// v11g (17/12/2026, equipa-reforco 4b): a pagina ignora eventos de ficheiro sinteticos. O depurador do Chrome faz um
// arrasto VERDADEIRO (Input.dispatchDragEvent com o caminho do ficheiro no disco) sobre o painel da conversa.
// Liga-se so durante o arrasto (aparece a barra amarela do Chrome uns segundos) e desliga-se logo.
function cdp(alvo, metodo, params) {
  return new Promise((ok, falha) => chrome.debugger.sendCommand(alvo, metodo, params || {}, (r) => {
    const e = chrome.runtime.lastError; if (e) falha(new Error(metodo + ': ' + e.message)); else ok(r);
  }));
}
async function largarPorCdp(tabId, req) {
  if (tabId == null) return { ok: false, erro: 'sem separador' };
  if (!req || !req.caminho) return { ok: false, erro: 'sem caminho do ficheiro' };
  const alvo = { tabId };
  const passos = [];
  try {
    await new Promise((ok, falha) => chrome.debugger.attach(alvo, '1.3', () => {
      const e = chrome.runtime.lastError;
      if (e && !/already attached/i.test(e.message)) falha(new Error('attach: ' + e.message)); else ok();
    }));
    passos.push('ligado');
    // v11i: separador a frente e com foco, para o Chrome saber onde cai o arrasto
    const vis = async () => { try { const r = await cdp(alvo, 'Runtime.evaluate', { expression: 'document.visibilityState + "/" + document.hasFocus()', returnByValue: true }); return r.result.value; } catch (e) { return 'erro'; } };
    passos.push('antes=' + await vis());
    try { await cdp(alvo, 'Page.bringToFront', {}); passos.push('frente'); } catch (e) { passos.push('frente-falhou'); }
    try { await cdp(alvo, 'Emulation.setFocusEmulationEnabled', { enabled: true }); passos.push('foco'); } catch (e) { passos.push('foco-falhou'); }
    await new Promise(r => setTimeout(r, 700));
    passos.push('depois=' + await vis());
    const data = { items: [], files: [String(req.caminho)], dragOperationsMask: 1 };
    const x = Math.round(Number(req.x) || 0), y = Math.round(Number(req.y) || 0);
    for (const type of ['dragEnter', 'dragOver', 'dragOver', 'drop']) {
      await cdp(alvo, 'Input.dispatchDragEvent', { type, x, y, data });
      passos.push(type);
      await new Promise(r => setTimeout(r, 200));
    }
    post('/log', { versao: 'bg-v11g', linha: 'largar_cdp ok ' + passos.join(',') + ' em ' + x + ',' + y }, 5000).catch(() => {});
    return { ok: true, passos };
  } catch (e) {
    post('/log', { versao: 'bg-v11g', linha: 'largar_cdp falhou: ' + (e.message || e) + ' passos=' + passos.join(',') }, 5000).catch(() => {});
    return { ok: false, erro: String(e.message || e).slice(0, 200), passos };
  } finally {
    setTimeout(() => chrome.debugger.detach(alvo, () => { void chrome.runtime.lastError; }), 1500);
  }
}


// v11h: o ficheiro entra pelo <input type=file> do menu Anexar (DOM.setFileInputFiles), sem depender do ecra.
// Preferencia: accept com audio -> accept "*" -> o primeiro. Devolve a lista dos accept para diagnostico.
async function ficheiroNoInputCdp(tabId, req) {
  if (tabId == null) return { ok: false, erro: 'sem separador' };
  if (!req || !req.caminho) return { ok: false, erro: 'sem caminho do ficheiro' };
  const alvo = { tabId };
  try {
    await new Promise((ok, falha) => chrome.debugger.attach(alvo, '1.3', () => {
      const e = chrome.runtime.lastError;
      if (e && !/already attached/i.test(e.message)) falha(new Error('attach: ' + e.message)); else ok();
    }));
    const doc = await cdp(alvo, 'DOM.getDocument', { depth: -1, pierce: true });
    const q = await cdp(alvo, 'DOM.querySelectorAll', { nodeId: doc.root.nodeId, selector: 'input[type="file"]' });
    const inputs = [];
    for (const nodeId of (q.nodeIds || [])) {
      const a = await cdp(alvo, 'DOM.getAttributes', { nodeId });
      const at = {}; for (let i = 0; i < (a.attributes || []).length; i += 2) at[a.attributes[i]] = a.attributes[i + 1];
      inputs.push({ nodeId, accept: at.accept || '', multiple: 'multiple' in at });
    }
    const escolhido = inputs.find(i => /audio/i.test(i.accept)) || inputs.find(i => i.accept === '*' || i.accept === '');
    if (!escolhido) return { ok: false, erro: 'sem input de ficheiro (menu Anexar fechado?)', inputs: [] };
    if (req.so_listar) return { ok: true, inputs: inputs.map(i => i.accept) };
    await cdp(alvo, 'DOM.setFileInputFiles', { nodeId: escolhido.nodeId, files: [String(req.caminho)] });
    post('/log', { versao: 'bg-v11h', linha: 'input_cdp ok accept=' + escolhido.accept + ' inputs=' + inputs.map(i => i.accept).join(' | ') }, 5000).catch(() => {});
    return { ok: true, accept: escolhido.accept, inputs: inputs.map(i => i.accept) };
  } catch (e) {
    post('/log', { versao: 'bg-v11h', linha: 'input_cdp falhou: ' + (e.message || e) }, 5000).catch(() => {});
    return { ok: false, erro: String(e.message || e).slice(0, 200) };
  } finally {
    setTimeout(() => chrome.debugger.detach(alvo, () => { void chrome.runtime.lastError; }), 1500);
  }
}


// v11j: clique de rato VERDADEIRO num ponto da pagina (com a pagina a frente), para abrir o menu Anexar.
async function clicarCdp(tabId, req) {
  if (tabId == null) return { ok: false, erro: 'sem separador' };
  const alvo = { tabId };
  const passos = [];
  try {
    await new Promise((ok, falha) => chrome.debugger.attach(alvo, '1.3', () => {
      const e = chrome.runtime.lastError;
      if (e && !/already attached/i.test(e.message)) falha(new Error('attach: ' + e.message)); else ok();
    }));
    try { await cdp(alvo, 'Page.bringToFront', {}); passos.push('frente'); } catch (e) { passos.push('frente-falhou'); }
    try { await cdp(alvo, 'Emulation.setFocusEmulationEnabled', { enabled: true }); } catch (e) {}
    await new Promise(r => setTimeout(r, 500));
    const x = Math.round(Number(req.x) || 0), y = Math.round(Number(req.y) || 0);
    await cdp(alvo, 'Input.dispatchMouseEvent', { type: 'mouseMoved', x, y });
    await cdp(alvo, 'Input.dispatchMouseEvent', { type: 'mousePressed', x, y, button: 'left', clickCount: 1 });
    await cdp(alvo, 'Input.dispatchMouseEvent', { type: 'mouseReleased', x, y, button: 'left', clickCount: 1 });
    passos.push('clique ' + x + ',' + y);
    return { ok: true, passos };
  } catch (e) {
    return { ok: false, erro: String(e.message || e).slice(0, 200), passos };
  } finally {
    setTimeout(() => chrome.debugger.detach(alvo, () => { void chrome.runtime.lastError; }), 4000);
  }
}
