// Prova da Professora Bora v2 CONTRA O SERVIDOR VERDADEIRO (sem ?simular): Edge Function `ferramentas` + Gemini Live.
// Uso (PowerShell): $env:CODIGO1='<6 números>'; $env:CODIGO2_FICHEIRO='<ficheiro onde se escreve o 2.º código>'; $env:WAV='<wav>'; node web_professora/testes/e2e_professora_real.mjs
// Códigos de public.ferramentas_criar_bilhete('codigo') com a conta de teste. WAV = microfone falso do Chrome
// ("Hello. My name is Danilo. Nice to meet you."). Aula curta (≤90 s). No fim, WebKit 360x640 só até ao ecrã de entrada.
import { createRequire } from 'node:module';
import { execSync } from 'node:child_process';
import http from 'node:http';
import fs from 'node:fs';
import path from 'node:path';

const aqui = path.dirname(new URL(import.meta.url).pathname.replace(/^\/([A-Z]:)/, '$1'));
const site = path.resolve(path.join(aqui, '..', 'site'));
const provas = path.resolve(path.join(aqui, '..', 'replica', 'provas', 'real'));
fs.mkdirSync(provas, { recursive: true });
// Cada código novo anula o anterior da mesma conta: o CODIGO2 só pode ser criado depois de o 1.º ser usado.
// Por isso o teste escreve "ESPERO CODIGO2" e lê-o do ficheiro CODIGO2_FICHEIRO (até 5 min).
const { CODIGO1 = '', CODIGO2_FICHEIRO = '', WAV = '' } = process.env;
if (!/^\d{6}$/.test(CODIGO1) || !CODIGO2_FICHEIRO || !fs.existsSync(WAV)) { console.error('Faltam CODIGO1, CODIGO2_FICHEIRO ou WAV'); process.exit(2); }
async function lerCodigo2() {
  console.log('ESPERO CODIGO2 em ' + CODIGO2_FICHEIRO);
  for (let i = 0; i < 300; i++) { try { const c = fs.readFileSync(CODIGO2_FICHEIRO, 'utf8').trim(); if (/^\d{6}$/.test(c)) return c; } catch {} await espera(1000); }
  throw new Error('CODIGO2 não chegou');
}

function carregarPlaywright() {
  for (const s of [process.cwd(), 'C:/Users/danil/AppData/Roaming/npm/node_modules', 'C:/BoraLocal/projetosflutter/partsflow_demo']) { try { return createRequire(path.join(s, 'x.js'))('playwright'); } catch {} }
  throw new Error('playwright não encontrado');
}
const { chromium, webkit } = carregarPlaywright();
const espera = (ms) => new Promise((r) => setTimeout(r, ms));
function ramLivre() { try { return Number(execSync('powershell -NoProfile -Command "(Get-CimInstance Win32_PerfFormattedData_PerfOS_Memory).AvailableMBytes"').toString().trim()); } catch { return 9999; } }
async function esperarRam() { for (let i = 0; i < 10; i++) { const m = ramLivre(); console.log(`RAM livre: ${m} MB`); if (m >= 900) return; console.log('Pouca RAM: espero 1 minuto'); await espera(60000); } }

const tipos = { '.html': 'text/html; charset=utf-8', '.js': 'text/javascript; charset=utf-8', '.css': 'text/css; charset=utf-8', '.json': 'application/json', '.webmanifest': 'application/manifest+json', '.svg': 'image/svg+xml', '.png': 'image/png', '.webp': 'image/webp' };
const srv = http.createServer((q, r) => {
  let f = path.join(site, decodeURIComponent(q.url.split('?')[0]));
  if (q.url.split('?')[0] === '/') f = path.join(site, 'index.html');
  if (!f.startsWith(site) || !fs.existsSync(f) || fs.statSync(f).isDirectory()) { r.writeHead(404); return r.end(); }
  r.writeHead(200, { 'Content-Type': tipos[path.extname(f)] || 'application/octet-stream', 'Cache-Control': 'no-cache' }); fs.createReadStream(f).pipe(r);
});
await new Promise((r) => srv.listen(0, '127.0.0.1', r));
const BASE = `http://127.0.0.1:${srv.address().port}/`;

const resultado = [];
const nota = (passo, ok, detalhe = '') => { resultado.push({ passo, ok: !!ok, detalhe: String(detalhe) }); console.log(`${ok ? 'PASSOU' : 'FALHOU'} ${passo}${detalhe ? ': ' + detalhe : ''}`); };
const ate = async (fn, ms = 10000) => { const t0 = Date.now(); while (Date.now() - t0 < ms) { try { const v = await fn(); if (v) return v; } catch {} await espera(200); } return false; };
const conversa = [], erros = [];
function vigiar(page, quem) {
  page.on('pageerror', (e) => erros.push(`[${quem}] pageerror: ${e.message}`));
  page.on('console', (m) => { if (m.type() === 'error' && !/fonts\.(googleapis|gstatic)/.test(m.text())) erros.push(`[${quem}] ${m.text()}`); });
  page.on('response', async (resp) => {
    if (!/functions\/v1\/ferramentas/.test(resp.url())) return;
    let pedido = {}; try { pedido = JSON.parse(resp.request().postData() || '{}'); } catch {}
    let corpo = null; try { corpo = await resp.json(); } catch {}
    const limpo = { action: pedido.action, ferramenta: pedido.ferramenta, segundos: pedido.segundos };
    const r = corpo ? { ...corpo } : null; if (r?.token) r.token = '(token)'; if (r?.convite) r.convite = '…'; if (r?.dados) r.dados = { lingua: r.dados.lingua, atualizado_em: r.dados.atualizado_em };
    conversa.push({ quem, t: new Date().toISOString(), status: resp.status(), pedido: limpo, resposta: r });
  });
}
const P = (page) => ({
  tela: () => page.evaluate(() => window.__professora.tela()),
  dados: () => page.evaluate(() => window.__professora.dados()),
  est: () => page.evaluate(() => window.__professora.estado()),
  log: () => page.evaluate(() => window.__professora.log()),
});
async function entrarCodigo(page, codigo) {
  await page.waitForSelector('section.ec-entrada');
  await page.click('[data-a=eCodigo]');
  for (const k of codigo) await page.click(`#teclado [data-v="${k}"]`);
}
const progressoServidor = (page) => page.evaluate(async () => {
  const r = await fetch('https://ojykpzwqrtusfeakzrna.supabase.co/functions/v1/ferramentas', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ action: 'progresso_ler', entrada: localStorage.getItem('bora-entrada'), ferramenta: 'professora' }) });
  const j = await r.json();
  return { ok: j.ok, atualizado_em: j.dados?.atualizado_em, lingua: j.dados?.lingua, prof: j.dados?.prof, aulas: j.dados?.cursos?.en?.aulas, frases: j.dados?.cursos?.en?.frases?.length, dias: j.dados?.dias?.length };
});

let segGemini = 0;
await esperarRam();
const browser = await chromium.launch({ channel: 'chrome', headless: true, args: ['--use-fake-ui-for-media-stream', '--use-fake-device-for-media-stream', `--use-file-for-fake-audio-capture=${WAV}`, '--autoplay-policy=no-user-gesture-required'] });
try {
  const ctx = await browser.newContext({ viewport: { width: 390, height: 844 }, deviceScaleFactor: 1, locale: 'pt-PT', permissions: ['microphone'] });
  const page = await ctx.newPage(); vigiar(page, 'c1'); const p = P(page);
  const audio = { n: 0, bytes: 0 };
  page.on('websocket', (ws) => ws.on('framereceived', (f) => { const s = typeof f.payload === 'string' ? f.payload : f.payload.toString('utf8'); if (/inlineData/.test(s)) { audio.n++; audio.bytes += s.length; } }));
  const foto = (n) => espera(400).then(() => page.screenshot({ path: path.join(provas, `professora-${n}.png`) }));

  await page.goto(BASE);
  await foto('01-entrada');
  await entrarCodigo(page, CODIGO1);
  const t1 = await ate(async () => ['linguas', 'inicio'].includes(await p.tela()) && (await p.tela()), 15000);
  const ec = conversa.find((c) => c.pedido.action === 'entrar_codigo');
  nota('entrar por código (servidor verdadeiro)', !!t1 && ec?.resposta?.ok, `HTTP ${ec?.status} ok=${ec?.resposta?.ok} nome=${ec?.resposta?.nome} professora ${ec?.resposta?.professora?.segundos_hoje}/${ec?.resposta?.professora?.limite_segundos} s · tela=${t1}`);
  await foto('02-depois-de-entrar');
  if (t1 === 'inicio') { await page.click('[data-a=linguas]'); await ate(async () => (await p.tela()) === 'linguas'); }
  await page.click('[data-a=lingua][data-v=en]');
  const t2 = await ate(async () => ['profs', 'inicio'].includes(await p.tela()) && (await p.tela()), 8000);
  if (t2 === 'profs') { await page.click('[data-a=prof][data-v=sol]'); await page.click('#bOnb'); }
  const noInicio = await ate(async () => (await p.tela()) === 'inicio', 8000);
  const d0 = await p.dados();
  nota('escolher inglês', noInicio && d0.lingua === 'en', `tela=${await p.tela()} lingua=${d0.lingua} prof=${d0.prof}`);
  const anel = (await page.locator('#anelI b').innerText()).replace(/\s+/g, ' ');
  await foto('03-inicio-ingles');

  // ---- aula a sério com o Gemini Live ----
  const tIni = Date.now();
  await page.click('.falar');
  const pronto = await ate(async () => (await p.est()).pronto, 20000);
  const tok = conversa.find((c) => c.pedido.action === 'token');
  nota('aula: token do servidor e ligação ao Gemini Live', !!pronto && tok?.resposta?.ok, `HTTP ${tok?.status} ok=${tok?.resposta?.ok} modelo=${tok?.resposta?.modelo} restante=${tok?.resposta?.restante_segundos}s anel antes="${anel}" ${tok?.resposta?.motivo ?? ''}`);
  const falou = await ate(async () => audio.n > 0 && (await p.log()).some((l) => l.quem === 'prof' && l.txt.trim().length > 5), 25000);
  await foto('04-aula-professora-fala');
  const lg1 = await p.log();
  nota('aula: a professora fala (áudio recebido e transcrição dela)', !!falou, `${audio.n} frames de áudio (${Math.round(audio.bytes / 1024)} KB) · "${(lg1.find((l) => l.quem === 'prof')?.txt || '').trim().slice(0, 160)}"`);
  const ouviu = await ate(async () => (await p.log()).find((l) => l.quem === 'aluno' && /danilo|name|nice|hello/i.test(l.txt)), Math.max(5000, 60000 - (Date.now() - tIni)));
  await foto('05-aula-aluno-falou');
  nota('aula: o Gemini ouve o microfone (transcrição do aluno)', !!ouviu, ouviu ? `"${ouviu.txt.trim().slice(0, 120)}"` : JSON.stringify((await p.log()).map((l) => l.quem + ': ' + l.txt.slice(0, 60))));
  await espera(3000); // deixa a professora responder um pouco
  // parar: pede resumo + save_progress; se demorar, segundo toque fecha já (aula ≤90 s)
  await page.click('#btnMic');
  let parou = await ate(async () => !(await p.est()).ligado, Math.max(3000, 85000 - (Date.now() - tIni)));
  if (!parou) { await page.click('#btnMic'); parou = await ate(async () => !(await p.est()).ligado, 5000); }
  segGemini += (Date.now() - tIni) / 1000;
  const lg = await p.log();
  fs.writeFileSync(path.join(provas, 'professora-transcricao.json'), JSON.stringify(lg, null, 2));
  nota('aula: parar fecha a ligação', parou, `${Math.round((Date.now() - tIni) / 1000)} s de aula · ${lg.length} falas · ${audio.n} frames de áudio`);
  await foto('06-aula-parada');
  const pulsos = conversa.filter((c) => c.pedido.action === 'pulso');
  nota('aula: pulso conta os minutos no servidor', pulsos.some((x) => x.resposta?.ok && x.resposta.segundos_hoje > (tok?.resposta?.segundos_hoje ?? 0)), pulsos.map((x) => `${x.pedido.segundos}s→hoje ${x.resposta?.segundos_hoje}`).join(', '));

  // ---- progresso guardado no servidor ----
  await espera(3000);
  const dLocal = await p.dados();
  const s1 = await ate(async () => { const s = await progressoServidor(page); return s.ok && s.atualizado_em === dLocal.atualizado_em ? s : false; }, 10000) || await progressoServidor(page);
  nota('progresso guardado no servidor igual ao do aparelho', s1.ok && s1.atualizado_em === dLocal.atualizado_em && s1.lingua === 'en', `servidor ${JSON.stringify(s1)} · aparelho atualizado_em=${dLocal.atualizado_em} aulas=${dLocal.cursos.en.aulas} frases=${dLocal.cursos.en.frases.length}`);

  // ---- outro contexto, outro código: o mesmo progresso ----
  const ctx2 = await browser.newContext({ viewport: { width: 390, height: 844 }, deviceScaleFactor: 1, locale: 'pt-PT' });
  const pg2 = await ctx2.newPage(); vigiar(pg2, 'c2'); const p2 = P(pg2);
  await pg2.goto(BASE);
  await entrarCodigo(pg2, await lerCodigo2());
  const t3 = await ate(async () => (await p2.tela()) === 'inicio' && (await p2.dados()).lingua === 'en', 15000);
  const s2 = await progressoServidor(pg2);
  const d2 = await p2.dados();
  nota('outro aparelho (outro código): progresso_ler mostra o mesmo', t3 && s2.ok && s2.atualizado_em === s1.atualizado_em && d2.atualizado_em === s1.atualizado_em, `servidor ${JSON.stringify(s2)} · aparelho 2 lingua=${d2.lingua} atualizado_em=${d2.atualizado_em}`);
  await espera(400); await pg2.screenshot({ path: path.join(provas, 'professora-07-outro-aparelho.png') });
  // sair nos dois
  for (const [pg, pp, q] of [[pg2, p2, 'c2'], [page, p, 'c1']]) {
    if ((await pp.tela()) !== 'inicio') { await pg.click('#aSair').catch(() => {}); await ate(async () => (await pp.tela()) === 'inicio', 5000); }
    await pg.click('[data-a=defs]'); await ate(async () => (await pp.tela()) === 'defs');
    await pg.click('[data-a=sair]'); await pg.waitForSelector('.veu');
    await pg.click('[data-a=sairSim]');
    const saiu = await ate(async () => (await pp.tela()) === 'entrada' && !(await pg.evaluate(() => localStorage.getItem('bora-entrada'))), 8000);
    const s = conversa.filter((c) => c.quem === q && c.pedido.action === 'sair').at(-1);
    nota(`sair (${q}) volta à entrada e o servidor revoga`, saiu && s?.resposta?.ok, `HTTP ${s?.status} ${JSON.stringify(s?.resposta)}`);
  }
} catch (err) {
  nota('erro inesperado (chrome)', false, String(err.stack || err.message).split('\n').slice(0, 3).join(' | '));
} finally { await browser.close(); }

// ---- WebKit 360x640, só até ao ecrã de entrada ----
let temWebkit = false; try { temWebkit = fs.existsSync(webkit.executablePath()); } catch {}
if (temWebkit) {
  await esperarRam();
  const wb = await webkit.launch({ headless: true });
  try {
    const ctx = await wb.newContext({ viewport: { width: 360, height: 640 }, deviceScaleFactor: 1, isMobile: true, hasTouch: true, locale: 'pt-PT', userAgent: 'Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1' });
    const pg = await ctx.newPage(); vigiar(pg, 'webkit');
    await pg.goto(BASE);
    await pg.waitForSelector('section.ec-entrada', { timeout: 10000 });
    await espera(400);
    const cortes = await pg.evaluate(() => { const W = innerWidth, m = []; for (const el of document.querySelectorAll('section.ec *')) { const b = el.getBoundingClientRect(); if (b.width && (b.right > W + 1 || b.left < -1)) m.push(el.tagName); } if (document.scrollingElement.scrollWidth > W + 1) m.push('scroll horizontal'); return m.slice(0, 5); });
    await pg.screenshot({ path: path.join(provas, 'professora-webkit-360x640-entrada.png') });
    nota('WebKit 360x640: ecrã de entrada sem cortes', !cortes.length, cortes.join(',') || `${await pg.locator('.grande').count()} botões grandes`);
  } catch (e) { nota('WebKit', false, String(e.message).split('\n')[0]); } finally { await wb.close(); }
} else console.log('WebKit não instalado: saltado');

nota('consola sem erros', !erros.length, erros.slice(0, 6).join(' | ') || 'zero erros');
srv.close();
fs.writeFileSync(path.join(provas, 'resultado-real.json'), JSON.stringify({ quando: new Date().toISOString(), segundos_gemini: Math.round(segGemini), resultado, conversa }, null, 2));
const falhas = resultado.filter((r) => !r.ok);
console.log(`\n${resultado.length - falhas.length}/${resultado.length} passaram · Gemini Live ${Math.round(segGemini)} s`);
process.exit(falhas.length ? 1 : 0);
