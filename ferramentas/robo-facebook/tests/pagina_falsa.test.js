// Prova do content script numa caixa de entrada FALSA (Chromium do Playwright; nada sai da máquina).
// node --test ferramentas/robo-facebook/tests/pagina_falsa.test.js
// Mostra o ciclo: lista -> abre a conversa por ler -> lê as mensagens da pessoa -> pede ao "servidor" -> escreve,
// envia e só diz visto=true depois de ver a resposta na conversa. Os seletores reais afinam-se no PC (retrato do ecrã).
const test = require('node:test');
const assert = require('node:assert');
const fs = require('node:fs');
const path = require('node:path');
let chromium;
try { ({ chromium } = require('playwright')); } catch (_) { chromium = null; }

const CONTENT = fs.readFileSync(path.join(__dirname, '..', 'vigia-facebook-bora', 'content.js'), 'utf8');
const HTML = `<!doctype html><html><body style="margin:0;font-family:sans-serif">
<div style="display:flex;width:1200px;height:800px">
  <div role="grid" style="width:360px;height:800px">
    <div role="row" id="r1" style="height:60px"><span style="font-weight:700">Batchy Dionizia Diva</span><br><span style="font-weight:700">Estou interessada sou da guarda</span><br><span>5 min</span></div>
    <div role="row" id="r2" style="height:60px"><span>Ricardo França</span><br><span>Você: Olá Ricardo!</span><br><span>2 h</span></div>
  </div>
  <div id="conv" style="width:840px;height:800px;position:relative">
    <h2>Batchy Dionizia Diva</h2>
    <div id="msgs" style="height:640px"></div>
    <div style="position:absolute;bottom:0;width:820px;display:flex">
      <div contenteditable="true" aria-label="Responder no Messenger" id="caixa" style="width:700px;min-height:40px;border:1px solid #ccc"></div>
      <div role="button" aria-label="Enviar" id="enviar" style="width:80px;height:40px">Enviar</div>
    </div>
  </div>
</div>
<script>
  window.chegou = [];
  document.getElementById('r1').onclick = () => {
    history.replaceState(null, '', location.pathname + '?asset_id=1&selected_item_id=t1&thread_type=FB_MESSAGE');
    document.getElementById('msgs').innerHTML =
      '<div style="width:400px"><div dir="auto">Olá, boa tarde</div></div>' +
      '<div style="width:400px;margin-left:420px;text-align:right"><div dir="auto" style="display:inline-block;width:390px">Olá! Em que posso ajudar?</div></div>' +
      '<div style="width:400px"><div dir="auto">Estou interessada sou da guarda</div></div>';
  };
  document.getElementById('enviar').onclick = () => {
    const c = document.getElementById('caixa'); const t = c.innerText.trim(); if (!t) return;
    window.chegou.push(t);
    document.getElementById('msgs').insertAdjacentHTML('beforeend', '<div style="width:400px;margin-left:420px"><div dir="auto" style="display:inline-block;width:390px">' + t + '</div></div>');
    c.innerHTML = '';
  };
</script></body></html>`;

test('ciclo completo numa caixa de entrada falsa', { skip: !chromium && 'sem playwright' }, async () => {
  const browser = await chromium.launch();
  try {
  const page = await browser.newPage({ viewport: { width: 1200, height: 800 } });
  await page.route('https://business.facebook.com/**', (r) => r.fulfill({ contentType: 'text/html', body: HTML }));
  await page.goto('https://business.facebook.com/latest/inbox/all?asset_id=1');
  // chrome.runtime falso: faz de background + servidor.
  await page.evaluate(() => {
    window.pedidos = [];
    let ouvinte = null;
    window.chrome = { runtime: {
      lastError: null,
      onMessage: { addListener: (f) => { ouvinte = f; } },
      sendMessage: (m, cb) => {
        window.pedidos.push(m);
        let r = { ok: true };
        if (m.tipo === 'saude') r = { ok: true, base_feita: true };
        if (m.tipo === 'pendentes') r = [];
        if (m.tipo === 'evento') r = { acao: 'responder', estado: 'a-responder', saida: { id: 7, texto: 'Que bom! Os ovos estão aqui: https://app.boraguarda.com/#/loja/ovos-frescos-guarda' } };
        setTimeout(() => cb && cb(r), 5);
      },
    } };
    window.__ronda = () => ouvinte && ouvinte({ tipo: 'ronda' });
  });
  // No teste o ritmo humano fica em 20 ms no máximo (o resto do código é o mesmo que vai para o Chrome).
  const rapido = CONTENT.replace("setTimeout(ronda, 8000);", "")
    .replace("const dorme = (ms) => new Promise((r) => setTimeout(r, ms));",
      "const dorme = (ms) => new Promise((r) => setTimeout(r, Math.min(ms, 20)));");
  assert.notEqual(rapido, CONTENT, 'o ritmo humano foi encurtado só no teste');
  await page.addScriptTag({ content: rapido });
  await page.evaluate(() => window.__vigiaFacebookBora.ronda());
  const pedidos = await page.evaluate(() => window.pedidos);
  const ev = pedidos.find((p) => p.tipo === 'evento');
  assert.ok(ev, 'mandou o evento ao servidor');
  assert.equal(ev.evento.canal, 'facebook_messenger');
  assert.equal(ev.evento.autor, 'Batchy Dionizia Diva');
  assert.equal(ev.evento.texto, 'Estou interessada sou da guarda');
  assert.equal(ev.evento.chave, 't1');
  assert.deepEqual(ev.evento.contexto.map((x) => x[0]), ['user', 'assistant', 'user']);
  const chegou = await page.evaluate(() => window.chegou);
  assert.equal(chegou.length, 1);
  assert.match(chegou[0], /ovos-frescos-guarda/);
  const env = pedidos.find((p) => p.tipo === 'enviado');
  assert.deepEqual(env.dados, { id: 7, ok: true, visto: true });
  // A conversa do Ricardo (última mensagem da página, já lida) não foi aberta.
  assert.equal(pedidos.filter((p) => p.tipo === 'evento').length, 1);
  } finally { await browser.close(); }
});
