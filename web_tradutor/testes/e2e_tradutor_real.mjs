// Prova do Tradutor Bora v2 CONTRA O SERVIDOR VERDADEIRO (sem ?simular): Edge Function `ferramentas` + Gemini Live.
// Uso (PowerShell): $env:BILHETE='<32 hex>'; $env:CODIGO='<6 números>'; $env:WAV='<wav>'; node web_tradutor/testes/e2e_tradutor_real.mjs
// O bilhete (?b=) e o código vêm de public.ferramentas_criar_bilhete('link'|'codigo') com a conta de teste.
// O WAV é o microfone falso do Chrome ("Hello. Where is the train station?"). Um navegador de cada vez, sem janela.
import { chromium } from './pw.mjs';
import http from 'node:http';
import fs from 'node:fs';
import path from 'node:path';
import { execSync } from 'node:child_process';

const aqui = path.dirname(new URL(import.meta.url).pathname.replace(/^\/([A-Z]:)/, '$1'));
const site = path.resolve(path.join(aqui, '..', 'site'));
const provas = path.resolve(path.join(aqui, '..', 'replica', 'provas', 'real'));
fs.mkdirSync(provas, { recursive: true });
const { BILHETE = '', CODIGO = '', WAV = '' } = process.env;
if (!/^[0-9a-f]{32}$/.test(BILHETE) || !/^\d{6}$/.test(CODIGO) || !fs.existsSync(WAV)) { console.error('Faltam BILHETE, CODIGO ou WAV'); process.exit(2); }

const tipos = { '.html': 'text/html; charset=utf-8', '.js': 'text/javascript; charset=utf-8', '.css': 'text/css; charset=utf-8', '.json': 'application/json', '.webmanifest': 'application/manifest+json', '.svg': 'image/svg+xml', '.png': 'image/png', '.webp': 'image/webp' };
const srv = http.createServer((q, r) => {
  const p = decodeURIComponent(q.url.split('?')[0]);
  let f = path.join(site, p);
  if (p.endsWith('/')) f = path.join(f, 'index.html');
  if (!f.startsWith(site) || !fs.existsSync(f)) { r.writeHead(404); return r.end(); }
  r.writeHead(200, { 'Content-Type': tipos[path.extname(f)] || 'application/octet-stream', 'Cache-Control': 'no-cache' });
  fs.createReadStream(f).pipe(r);
});
await new Promise((r) => srv.listen(0, '127.0.0.1', r));
const BASE = `http://127.0.0.1:${srv.address().port}/`;

const espera = (ms) => new Promise((r) => setTimeout(r, ms));
function ramLivre() { try { return Number(execSync('powershell -NoProfile -Command "(Get-CimInstance Win32_PerfFormattedData_PerfOS_Memory).AvailableMBytes"').toString().trim()); } catch { return 9999; } }
async function esperarRam() { for (let i = 0; i < 10; i++) { const m = ramLivre(); console.log(`RAM livre: ${m} MB`); if (m >= 900) return; console.log('Pouca RAM: espero 1 minuto'); await espera(60000); } }

const resultado = [];
const nota = (passo, ok, detalhe = '') => { resultado.push({ passo, ok: !!ok, detalhe: String(detalhe) }); console.log(`${ok ? 'PASSOU' : 'FALHOU'} ${passo}${detalhe ? ': ' + detalhe : ''}`); };
const ate = async (fn, ms = 10000) => { const t0 = Date.now(); while (Date.now() - t0 < ms) { try { const v = await fn(); if (v) return v; } catch {} await espera(200); } return false; };

// todas as conversas com o servidor (sem a entrada, que é a "senha" do aparelho)
const conversa = [];
const erros = [];
function vigiar(page, quem) {
  page.on('pageerror', (e) => erros.push(`[${quem}] pageerror: ${e.message}`));
  page.on('console', (m) => { if (m.type() === 'error' && !/fonts\.(googleapis|gstatic)/.test(m.text())) erros.push(`[${quem}] ${m.text()}`); });
  page.on('response', async (resp) => {
    if (!/functions\/v1\/ferramentas/.test(resp.url())) return;
    let pedido = {}; try { pedido = JSON.parse(resp.request().postData() || '{}'); } catch {}
    let corpo = null; try { corpo = await resp.json(); } catch {}
    const limpo = { ...pedido }; delete limpo.entrada; if (limpo.bilhete) limpo.bilhete = limpo.bilhete.slice(0, 4) + '…'; if (limpo.codigo) limpo.codigo = '******';
    const r = corpo ? { ...corpo } : null; if (r?.token) r.token = '(token ' + String(r.token).length + ' car.)'; if (r?.convite) r.convite = { ...r.convite, codigo: '…', link: '…' };
    conversa.push({ quem, t: new Date().toISOString(), status: resp.status(), pedido: limpo, resposta: r });
  });
}

await esperarRam();
const browser = await chromium.launch({ channel: 'chrome', headless: true, args: ['--use-fake-ui-for-media-stream', '--use-fake-device-for-media-stream', `--use-file-for-fake-audio-capture=${WAV}`, '--autoplay-policy=no-user-gesture-required'] });
const falasInit = () => {
  window.__falas = [];
  try { const orig = speechSynthesis.speak.bind(speechSynthesis); speechSynthesis.speak = (u) => { window.__falas.push({ texto: u.text, lang: u.lang }); return orig(u); }; } catch {}
};
let segGemini = 0;
try {
  // ================= contexto 1: vindo do Bora App (?b=) =================
  const ctx = await browser.newContext({ viewport: { width: 390, height: 844 }, deviceScaleFactor: 1, locale: 'pt-PT', permissions: ['microphone'] });
  await ctx.addInitScript(falasInit);
  const page = await ctx.newPage(); vigiar(page, 'b');
  const framesAudio = { n: 0, bytes: 0 }, framesTexto = [];
  page.on('websocket', (ws) => ws.on('framereceived', (f) => {
    const s = typeof f.payload === 'string' ? f.payload : f.payload.toString('utf8');
    if (/inlineData/.test(s)) { framesAudio.n++; framesAudio.bytes += s.length; }
    const m = s.match(/"(inputTranscription|outputTranscription)":\{"text":"([^"]*)"/); if (m) framesTexto.push(m[1] + ': ' + m[2]);
  }));
  const E = () => page.evaluate(() => window.__tradutor.estado());
  const foto = (n) => espera(400).then(() => page.screenshot({ path: path.join(provas, `tradutor-${n}.png`) }));

  await page.goto(BASE + '?b=' + BILHETE, { waitUntil: 'networkidle' });
  const entrouB = await ate(async () => (await E()).ecra === 'conversa', 15000);
  nota('entrar por ?b= (bilhete verdadeiro) e tirar o b do endereço', entrouB && !/[?&]b=/.test(page.url()), page.url());
  const est0 = conversa.find((c) => c.pedido.action === 'entrar_bilhete')?.resposta;
  const nome = await page.textContent('#menu-nome');
  const minTxt = await page.textContent('#modo-minutos');
  nota('ver o nome "Test" e os minutos', /Test/.test(nome) && /min|s$/.test(minTxt), `menu-nome="${nome}" · Voz natural "${minTxt}" · servidor: premium ${est0?.tradutor_premium?.segundos_hoje}/${est0?.tradutor_premium?.limite_segundos} s, poupança ligada=${est0?.tradutor_poupanca?.ligado}`);
  await foto('01-entrou-por-bilhete');

  // ---- Poupança: frase escrita → servidor (traduzir) → ecrã + voz do telemóvel ----
  if ((await E()).modo !== 'poupanca') await page.click('.modo-op[data-modo="poupanca"]');
  await page.click('[data-acao="escrever"][data-lado="minha"]');
  const frase = 'Onde fica a estação de comboios?';
  await page.fill('.escrever[data-lado="minha"] input', frase);
  await page.press('.escrever[data-lado="minha"] input', 'Enter');
  const h1 = await ate(async () => { const h = await page.evaluate(() => window.__tradutor.historico().at(-1)); return h?.traducao || h?.erro ? h : false; }, 20000);
  const noEcra = h1?.traducao ? await page.evaluate((t) => document.querySelector('#falas-outra').innerText.includes(t), h1.traducao) : false;
  const tr = conversa.find((c) => c.pedido.action === 'traduzir');
  nota('Poupança: o servidor traduz e a tradução aparece no ecrã (lado de cima)', !!h1?.traducao && noEcra, `"${frase}" → "${h1?.traducao}" (${h1?.de}→${h1?.para}) · HTTP ${tr?.status}`);
  const falas = await ate(async () => { const f = await page.evaluate(() => window.__falas); return f.some((x) => x.texto === h1?.traducao) ? f : false; }, 5000);
  nota('Poupança: speechSynthesis.speak chamado com a tradução', !!falas, falas ? JSON.stringify(falas.at(-1)) : JSON.stringify(await page.evaluate(() => window.__falas)));
  await foto('02-poupanca-traduziu');

  // ---- Voz natural: Gemini Live com microfone falso ----
  await page.click('.modo-op[data-modo="premium"]');
  await espera(500);
  const tIni = Date.now();
  await page.click('.mic[data-lado="minha"]');
  const pronto = await ate(async () => (await E()).pronto, 20000);
  const tok = conversa.find((c) => c.pedido.action === 'token');
  nota('Voz natural: token do servidor e ligação ao Gemini Live (setupComplete)', !!pronto && tok?.resposta?.ok, `token HTTP ${tok?.status} ok=${tok?.resposta?.ok} modelo=${tok?.resposta?.modelo} restante=${tok?.resposta?.restante_segundos}s motivo=${tok?.resposta?.motivo ?? ''}`);
  await foto('03-voz-natural-ligada');
  const h2 = await ate(async () => {
    const h = await page.evaluate(() => window.__tradutor.historico().filter((x) => x.modo === 'premium' && x.original && x.traducao));
    // espera a frase inteira (a tradução chega aos bocados até ao turnComplete)
    return h.find((x) => /station|train/i.test(x.original) && /esta[cç][aã]o|comboio|trem/i.test(x.traducao)) || false;
  }, 45000) || (await page.evaluate(() => window.__tradutor.historico().filter((x) => x.modo === 'premium').at(-1)));
  const naTela = h2 ? await page.evaluate((t) => document.body.innerText.includes(t.slice(0, 12)), h2.traducao) : false;
  nota('Voz natural: transcrição inglesa e tradução em português no ecrã', !!h2 && /esta[cç][aã]o|comboio|trem/i.test(h2.traducao) && naTela, h2 ? `"${h2.original}" → "${h2.traducao}"` : `frames: ${framesTexto.slice(0, 6).join(' | ')}`);
  nota('Voz natural: voz recebida do Gemini (frames de áudio)', framesAudio.n > 0, `${framesAudio.n} frames, ${Math.round(framesAudio.bytes / 1024)} KB`);
  await foto('04-voz-natural-traduziu');
  // pulso (a página manda a cada 30 s)
  const pul = await ate(async () => conversa.find((c) => c.pedido.action === 'pulso' && c.resposta?.ok), Math.max(1000, 40000 - (Date.now() - tIni)));
  const restUi = (await E()).restante;
  nota('Voz natural: pulso no servidor e minutos a descer', pul && pul.resposta.segundos_hoje > (tok?.resposta?.segundos_hoje ?? 0) && pul.resposta.restante_segundos < tok?.resposta?.restante_segundos, pul ? `pulso de ${pul.pedido.segundos}s → segundos_hoje ${tok?.resposta?.segundos_hoje} → ${pul.resposta.segundos_hoje}, restante ${tok?.resposta?.restante_segundos} → ${pul.resposta.restante_segundos} s (ecrã ${restUi} s)` : 'sem pulso');
  await page.click('.mic[data-lado="minha"]'); // parar
  segGemini += (Date.now() - tIni) / 1000;
  const parou = await ate(async () => !(await E()).premium, 5000);
  await espera(1500);
  nota('Voz natural: parar fecha a ligação', parou, `${Math.round((Date.now() - tIni) / 1000)} s de ligação`);
  await foto('05-voz-natural-parada');

  // ================= contexto 2: entrar por código =================
  const ctx2 = await browser.newContext({ viewport: { width: 390, height: 844 }, deviceScaleFactor: 1, locale: 'pt-PT' });
  const pg2 = await ctx2.newPage(); vigiar(pg2, 'codigo');
  await pg2.goto(BASE, { waitUntil: 'networkidle' });
  await pg2.waitForSelector('#ecra-entrar:not([hidden])', { timeout: 10000 });
  await pg2.screenshot({ path: path.join(provas, 'tradutor-06-entrar.png') });
  await pg2.click('#caixas input >> nth=0');
  await pg2.keyboard.type(CODIGO);
  const entrouC = await ate(async () => (await pg2.evaluate(() => window.__tradutor.estado())).ecra === 'conversa', 15000);
  const ec = conversa.find((c) => c.pedido.action === 'entrar_codigo');
  nota('entrar por código de 6 números noutro contexto', entrouC && ec?.resposta?.ok, `HTTP ${ec?.status} ok=${ec?.resposta?.ok} nome=${ec?.resposta?.nome} ${ec?.resposta?.motivo ?? ''}`);
  await espera(400); await pg2.screenshot({ path: path.join(provas, 'tradutor-07-entrou-por-codigo.png') });
  // sair (nos dois contextos)
  for (const [pg, q] of [[pg2, 'codigo'], [page, 'b']]) {
    await pg.click('[data-acao="menu"]'); await pg.waitForSelector('#dlg-menu[open]');
    if (q === 'codigo') { await espera(300); await pg.screenshot({ path: path.join(provas, 'tradutor-08-menu.png') }); }
    await pg.click('#dlg-menu [data-acao="sair"]');
    const saiu = await ate(async () => (await pg.evaluate(() => window.__tradutor.estado())).ecra === 'entrar', 8000);
    const s = conversa.filter((c) => c.quem === q && c.pedido.action === 'sair').at(-1);
    nota(`sair (${q === 'b' ? 'contexto do bilhete' : 'contexto do código'}) volta à entrada e o servidor revoga`, saiu && s?.resposta?.ok, `HTTP ${s?.status} ${JSON.stringify(s?.resposta)}`);
  }
  // depois de sair, a entrada antiga já não serve
  const depois = await page.evaluate(async () => { const r = await fetch('https://ojykpzwqrtusfeakzrna.supabase.co/functions/v1/ferramentas', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ action: 'estado', entrada: localStorage.getItem('bora-entrada') }) }); return r.json(); });
  nota('depois de sair, o servidor responde sem_conta', depois?.ok === false && depois?.motivo === 'sem_conta', JSON.stringify(depois));
  await page.screenshot({ path: path.join(provas, 'tradutor-09-saiu.png') });
} catch (err) {
  nota('erro inesperado', false, String(err.stack || err.message).split('\n').slice(0, 3).join(' | '));
} finally {
  nota('consola sem erros', !erros.length, erros.slice(0, 6).join(' | ') || 'zero erros');
  await browser.close();
  srv.close();
}
fs.writeFileSync(path.join(provas, 'resultado-real.json'), JSON.stringify({ quando: new Date().toISOString(), segundos_gemini: Math.round(segGemini), resultado, conversa }, null, 2));
const falhas = resultado.filter((r) => !r.ok);
console.log(`\n${resultado.length - falhas.length}/${resultado.length} passaram · Gemini Live ${Math.round(segGemini)} s`);
process.exit(falhas.length ? 1 : 0);
