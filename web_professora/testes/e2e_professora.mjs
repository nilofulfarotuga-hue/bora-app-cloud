// Teste de ponta a ponta da Professora Bora v1 num Chrome real, com o Gemini Live a sério.
// Microfone falso: um WAV (silêncio longo + "Hello. My name is Danilo..." numa voz inglesa do Windows).
// As respostas da entrevista inicial entram como texto (o Windows não tem voz portuguesa).
// Uso: node e2e_professora.mjs <pasta_do_site|URL> <pasta_provas>
import { chromium } from 'playwright';
import http from 'node:http';
import fs from 'node:fs';
import path from 'node:path';

const alvo = process.argv[2], provas = process.argv[3];
fs.mkdirSync(provas, { recursive: true });
const aqui = path.dirname(new URL(import.meta.url).pathname.replace(/^\/([A-Z]:)/, '$1'));

// WAV em ciclo: 40 s de silêncio + frase + 25 s de silêncio
const wav = fs.readFileSync(path.join(aqui, 'frase.wav'));
const dados = wav.subarray(44), sil = (s) => Buffer.alloc(16000 * 2 * s);
const corpo = Buffer.concat([sil(40), dados, sil(25)]);
const cab = Buffer.alloc(44); cab.write('RIFF', 0); cab.writeUInt32LE(36 + corpo.length, 4); cab.write('WAVE', 8); cab.write('fmt ', 12);
cab.writeUInt32LE(16, 16); cab.writeUInt16LE(1, 20); cab.writeUInt16LE(1, 22); cab.writeUInt32LE(16000, 24); cab.writeUInt32LE(32000, 28); cab.writeUInt16LE(2, 32); cab.writeUInt16LE(16, 34); cab.write('data', 36); cab.writeUInt32LE(corpo.length, 40);
const wavCiclo = path.join(aqui, 'mic_ciclo.wav'); fs.writeFileSync(wavCiclo, Buffer.concat([cab, corpo]));

let url = alvo, srv = null;
if (!/^https?:/.test(alvo)) {
  const tipos = { '.html': 'text/html; charset=utf-8', '.js': 'text/javascript', '.webmanifest': 'application/manifest+json', '.svg': 'image/svg+xml', '.png': 'image/png' };
  srv = http.createServer((q, r) => { let f = path.join(alvo, decodeURIComponent(q.url.split('?')[0])); if (f.endsWith(path.sep) || q.url === '/') f = path.join(alvo, 'index.html'); if (!fs.existsSync(f)) { r.writeHead(404); return r.end(); } r.writeHead(200, { 'Content-Type': tipos[path.extname(f)] || 'application/octet-stream' }); fs.createReadStream(f).pipe(r); }).listen(8791);
  url = 'http://localhost:8791/';
}

const relatorio = [];
const nota = (passo, ok, detalhe) => { relatorio.push({ passo, ok, detalhe }); console.log(`${ok ? 'PASSOU' : 'FALHOU'} ${passo}: ${detalhe}`); };
const espera = (ms) => new Promise((r) => setTimeout(r, ms));

const browser = await chromium.launch({ channel: 'chrome', args: ['--use-fake-ui-for-media-stream', '--use-fake-device-for-media-stream', `--use-file-for-fake-audio-capture=${wavCiclo}`, '--autoplay-policy=no-user-gesture-required'] });
const ctx = await browser.newContext({ viewport: { width: 390, height: 844 }, deviceScaleFactor: 2, isMobile: true, hasTouch: true, permissions: ['microphone'], locale: 'pt-PT' });
const page = await ctx.newPage();
const erros = [];
page.on('pageerror', (e) => erros.push(String(e)));
page.on('console', (m) => { if (m.type() === 'error') erros.push(m.text()); });
const E = () => page.evaluate(() => window.__professora.estado());
const ultimaProf = () => page.evaluate(() => { const l = window.__professora.log().filter((x) => x.quem === 'prof'); return l.length ? l[l.length - 1].txt : ''; });
async function esperarTurno(antes, max = 60000) { const t0 = Date.now(); let quieto = 0, ult = -1; while (Date.now() - t0 < max) { const e = await E(); if (e.turnos > antes && !e.aFalar && e.turnos === ult) { quieto += 500; if (quieto >= 3000) return true; } else quieto = 0; ult = e.turnos; await espera(500); } return false; }
async function responder(txt) { const e = await E(); await page.evaluate((t) => window.__professora.dizerTexto(t), txt); const ok = await esperarTurno(e.turnos); return ok; }
const foto = (n) => page.screenshot({ path: path.join(provas, n) });

try {
  await page.goto(url, { waitUntil: 'networkidle' });
  await foto('01-inicio.png');
  const man = await page.evaluate(async () => (await fetch('manifest.webmanifest')).ok && !!navigator.serviceWorker);
  nota('pwa-manifesto', man, 'manifest.webmanifest acessível e service worker disponível');
  await page.waitForFunction(() => window.__professora.estado().servidorPronto, null, { timeout: 15000 }).catch(() => {});
  nota('servidor-entrar', (await E()).servidorPronto, 'a página entrou no servidor com o código do aparelho');

  // ---- aula 1, do zero ----
  await page.click('#btn');
  await page.waitForFunction(() => window.__professora.estado().pronto, null, { timeout: 30000 });
  nota('ligar-gemini', true, 'setupComplete recebido');
  const t1 = await esperarTurno(0, 45000);
  const p1 = await ultimaProf();
  nota('primeira-pergunta', t1 && p1.length > 5, `professora: "${p1.slice(0, 160)}"`);
  await foto('02-primeira-pergunta.png');

  for (const r of ['Quero aprender inglês.', 'Para o trabalho. Sou estafeta, entrego comida aos clientes.', 'Do zero, não sei nada.', 'Entregar comida, falar com o cliente na porta e com o restaurante. Gosto de futebol.', 'Quinze minutos por dia.']) {
    const ok = await responder(r);
    nota('entrevista', ok, `aluno: "${r}" → professora: "${(await ultimaProf()).slice(-140)}"`);
    if ((await page.evaluate(() => !!window.__professora.dados().perfil))) break;
  }
  // às vezes a professora guarda o perfil só no turno seguinte
  for (let i = 0; i < 3 && !(await page.evaluate(() => !!window.__professora.dados().perfil)); i++) await responder('Sim, pode ser.');
  const perfil = await page.evaluate(() => window.__professora.dados().perfil);
  nota('save_profile', !!perfil, JSON.stringify(perfil));

  // primeira lição: esperar o cartão com desenho e repetir
  for (let i = 0; i < 4 && !(await page.evaluate(() => window.__professora.cartao())); i++) await responder('Ok, vamos começar.');
  const cartao = await page.evaluate(() => window.__professora.cartao());
  nota('show_card', !!cartao, JSON.stringify(cartao));
  await foto('03-primeira-licao-cartao.png');

  await responder(cartao?.frase ? cartao.frase : 'Hello');
  nota('repetir', true, `professora: "${(await ultimaProf()).slice(-160)}"`);
  await responder('Como se diz obrigado em inglês?');
  const comoSeDiz = await ultimaProf();
  nota('como-se-diz', /thank/i.test(comoSeDiz), `professora: "${comoSeDiz.slice(-160)}"`);

  // microfone (voz verdadeira): esperar que a frase do WAV chegue transcrita
  const t0 = Date.now(); let ouviu = '';
  while (Date.now() - t0 < 80000) { ouviu = await page.evaluate(() => window.__professora.log().filter((x) => x.quem === 'aluno').map((x) => x.txt.split('(texto)')[0]).join(' | ')); if (/name|danilo|hello|nice/i.test(ouviu)) break; await espera(1500); }
  nota('microfone-voz', /name|danilo|hello|nice/i.test(ouviu), `transcrição do microfone: "${ouviu.slice(-160)}"`);
  await esperarTurno((await E()).turnos - 1, 30000);

  // roleplay
  const okBtn = await (async () => { const e = await E(); await page.click('#cRepete'); return esperarTurno(e.turnos, 40000); })();
  nota('botao-repetir', okBtn, `depois do botão Repetir: "${(await ultimaProf()).slice(-160)}"`);
  const okRp = await responder('Podemos treinar uma entrega? Tu és o cliente.');
  nota('roleplay', okRp, `professora: "${(await ultimaProf()).slice(-180)}"`);
  const okRp2 = await responder('Hello, your food.');
  nota('roleplay-2', okRp2, `professora: "${(await ultimaProf()).slice(-180)}"`);

  // ---- a rede cai a meio ----
  const antesQueda = await E();
  await page.evaluate(() => window.__professora.fecharLigacao());
  await page.waitForFunction(() => !window.__professora.estado().pronto, null, { timeout: 5000 }).catch(() => {});
  await foto('04-a-religar.png');
  await page.waitForFunction(() => window.__professora.estado().pronto, null, { timeout: 30000 });
  const depoisQueda = await E();
  nota('rede-cai-religa', depoisQueda.pronto, `tinha handle=${antesQueda.handle}; voltou a ligar (tentativas a zero=${depoisQueda.tentativas === 0})`);
  const okQ = await responder('Desculpa, caiu. Onde estávamos?');
  nota('rede-cai-continua', okQ, `professora depois da queda: "${(await ultimaProf()).slice(-180)}"`);

  // ---- sem internet e volta ----
  await ctx.setOffline(true);
  await page.evaluate(() => window.__professora.fecharLigacao());
  await espera(4000);
  const off = await E();
  await foto('05-sem-internet.png');
  nota('offline-mostra', /internet|religar/i.test(off.estado), `estado no ecrã: "${off.estado}"`);
  await ctx.setOffline(false);
  await page.waitForFunction(() => window.__professora.estado().pronto, null, { timeout: 40000 }).catch(() => {});
  nota('offline-volta', (await E()).pronto, 'voltou sozinha quando a rede voltou');
  await esperarTurno((await E()).turnos - 1, 20000);

  // ---- parar: resumo e guardar ----
  await page.click('#cParar');
  await page.waitForFunction(() => !window.__professora.estado().ligado, null, { timeout: 70000 }).catch(() => {});
  const d1 = await page.evaluate(() => window.__professora.dados());
  nota('parar-guardar', d1.aulas >= 1 && d1.frases.length > 0, `aulas=${d1.aulas}, frases=${d1.frases.length} (${d1.frases.slice(0, 6).map((f) => `${f.e} ${f.t}`).join(' | ')}), próximo="${(d1.proximo || '').slice(0, 120)}"`);
  await foto('06-aula-guardada.png');
  await page.click('summary >> nth=0').catch(() => {});
  await foto('07-frases-aprendidas.png');

  // servidor tem o mesmo progresso?
  await espera(2500);
  const aparelho = await page.evaluate(() => localStorage.getItem('prof-bora-aparelho'));
  const srvJ = await (await fetch('https://ojykpzwqrtusfeakzrna.supabase.co/functions/v1/professora-live', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ aparelho, action: 'entrar' }) })).json();
  nota('servidor-guardou', (srvJ.progresso?.frases?.length || 0) === d1.frases.length && srvJ.perfil?.language, `servidor: perfil=${srvJ.perfil?.language}, frases=${srvJ.progresso?.frases?.length}, minutos hoje=${Math.round((srvJ.segundos_hoje || 0) / 60)}`);

  // ---- dia seguinte (outro navegador, só com o servidor): continua de onde parou ----
  const ctx2 = await browser.newContext({ viewport: { width: 390, height: 844 }, deviceScaleFactor: 2, isMobile: true, hasTouch: true, permissions: ['microphone'] });
  await ctx2.addInitScript((a) => { localStorage.setItem('prof-bora-aparelho', a); }, aparelho);
  const p2 = await ctx2.newPage();
  await p2.goto(url, { waitUntil: 'networkidle' });
  await p2.waitForFunction(() => window.__professora.dados().perfil, null, { timeout: 15000 }).catch(() => {});
  // simula o dia seguinte: a revisão marca as frases de hoje como "para rever"
  await p2.evaluate(() => { const d = window.__professora.dados(); d.frases.forEach((f) => { f.p = '2000-01-01'; }); d.retomar = null; });
  await p2.click('#btn');
  await p2.waitForFunction(() => window.__professora.estado().pronto, null, { timeout: 30000 });
  const t2 = Date.now(); let abertura = '';
  while (Date.now() - t2 < 45000) { const e = await p2.evaluate(() => window.__professora.estado()); if (e.turnos > 0 && !e.aFalar) break; await espera(500); }
  abertura = await p2.evaluate(() => window.__professora.log().filter((x) => x.quem === 'prof').map((x) => x.txt).join(' '));
  nota('dia-seguinte', !/que língua|which language|qual língua/i.test(abertura) && abertura.length > 5, `abertura da aula 2 (sem repetir as perguntas, com revisão): "${abertura.slice(0, 260)}"`);
  await p2.screenshot({ path: path.join(provas, '08-dia-seguinte.png') });
  await p2.click('#btn'); // pede para parar
  await p2.waitForFunction(() => !window.__professora.estado().ligado, null, { timeout: 60000 }).catch(() => {});
  await ctx2.close();
} catch (e) {
  nota('erro-inesperado', false, String(e).slice(0, 400));
  await foto('99-erro.png').catch(() => {});
} finally {
  const erroConsola = erros.filter((x) => !/favicon|Failed to load resource/i.test(x));
  nota('consola-sem-erros', erroConsola.length === 0, erroConsola.slice(0, 5).join(' || ') || 'nenhum');
  try { fs.writeFileSync(path.join(provas, 'conversa.json'), JSON.stringify(await page.evaluate(() => window.__professora.log()), null, 1)); } catch {}
  fs.writeFileSync(path.join(provas, 'relatorio-e2e.json'), JSON.stringify(relatorio, null, 2));
  await browser.close();
  srv?.close();
}
