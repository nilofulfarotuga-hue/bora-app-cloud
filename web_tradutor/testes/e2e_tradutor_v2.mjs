// Teste de ponta a ponta do Tradutor Bora v2 contra um servidor local estático, com o servidor imitado (?simular=1).
// Uso: node e2e_tradutor_v2.mjs [pasta_do_site] [pasta_provas]
// Corre no Chrome (channel:'chrome') e, se existir, no WebKit (motor do Safari). Um navegador de cada vez, sem janela.
import { chromium, webkit } from './pw.mjs';
import http from 'node:http';
import fs from 'node:fs';
import path from 'node:path';
import { execSync } from 'node:child_process';

const aqui = path.dirname(new URL(import.meta.url).pathname.replace(/^\/([A-Z]:)/, '$1'));
const site = path.resolve(process.argv[2] || path.join(aqui, '..', 'site'));
const provas = path.resolve(process.argv[3] || path.join(aqui, '..', 'replica', 'provas', 'v2'));
fs.mkdirSync(provas, { recursive: true });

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
let navAtual = '';
const nota = (passo, ok, detalhe = '') => { resultado.push({ nav: navAtual, passo, ok: !!ok, detalhe }); console.log(`${ok ? 'PASSOU' : 'FALHOU'} [${navAtual}] ${passo}${detalhe ? ': ' + detalhe : ''}`); };

async function abrirPremiumSemMinutos(page) {
  await page.waitForSelector('#ecra-conversa:not([hidden])');
  if (await page.$('#dlg-saidas[open]')) return;
  await page.click('.modo-op[data-modo="poupanca"]').catch(() => {});
  await page.click('.modo-op[data-modo="premium"]');
  await page.waitForSelector('#dlg-saidas[open]', { timeout: 5000 });
}

async function correr(tipo, nome, completo) {
  navAtual = nome;
  await esperarRam();
  let browser;
  try { browser = await tipo.launch(tipo === chromium ? { channel: 'chrome', headless: true } : { headless: true }); }
  catch (e) { nota('abrir navegador', false, String(e.message).split('\n')[0]); return; }
  const ctx = await browser.newContext({ viewport: { width: 390, height: 844 }, deviceScaleFactor: 2, isMobile: tipo === chromium, hasTouch: true, locale: 'pt-PT', ...(tipo === chromium ? { permissions: ['clipboard-read', 'clipboard-write'] } : {}) });
  const page = await ctx.newPage();
  const erros = [];
  page.on('pageerror', (e) => erros.push('pageerror: ' + e.message));
  page.on('console', (m) => { if (m.type() === 'error') erros.push(m.text()); });
  const E = () => page.evaluate(() => window.__tradutor.estado());
  const foto = async (n) => { await espera(450); return page.screenshot({ path: path.join(provas, `${nome}-${n}.png`) }); };
  try {
    // ---- entrar por código ----
    await page.goto(BASE + '?simular=1', { waitUntil: 'networkidle' });
    await page.waitForSelector('#ecra-entrar:not([hidden])', { timeout: 8000 });
    nota('ecrã de entrada aparece sem conta', true);
    await foto('01-entrar');
    await page.click('#caixas input >> nth=0');
    await page.keyboard.type('111111');
    await page.waitForFunction(() => document.querySelector('#codigo-erro').textContent.length > 0, null, { timeout: 5000 });
    nota('código errado mostra erro', /errado/i.test(await page.textContent('#codigo-erro')), await page.textContent('#codigo-erro'));
    await page.click('#caixas input >> nth=0');
    await page.keyboard.type('123456');
    await page.waitForSelector('#ecra-conversa:not([hidden])', { timeout: 8000 });
    nota('entrar com código 123456', (await E()).ecra === 'conversa');
    await espera(300);
    await foto('02-conversa-vazia');

    // ---- trocar modo ----
    await page.click('.modo-op[data-modo="premium"]');
    const m1 = (await E()).modo;
    const minTxt = await page.textContent('#modo-minutos');
    await page.click('.modo-op[data-modo="poupanca"]');
    const m2 = (await E()).modo;
    nota('trocar modo Poupança ↔ Voz natural', m1 === 'premium' && m2 === 'poupanca', `premium mostra "${minTxt}"`);

    // ---- línguas manuais e trocar ----
    await page.click('.chip-lingua[data-lado="outra"]');
    await page.waitForSelector('#dlg-linguas[open]');
    await page.fill('#linguas-procurar', 'fran');
    await foto('03-escolher-lingua');
    await page.click('#linguas-lista .lingua-op[data-c="fr-FR"]');
    let e = await E();
    nota('escolher a língua da outra pessoa (procurar "fran")', e.outra === 'fr-FR', e.outra);
    await page.click('[data-acao="trocar"]');
    e = await E();
    const trocou = e.minha === 'fr-FR' && e.outra === 'pt-PT';
    await page.click('[data-acao="trocar"]');
    e = await E();
    nota('botão de trocar as línguas', trocou && e.minha === 'pt-PT' && e.outra === 'fr-FR', `${e.minha} / ${e.outra}`);
    await page.click('.chip-lingua[data-lado="outra"]');
    await page.waitForSelector('#dlg-linguas[open]');
    const recentes = await page.$$eval('.linguas-grupo', (l) => l.map((x) => x.textContent));
    await page.click('#linguas-lista .lingua-op[data-c="en-GB"]');
    nota('recentes na lista de línguas', recentes.includes('Recentes'), recentes.join(', '));

    // ---- descobrir sozinho (texto escrito pela outra pessoa) ----
    await page.click('.chip-lingua[data-lado="outra"]');
    await page.click('#linguas-auto');
    await page.click('[data-acao="escrever"][data-lado="outra"]');
    await page.fill('.escrever[data-lado="outra"] input', 'Hello, where is the pharmacy?');
    await page.press('.escrever[data-lado="outra"] input', 'Enter');
    await page.waitForFunction(() => window.__tradutor.estado().detetada === 'en-GB', null, { timeout: 5000 }).catch(() => {});
    e = await E();
    const ultimo = await page.evaluate(() => window.__tradutor.historico().at(-1));
    nota('descobrir sozinho: deteta inglês e traduz para português', e.outra === 'auto' && e.detetada === 'en-GB' && ultimo.traducao === 'Olá, onde fica a farmácia?', `${e.detetada} → "${ultimo.traducao}"`);
    await page.click('[data-acao="escrever"][data-lado="outra"]');

    // ---- frente a frente (Poupança, frase reconhecida) ----
    await page.evaluate(() => window.__tradutor.ouviu('minha', 'Onde deixo a encomenda?'));
    await page.waitForFunction(() => window.__tradutor.historico().at(-1).traducao, null, { timeout: 5000 });
    const topo = await page.$$eval('#falas-outra .fala.dele .fala-txt', (l) => l.at(-1)?.textContent || '');
    const rot = await page.$eval('#metade-outra', (x) => getComputedStyle(x).transform);
    nota('frente a frente: a tradução aparece no lado de cima, rodado 180°', topo === 'Where should I leave the parcel?' && /matrix\(-1/.test(rot), `"${topo}" · ${rot}`);
    const baixo = await page.$$eval('#falas-minha .fala.meu .fala-txt', (l) => l.at(-1)?.textContent || '');
    nota('o meu lado mostra o que eu disse', baixo === 'Onde deixo a encomenda?', baixo);
    await page.evaluate(() => window.__tradutor.ouviu('outra', "It's five minutes from here, straight ahead."));
    await espera(400);
    await foto('04-frente-a-frente');

    // ---- ecrã inteiro, favorita, copiar ----
    await page.click('#falas-minha .fala.dele >> nth=-1');
    await page.waitForSelector('#dlg-grande[open]');
    const grande = await page.textContent('#grande-texto');
    const tamanho = await page.$eval('#grande-texto', (x) => parseFloat(getComputedStyle(x).fontSize));
    nota('tocar numa frase abre ecrã inteiro com letra enorme', grande.length > 3 && tamanho >= 34, `"${grande}" a ${tamanho}px`);
    await foto('05-ecra-inteiro');
    await page.click('[data-g="fav"]');
    await espera(600);
    const prog = await page.evaluate(() => window.__tradutor.progresso());
    nota('favorita: estrela guarda e vai para o servidor (progresso_guardar)', (await E()).favoritas === 1 && prog?.favoritas?.length === 1, `servidor tem ${prog?.favoritas?.length} favorita(s)`);
    if (tipo === chromium) {
      await page.click('[data-g="copiar"]');
      await espera(200);
      const clip = await page.evaluate(() => navigator.clipboard.readText());
      nota('copiar a frase', clip === grande, `"${clip}"`);
    }
    await page.click('[data-g="fechar"]');

    // ---- histórico ----
    await page.click('#metade-minha [data-acao="historico"]');
    await page.waitForSelector('#dlg-historico[open]');
    const nTudo = await page.$$eval('#hist-lista .hist-item', (l) => l.length);
    await foto('06-historico');
    await page.click('.separadores [data-filtro="fav"]');
    const nFav = await page.$$eval('#hist-lista .hist-item', (l) => l.length);
    await page.click('.separadores [data-filtro="tudo"]');
    await page.click('#hist-apagar'); await page.click('#hist-apagar');
    const nDepois = await page.$$eval('#hist-lista .hist-item', (l) => l.length);
    nota('histórico: lista, filtro favoritas e apagar (favoritas ficam)', nTudo >= 3 && nFav === 1 && nDepois === 1, `tudo=${nTudo} fav=${nFav} depois de apagar=${nDepois}`);
    await page.click('#dlg-historico [data-fechar]');

    // ---- voz natural (Gemini Live imitado) ----
    await page.goto(BASE + '?simular=1&minutos=2', { waitUntil: 'networkidle' });
    await page.waitForSelector('#ecra-conversa:not([hidden])');
    await page.click('.modo-op[data-modo="premium"]');
    await page.click('.mic[data-lado="minha"]');
    await page.waitForFunction(() => window.__tradutor.estado().pronto, null, { timeout: 5000 });
    const chamadaToken = (await page.evaluate(() => window.__tradutor.chamadas())).some((c) => c.action === 'token' && c.ok);
    await page.evaluate(() => window.__tradutor.simularLive('Bom dia, tem alergias?'));
    await espera(300);
    const hPrem = await page.evaluate(() => window.__tradutor.historico().at(-1));
    nota('voz natural: token do servidor e tradução', chamadaToken && hPrem.traducao === 'Good morning, do you have any allergies?' && hPrem.modo === 'premium', `"${hPrem.original}" → "${hPrem.traducao}" · faltam ${(await E()).restante} s`);
    await foto('07-voz-natural');

    // ---- minutos acabados: 3 saídas ----
    await page.evaluate(() => window.__tradutor.forcarFimMinutos());
    await page.waitForSelector('#dlg-saidas[open]', { timeout: 30000 });
    const saidas = await page.$$eval('#saidas-lista .saida', (l) => l.map((x) => x.dataset.saida).join(''));
    const gratis = await page.textContent('.saidas-gratis');
    nota('minutos acabados: ecrã das 3 saídas (a, b, c) e lembra a Poupança', saidas === 'abc' && /Poupança/.test(gratis) && !(await E()).premium, `saídas=${saidas}`);
    await foto('08-tres-saidas');
    await page.click('[data-saida="b"] .saida-botoes button >> nth=0');
    await page.waitForFunction(() => !document.querySelector('#dlg-saidas').open, null, { timeout: 5000 });
    e = await E();
    nota('saída b: +10 minutos com tokens', e.modo === 'premium' && /min/.test(await page.textContent('#modo-minutos')), await page.textContent('#modo-minutos'));
    // saída c: MB WAY
    await page.goto(BASE + '?simular=1&minutos=0', { waitUntil: 'networkidle' });
    await abrirPremiumSemMinutos(page);
    await page.click('[data-saida="c"] .saida-botoes button');
    await page.fill('[data-saida="c"] .telefone input', '912345678');
    await page.click('[data-saida="c"] .saida-botoes button');
    await page.waitForFunction(() => !document.querySelector('#dlg-saidas').open, null, { timeout: 8000 });
    nota('saída c: pagar 1 hora por MB WAY (pede e confirma)', /min/.test(await page.textContent('#modo-minutos')), await page.textContent('#modo-minutos'));
    // saídas desligadas não aparecem
    await page.goto(BASE + '?simular=1&minutos=0&tokens=0&pacote=0', { waitUntil: 'networkidle' });
    await abrirPremiumSemMinutos(page);
    const so = await page.$$eval('#saidas-lista .saida', (l) => l.map((x) => x.dataset.saida).join(''));
    await page.click('#saidas-continuar');
    nota('opções desligadas não aparecem (nunca botão morto) e "Continuar em Poupança"', so === 'a' && (await E()).modo === 'poupanca', `saídas=${so}`);

    // ---- 360x640 sem cortes ----
    await page.setViewportSize({ width: 360, height: 640 });
    await page.goto(BASE + '?simular=1', { waitUntil: 'networkidle' });
    await page.waitForSelector('#ecra-conversa:not([hidden])');
    await page.evaluate(() => window.__tradutor.ouviu('minha', 'Olá, onde fica a farmácia?'));
    await espera(400);
    const cortes = await page.evaluate(() => {
      const W = innerWidth, H = innerHeight, mal = [];
      for (const s of ['.mic[data-lado="minha"]', '.mic[data-lado="outra"]', '.chip-lingua[data-lado="minha"]', '.chip-lingua[data-lado="outra"]', '.modo', '[data-acao="trocar"]', '[data-acao="menu"]', '#metade-minha [data-acao="historico"]', '#metade-outra [data-acao="rodar"]']) {
        const r = document.querySelector(s).getBoundingClientRect();
        if (r.left < -0.5 || r.top < -0.5 || r.right > W + 0.5 || r.bottom > H + 0.5 || r.width < 40) mal.push(`${s} ${Math.round(r.left)},${Math.round(r.top)},${Math.round(r.right)},${Math.round(r.bottom)}`);
      }
      if (document.documentElement.scrollWidth > W) mal.push('scroll horizontal ' + document.documentElement.scrollWidth);
      const tl = [...document.querySelectorAll('.modo-nome, .chip-nome')].filter((x) => x.scrollWidth > x.clientWidth + 1).map((x) => 'texto cortado: ' + x.textContent);
      return mal.concat(tl);
    });
    nota('360x640: conversa sem cortes', !cortes.length, cortes.join(' | ') || 'tudo dentro do ecrã');
    await foto('09-360x640-conversa');
    await page.goto(BASE + '?simular=1&minutos=0', { waitUntil: 'networkidle' });
    await abrirPremiumSemMinutos(page);
    const sx = await page.evaluate(() => document.querySelector('#dlg-saidas').scrollWidth <= innerWidth && [...document.querySelectorAll('#dlg-saidas button')].every((b) => b.getBoundingClientRect().right <= innerWidth + 0.5));
    await foto('10-360x640-saidas');
    await page.click('#saidas-continuar');
    // entrada a 360
    await page.evaluate(() => { localStorage.removeItem('tradutor-sim'); });
    await page.goto(BASE + '?simular=1', { waitUntil: 'networkidle' });
    await page.waitForSelector('#ecra-entrar:not([hidden])');
    const ex = await page.evaluate(() => { const r = [...document.querySelectorAll('#caixas input')].map((i) => i.getBoundingClientRect()); return document.documentElement.scrollWidth <= innerWidth && r.every((b) => b.right <= innerWidth && b.width >= 36); });
    nota('360x640: entrada e saídas sem cortes', sx && ex, `saídas=${sx} entrada=${ex}`);
    await foto('11-360x640-entrar');

    // ---- entrar vindo do Bora (?b=) ----
    await page.setViewportSize({ width: 390, height: 844 });
    await page.goto(BASE + '?simular=1&b=0123456789abcdef0123456789abcdef', { waitUntil: 'networkidle' });
    await page.waitForSelector('#ecra-conversa:not([hidden])', { timeout: 5000 });
    nota('entrar sozinho com ?b= e tira o b do endereço', !/[?&]b=/.test(page.url()), page.url());

    if (completo) {
      // ---- modo escuro ----
      await page.emulateMedia({ colorScheme: 'dark' });
      await page.evaluate(() => window.__tradutor.ouviu('minha', 'Pode repetir mais devagar?'));
      await espera(400);
      await foto('12-escuro');
      const fundo = await page.$eval('body', (b) => getComputedStyle(b).backgroundColor);
      nota('modo escuro', fundo === 'rgb(11, 21, 16)', fundo);
      // ---- reduzir movimento ----
      await page.emulateMedia({ colorScheme: 'light', reducedMotion: 'reduce' });
      const dur = await page.$eval('.fala', (x) => getComputedStyle(x).animationDuration);
      nota('prefers-reduced-motion respeitado', dur === '0.001s' || dur === '1ms', dur);
      // ---- menu e sair ----
      await page.click('[data-acao="menu"]');
      await page.waitForSelector('#dlg-menu[open]');
      await espera(300);
      await foto('13-menu');
      await page.click('#dlg-menu [data-acao="sair"]');
      await page.waitForSelector('#ecra-entrar:not([hidden])');
      nota('sair da conta volta à entrada', (await E()).ecra === 'entrar');
      // ---- PWA ----
      const pwa = await page.evaluate(async () => { const m = await (await fetch('manifest.webmanifest')).json(); const r = await navigator.serviceWorker.getRegistration(); return { nome: m.name, icones: m.icons.length, sw: !!r }; });
      nota('PWA: manifesto e service worker', pwa.nome === 'Tradutor Bora' && pwa.icones >= 3 && pwa.sw, JSON.stringify(pwa));
      nota('reconhecimento de voz existe neste navegador', (await E()).reconhecimento, 'SpeechRecognition/webkitSpeechRecognition');
    }
  } catch (err) {
    nota('erro inesperado', false, String(err.message).split('\n')[0]);
    await foto('99-erro').catch(() => {});
  }
  const errosReais = erros.filter((x) => !/fonts\.(googleapis|gstatic)/.test(x));
  nota('consola sem erros', !errosReais.length, errosReais.slice(0, 5).join(' | ') || 'zero erros');
  await browser.close();
}

await correr(chromium, 'chrome', true);
let temWebkit = true;
try { temWebkit = fs.existsSync(webkit.executablePath()); } catch { temWebkit = false; }
if (temWebkit) await correr(webkit, 'webkit', false);
else console.log('WebKit não instalado: saltado');
srv.close();
fs.writeFileSync(path.join(provas, 'resultado.json'), JSON.stringify(resultado, null, 2));
const falhas = resultado.filter((r) => !r.ok);
console.log(`\n${resultado.length - falhas.length}/${resultado.length} passaram`);
process.exit(falhas.length ? 1 : 0);
