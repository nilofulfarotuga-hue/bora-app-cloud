// Provas da extensao Vigia WhatsApp Bora (v10a, missao whatsapp-sempre-ligado-2026-12-14) numa pagina falsa.
// Correr nesta pasta:  npm install && node --test
'use strict';
const test = require('node:test');
const assert = require('node:assert');
const fs = require('fs');
const path = require('path');
const vm = require('vm');
const { criarPagina, pararTodas, esperar, ate, EXT } = require('./pagina_falsa');

// uma prova que falha a meio nao deixa temporizadores vivos (senao o node --test nunca acaba)
test.afterEach(() => pararTodas());

const NUM = '351912345678';
const NUM_FMT = '+351 912 345 678';

function bolha(id, dir, texto, rem, extra = '') {
  const meta = `[07:${String(id.length + 10).slice(-2)}, 14/12/2026] ${rem}: `;
  const visto = dir === 'saida' ? '<span data-icon="msg-dblcheck"></span>' : '';
  return `<div data-id="${id}"><div data-pre-plain-text="${meta}"><span class="selectable-text copyable-text">${texto}</span></div>${visto}${extra}</div>`;
}

function conversa({ titulo, composer, msgs = '', grupo = false }) {
  return `<header><span title="${titulo}">${titulo}</span>${grupo ? '<span data-icon="default-group"></span><span>Ana, Bruno, Carla, Você</span>' : ''}</header>
    <div class="msgs">${msgs}</div>
    <footer><div contenteditable="true" aria-label="Escrever para ${composer || titulo}"></div><button aria-label="Enviar"></button></footer>`;
}

// ----------------------------------------------------------------------------------------- B: sempre ligado
test('B: "Usar aqui" so quando nenhum outro separador da vigia bate ha 2 min', async (t) => {
  const html = '<div>O WhatsApp está aberto noutra janela. Clique em "Usar aqui" para usar o WhatsApp nesta janela.</div><button id="usar">Usar aqui</button>';
  const casos = [
    ['sem batida nenhuma', null, true],
    ['outro separador bateu ha 30 s', { id: 'outro', t: Date.now() - 30000 }, false],
    ['outro separador calado ha 3 min', { id: 'outro', t: Date.now() - 180000 }, true],
  ];
  for (const [nome, batida, clica] of casos) {
    await t.test(nome, async () => {
      const ls = batida ? { bora_vigia_batida_v10: batida } : {};
      const p = criarPagina(html, { localStorage: ls });
      let cliques = 0;
      p.doc.getElementById('usar').addEventListener('click', () => cliques++);
      const r = p.w.__vigiaBoraTeste.usarAqui();
      assert.strictEqual(r, clica);
      assert.strictEqual(cliques, clica ? 1 : 0);
      p.parar();
    });
  }
});

test('B: pesquisa da lista presa ha mais de 2 min sem ninguem a escrever -> limpa; com alguem a escrever, nao', async () => {
  const html = '<div id="side"><div contenteditable="true" id="busca">Brasileiros</div></div><div id="pane-side"></div>';
  const p = criarPagina(html);
  const T = p.w.__vigiaBoraTeste;
  const busca = p.doc.getElementById('busca');
  T._set('ocupada', false);
  assert.strictEqual(T.limparPesquisa(Date.now()), false, '1.a vez so marca a hora');
  T._set('pesquisaDesde', Date.now() - 150000);
  T._set('ultimaTecla', Date.now() - 10000);
  assert.strictEqual(T.limparPesquisa(Date.now()), false, 'alguem escreveu ha 10 s: nao mexe');
  assert.strictEqual(busca.textContent, 'Brasileiros');
  T._set('ultimaTecla', 0);
  assert.strictEqual(T.limparPesquisa(Date.now()), true);
  assert.strictEqual(busca.textContent, '', 'pesquisa limpa');
  p.parar();
});

test('B: a pagina que serve o robo bate no localStorage', async () => {
  const p = criarPagina('<div id="pane-side"></div>');
  assert.ok(p.w.__vigiaBoraTeste.bater());
  const b = JSON.parse(p.w.localStorage.getItem('bora_vigia_batida_v10'));
  assert.ok(Date.now() - b.t < 2000);
  assert.match(b.v, /^v10c/);
  p.parar();
});

test('B: service worker v9j abre o WhatsApp Web numa janela propria se nao houver separador (1 vez em 3 min)', async () => {
  const criadas = [], alarmes = [];
  let ouvirAlarme = null, separadores = [];
  const chrome = {
    runtime: { lastError: null, onMessage: { addListener() {} }, onConnect: { addListener() {} }, onStartup: { addListener() {} }, onInstalled: { addListener() {} }, reload() {} },
    tabs: { query: (q, cb) => cb(separadores), update: (id, p, cb) => cb && cb() },
    windows: { create: (o, cb) => { criadas.push(o); cb && cb({ id: 1 }); } },
    alarms: { create: (n, o) => alarmes.push([n, o]), onAlarm: { addListener: (f) => { ouvirAlarme = f; } } },
  };
  const ctx = { chrome, fetch: async () => ({ json: async () => ({}) }), AbortController, setTimeout, clearTimeout, setInterval, clearInterval, console, btoa, atob, Date };
  vm.runInNewContext(fs.readFileSync(path.join(EXT, 'background_v9j.js'), 'utf8'), ctx);
  assert.ok(alarmes.some(([n, o]) => n === 'vigia-separador-whatsapp' && o.periodInMinutes === 1), 'alarme de 1 em 1 min');
  ouvirAlarme({ name: 'vigia-separador-whatsapp' });
  await esperar(20);
  assert.strictEqual(criadas.length, 1);
  assert.strictEqual(criadas[0].url, 'https://web.whatsapp.com/');
  assert.strictEqual(criadas[0].type, 'normal');
  ouvirAlarme({ name: 'vigia-separador-whatsapp' });
  await esperar(20);
  assert.strictEqual(criadas.length, 1, 'nao abre outro enquanto o primeiro carrega');
  separadores = [{ id: 7 }];
  ouvirAlarme({ name: 'vigia-separador-whatsapp' });
  await esperar(20);
  assert.strictEqual(criadas.length, 1, 'com separador aberto nao abre nada');
  const m = JSON.parse(fs.readFileSync(path.join(EXT, 'manifest.json'), 'utf8'));
  assert.strictEqual(m.background.service_worker, 'background_v9j.js');
  assert.deepStrictEqual(JSON.parse(JSON.stringify(m.permissions)), ['alarms', 'storage']);
  assert.ok(m.host_permissions.includes('https://web.whatsapp.com/*'));
});

// ----------------------------------------------------------------------------------------- C: envio
function paginaDeEnvio(titulo = NUM_FMT) {
  const p = criarPagina(`<div id="side"><div contenteditable="true" id="busca"></div></div><div id="pane-side"></div><div id="main">${conversa({ titulo, composer: NUM_FMT })}</div>`,
    { respostas: { pendentes: { mensagens: [] }, saude: {} } });
  const main = p.doc.getElementById('main');
  let n = 0;
  p.doc.querySelector('footer button').addEventListener('click', () => {
    const c = p.doc.querySelector('footer div[contenteditable="true"]');
    const tx = c.textContent; c.textContent = '';
    main.querySelector('.msgs').insertAdjacentHTML('beforeend', bolha('enviada' + (++n), 'saida', tx, ''));
  });
  p.w.__vigiaBoraTeste._set('ocupada', true);      // como no despachar: a varredura nao corre durante o envio
  return p;
}

test('C: cabecalho a redesenhar (titulo vazio por um instante) nao e "a conversa mudou"', async () => {
  const p = paginaDeEnvio();
  const span = p.doc.querySelector('#main header span[title]');
  setTimeout(() => { span.setAttribute('title', ''); span.textContent = ''; }, 800);
  setTimeout(() => { span.setAttribute('title', NUM_FMT); span.textContent = NUM_FMT; }, 1500);
  const r = await p.w.__vigiaBoraTeste.enviar('Olá teste', NUM, null, null);
  assert.strictEqual(r.ok, true, JSON.stringify(r));
  assert.strictEqual(p.doc.querySelectorAll('[data-id^="enviada"]').length, 1, 'uma bolha so');
  p.parar();
});

test('C: a conversa mudou para outra (grupo) antes do Enter -> aborta e nao envia', async () => {
  const p = paginaDeEnvio();
  setTimeout(() => {
    p.doc.querySelector('#main header').innerHTML = '<span title="Brasileiros na Guarda">Brasileiros na Guarda</span><span data-icon="default-group"></span>';
    p.doc.querySelector('footer div[contenteditable="true"]').setAttribute('aria-label', 'Escrever para Brasileiros na Guarda');
  }, 400);
  const r = await p.w.__vigiaBoraTeste.enviar('Olá teste', NUM, null, null);
  assert.strictEqual(r.ok, false);
  assert.match(r.erro, /conversa (mudou|aberta)/);
  assert.strictEqual(p.doc.querySelectorAll('[data-id^="enviada"]').length, 0);
  p.parar();
});

test('C: numero que nao se le no ecra -> abre pelo link send?phone= e nunca escreve na pesquisa', async () => {
  const p = criarPagina(`<div id="side"><div contenteditable="true" id="busca"></div></div><div id="pane-side"><div role="grid"></div></div><div id="main"></div>`,
    { respostas: { pendentes: { mensagens: [{ id: 'q1', numero: NUM, texto: 'Bom dia!', motivo: 'responder' }] }, saude: {} } });
  await ate(() => p.w.localStorage.getItem('bora_vigia_pendente_link_v9g'), 6000);
  const pend = JSON.parse(p.w.localStorage.getItem('bora_vigia_pendente_link_v9g'));
  assert.strictEqual(pend.numero, NUM);
  assert.strictEqual(p.doc.getElementById('busca').textContent, '', 'a pesquisa da lista ficou vazia');
  p.parar();
});

// ----------------------------------------------------------------------------------------- D + F: varredura
function paginaComLinha({ tituloLinha, tituloAberto, grupoAberto = false, msgs }) {
  const p = criarPagina(`<div id="side"><div contenteditable="true"></div></div>
    <div id="pane-side"><div role="grid"><div role="row" id="r1"><span title="${tituloLinha}">${tituloLinha}</span><span>Olá, tudo bem?</span><span aria-label="1 mensagem não lida">1</span></div></div></div>
    <div id="main"></div>`, {
    localStorage: { bora_vigia_numeros_v9b: { [tituloLinha]: '351933232885', [tituloAberto]: '351933232885' } },
    respostas: { pendentes: { mensagens: [] }, saude: {}, evento: { ok: true, acao: 'em-buffer' } },
  });
  p.doc.getElementById('r1').addEventListener('click', () => {
    p.doc.getElementById('main').innerHTML = conversa({ titulo: tituloAberto, composer: tituloAberto, grupo: grupoAberto, msgs });
  });
  return p;
}

function historico(n, rem) {
  let h = '';
  for (let i = 0; i < n; i++) h += i % 2 ? bolha('s' + i, 'saida', 'resposta da loja ' + i, '') : bolha('e' + i, 'entrada', 'pergunta ' + i, rem);
  return h + bolha('enova', 'entrada', 'consegue pôr o logo?', rem);
}

test('D: o titulo de um grupo nunca vira nome (a linha nao bate com a conversa aberta)', async () => {
  const p = paginaComLinha({ tituloLinha: 'Eduardo Mello', tituloAberto: 'Brasileiros na Guarda', msgs: historico(2, 'Eduardo Mello') });
  await p.w.__vigiaBoraTeste.varrer();
  await esperar(300);
  assert.strictEqual(p.pedidos.filter((x) => x.tipo === 'evento').length, 0, 'nenhum evento com o nome do grupo');
  p.parar();
});

test('D: "~nome" do perfil nao e nome guardado', async () => {
  const p = paginaComLinha({ tituloLinha: '~Eduardo', tituloAberto: '~Eduardo', msgs: historico(2, '~Eduardo') });
  await p.w.__vigiaBoraTeste.varrer();
  const ev = await ate(() => p.pedidos.find((x) => x.tipo === 'evento'));
  assert.ok(ev, 'houve evento');
  assert.strictEqual(ev.evento.nome_confirmado, false);
  assert.strictEqual(ev.evento.nome_guardado, null);
  p.parar();
});

test('D+F: contacto guardado -> nome confirmado e as ultimas 20 mensagens visiveis, nas duas direcoes', async () => {
  const p = paginaComLinha({ tituloLinha: 'Eduardo Mello', tituloAberto: 'Eduardo Mello', msgs: historico(25, 'Eduardo Mello') });
  await p.w.__vigiaBoraTeste.varrer();
  const ev = await ate(() => p.pedidos.find((x) => x.tipo === 'evento'));
  assert.ok(ev, 'houve evento');
  assert.strictEqual(ev.evento.numero, '351933232885');
  assert.strictEqual(ev.evento.nome_guardado, 'Eduardo Mello');
  assert.strictEqual(ev.evento.nome_confirmado, true);
  assert.strictEqual(ev.evento.texto, 'consegue pôr o logo?');
  assert.strictEqual(ev.evento.contexto.length, 20);
  assert.ok(ev.evento.contexto.some((m) => m.dir === 'saida') && ev.evento.contexto.some((m) => m.dir === 'entrada'));
  assert.strictEqual(ev.evento.contexto.at(-1).texto, 'consegue pôr o logo?');
  p.parar();
});

// ----------------------------------------------------------------------------------------- E: tipos e audio
test('E: nota de voz reconhecida por duracao + velocidade/onda + botao de tocar; video e documento tambem', async () => {
  const p = criarPagina('<div id="pane-side"></div><div id="main"><header><span title="+351 933 232 885">+351 933 232 885</span></header></div>');
  const T = p.w.__vigiaBoraTeste;
  const el = (h) => { const d = p.doc.createElement('div'); d.innerHTML = h; return d; };
  assert.ok(T.pareceAudio(el('<button><span data-icon="play"></span></button><canvas></canvas><button>1x</button><span>0:12</span>')));
  assert.ok(!T.pareceAudio(el('<span class="selectable-text">Olá às 0:12</span>')));
  p.doc.querySelector('#main').insertAdjacentHTML('beforeend',
    bolha('v1', 'entrada', '', '+351 933 232 885', '<span data-icon="media-play"></span>') +
    bolha('d1', 'entrada', '', '+351 933 232 885', '<span data-icon="document-pdf"></span>'));
  const tipos = JSON.parse(JSON.stringify(T.mensagensAbertas(T.contextoAberto()).map((m) => m.tipo)));
  assert.deepStrictEqual(tipos, ['video', 'documento']);
  p.parar();
});

test('E: audio_pagina apanha a nota de voz pelo createObjectURL (uma so entrega) e pelo decodeAudioData', async () => {
  for (const via of ['blob', 'webaudio']) {
    const { JSDOM, VirtualConsole } = require('jsdom');
    const dom = new JSDOM('<!DOCTYPE html><body></body>', { url: 'https://web.whatsapp.com/', runScripts: 'outside-only', virtualConsole: new VirtualConsole() });
    const w = dom.window;
    w.URL.createObjectURL = () => 'blob:x';
    w.AudioContext = class { decodeAudioData(b) { return Promise.resolve(b); } };
    w.eval(fs.readFileSync(path.join(EXT, 'audio_pagina.js'), 'utf8'));
    const recebidos = [];
    w.addEventListener('message', (e) => { if (e.data && e.data.__vigia === 'audio-dados') recebidos.push(e.data); });
    const buf = new w.ArrayBuffer(800);
    // sem armar: nada
    w.URL.createObjectURL({ type: 'audio/ogg; codecs=opus', size: 800, arrayBuffer: async () => buf });
    await esperar(30);
    assert.strictEqual(recebidos.length, 0, via + ': sem captura armada nada sai');
    // o jsdom nao poe `source` no postMessage; o Chrome poe (source === window), e a extensao exige-o
    w.dispatchEvent(new w.MessageEvent('message', { data: { __vigia: 'armar-audio', ms: 5000 }, source: w }));
    await esperar(30);
    if (via === 'blob') {
      w.URL.createObjectURL({ type: 'audio/ogg; codecs=opus', size: 800, arrayBuffer: async () => buf });
      w.URL.createObjectURL({ type: 'audio/ogg; codecs=opus', size: 800, arrayBuffer: async () => buf });
    } else {
      await new w.AudioContext().decodeAudioData(buf);
    }
    await esperar(50);
    assert.strictEqual(recebidos.length, 1, via + ': uma entrega');
    assert.strictEqual(recebidos[0].bytes.byteLength, 800);
    assert.match(recebidos[0].mime, /^audio\/ogg/);
  }
});

// ----------------------------------------------------------------------------------------- v10b (15/12): a dica do cabecalho
const DICA = 'clique aqui para ver os detalhes do contacto';

test('v10b: a dica "clique aqui..." aparece no cabecalho a meio do envio -> envia na mesma, uma vez', async () => {
  const p = paginaDeEnvio('Danilo');
  const span = p.doc.querySelector('#main header span[title]');
  // como a 15/12 09:31: o nome perde o title e a dica passa a ser o unico span[title]
  setTimeout(() => { span.removeAttribute('title'); span.setAttribute('dir', 'auto'); span.insertAdjacentHTML('afterend', `<span title="${DICA}">${DICA}</span>`); }, 400);
  const r = await p.w.__vigiaBoraTeste.enviar('Olá teste', NUM, null, 'Danilo');
  assert.strictEqual(r.ok, true, JSON.stringify(r));
  assert.strictEqual(p.doc.querySelectorAll('[data-id^="enviada"]').length, 1);
  p.parar();
});

test('v10b: num grupo sem title no nome, a dica e os participantes nao sao o nome', async () => {
  const p = criarPagina(`<div id="pane-side"></div><div id="main"><header><span dir="auto">Marketing Guarda</span><span title="clique aqui para ver os detalhes do grupo">clique aqui para ver os detalhes do grupo</span></header></div>`);
  assert.strictEqual(p.w.__vigiaBoraTeste.contextoAberto().titulo, 'Marketing Guarda');
  p.doc.querySelector('#main header').innerHTML = '<span dir="auto">Marketing Guarda</span><span title="Ana, Bruno, +351 912 000 111">Ana, Bruno, +351 912 000 111</span>';
  assert.strictEqual(p.w.__vigiaBoraTeste.contextoAberto().titulo, 'Marketing Guarda');
  p.parar();
});

test('v10b: a dica guardada como nome de um numero sai do mapa e nunca da numero a uma conversa', async () => {
  const p = criarPagina(`<div id="pane-side"></div><div id="main"><header><span title="${DICA}">${DICA}</span></header></div>`,
    { localStorage: { bora_vigia_numeros_v9b: { [DICA]: '351900000001', Rita: NUM } } });
  assert.deepStrictEqual(JSON.parse(p.w.localStorage.getItem('bora_vigia_numeros_v9b')), { Rita: NUM });
  const c = p.w.__vigiaBoraTeste.contextoAberto();
  assert.strictEqual(c.titulo, ''); assert.strictEqual(c.numero, '');
  p.parar();
});

test('v10b: separador aberto mas morto -> recarrega um, uma vez em 3 min; vivo -> nao mexe', async () => {
  async function correr(responde) {
    let ouvir = null; const recargas = [], guardado = {};
    const chrome = {
      runtime: { lastError: null, onMessage: { addListener() {} }, onConnect: { addListener() {} }, onStartup: { addListener() {} }, onInstalled: { addListener() {} }, reload() {} },
      tabs: { query: (q, cb) => cb([{ id: 7 }]), update: (id, o, cb) => cb && cb(), sendMessage: (id, m, cb) => cb(responde ? { ok: true } : undefined), reload: (id, o, cb) => { recargas.push(id); cb && cb(); } },
      windows: { create() { throw new Error('nao devia abrir outra janela'); } },
      storage: { session: { get: async () => guardado, set: async (o) => Object.assign(guardado, o) } },
      alarms: { create() {}, onAlarm: { addListener: (f) => { ouvir = f; } } },
    };
    const rapido = (f, ms) => setTimeout(f, ms >= 20000 ? 5 : ms);
    vm.runInNewContext(fs.readFileSync(path.join(EXT, 'background_v9j.js'), 'utf8'),
      { chrome, fetch: async () => ({ json: async () => ({}) }), AbortController, setTimeout: rapido, clearTimeout, setInterval, clearInterval, console, btoa, atob, Date });
    ouvir({ name: 'vigia-separador-whatsapp' }); await esperar(60);
    ouvir({ name: 'vigia-separador-whatsapp' }); await esperar(60);
    return recargas;
  }
  assert.deepStrictEqual(await correr(false), [7]);
  assert.deepStrictEqual(await correr(true), []);
});

test('v10c: um rascunho antigo na caixa nunca sai; sai so o texto novo', async () => {
  const p = paginaDeEnvio();
  p.doc.querySelector('footer div[contenteditable="true"]').textContent = 'Lembretes de hoje, rascunho antigo';
  const r = await p.w.__vigiaBoraTeste.enviar('Olá teste 😊', NUM, null, null);
  assert.strictEqual(r.ok, true, JSON.stringify(r));
  assert.strictEqual(p.doc.querySelector('[data-id="enviada1"] .selectable-text').textContent, 'Olá teste 😊');
  p.parar();
});

test('v10c: se a caixa nao limpar, ou o texto la ficar diferente, aborta sem enviar nada', async () => {
  for (const modo of ['nao-limpa', 'escreve-mal']) {
    const p = paginaDeEnvio();
    const c = p.doc.querySelector('footer div[contenteditable="true"]');
    if (modo === 'nao-limpa') c.textContent = 'rascunho teimoso';
    const orig = p.doc.execCommand;
    p.doc.execCommand = (cmd, u, v) => {
      if (modo === 'nao-limpa' && cmd === 'delete') return false;
      if (modo === 'escreve-mal' && cmd === 'insertText') return orig(cmd, u, 'outro texto ' + v);
      return orig(cmd, u, v);
    };
    p.w.DataTransfer = function () { return { setData() {} }; }; p.w.ClipboardEvent = p.w.Event;
    const r = await p.w.__vigiaBoraTeste.enviar('Olá teste', NUM, null, null);
    assert.strictEqual(r.ok, false);
    assert.strictEqual(p.doc.querySelectorAll('[data-id^="enviada"]').length, 0, modo);
    p.parar();
  }
});
