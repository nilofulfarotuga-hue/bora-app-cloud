const { chromium } = require('playwright');
const fs = require('fs');
const CK = '/opt/fl/flutter/bin/cache/flutter_web_sdk/canvaskit/';
exports.abrir = async (opts = {}) => {
  const b = await chromium.launch();
  const c = await b.newContext({ viewport: { width: 412, height: 915 }, deviceScaleFactor: 1, locale: 'pt-PT', ...opts });
  const p = await c.newPage();
  const logs = [];
  p.on('console', m => { if (m.type() === 'error') logs.push(m.text().slice(0, 300)); });
  p.on('requestfailed', r => logs.push('FAIL ' + r.url().slice(0, 140) + ' ' + (r.failure() || {}).errorText));
  await p.route('https://www.gstatic.com/flutter-canvaskit/**', async (route) => {
    const u = route.request().url();
    const rel = u.split('/flutter-canvaskit/')[1].split('/').slice(1).join('/');
    const f = CK + rel;
    if (!fs.existsSync(f)) return route.abort();
    await route.fulfill({ body: fs.readFileSync(f), contentType: f.endsWith('.wasm') ? 'application/wasm' : 'text/javascript' });
  });
  return { b, c, p, logs };
};
exports.semantica = async (p) => {
  await p.evaluate(() => { const e = document.querySelector('flt-semantics-placeholder'); if (e) e.click(); });
  await p.waitForTimeout(1500);
};
exports.textos = async (p) => p.evaluate(() => Array.from(document.querySelectorAll('flt-semantics')).map(e => (e.getAttribute('aria-label') || e.innerText || '').trim()).filter(t => t && t.length < 120).slice(0, 80));
exports.tocar = async (p, texto, { exato = false, n = 0 } = {}) => {
  const caixa = await p.evaluate(({ texto, exato, n }) => {
    const els = Array.from(document.querySelectorAll('flt-semantics')).filter(e => {
      const t = (e.getAttribute('aria-label') || e.innerText || '').trim();
      return exato ? t === texto : t.includes(texto);
    });
    // o mais pequeno primeiro (o nó mais específico)
    els.sort((a, b) => (a.getBoundingClientRect().width * a.getBoundingClientRect().height) - (b.getBoundingClientRect().width * b.getBoundingClientRect().height));
    const e = els[n]; if (!e) return null;
    const r = e.getBoundingClientRect(); return { x: r.x + r.width / 2, y: r.y + r.height / 2, w: r.width, h: r.height };
  }, { texto, exato, n });
  if (!caixa) return false;
  await p.mouse.click(caixa.x, caixa.y);
  await p.waitForTimeout(2500);
  return true;
};
exports.tocarV = async (p, texto, o = {}) => {
  for (let i = 0; i < 12; i++) {
    const caixa = await p.evaluate(({ texto, exato, n }) => {
      const els = Array.from(document.querySelectorAll('flt-semantics')).filter(e => {
        const t = (e.getAttribute('aria-label') || e.innerText || '').trim();
        return exato ? t === texto : t.includes(texto);
      });
      els.sort((a, b) => (a.getBoundingClientRect().width * a.getBoundingClientRect().height) - (b.getBoundingClientRect().width * b.getBoundingClientRect().height));
      const e = els[n || 0]; if (!e) return null;
      const r = e.getBoundingClientRect(); return { x: r.x + r.width / 2, y: r.y + r.height / 2 };
    }, { texto, exato: !!o.exato, n: o.n || 0 });
    if (!caixa) { await p.mouse.move(206, 500); await p.mouse.wheel(0, 500); await p.waitForTimeout(900); continue; }
    if (caixa.y > 908) { await p.mouse.move(206, 500); await p.mouse.wheel(0, Math.min(600, caixa.y - 500)); await p.waitForTimeout(900); continue; }
    if (caixa.y < 90) { await p.mouse.move(206, 500); await p.mouse.wheel(0, caixa.y - 300); await p.waitForTimeout(900); continue; }
    await p.mouse.click(caixa.x, caixa.y);
    await p.waitForTimeout(o.espera || 3000);
    return true;
  }
  return false;
};
