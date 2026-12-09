// Teste de ponta a ponta da Professora Bora v2 em modo ?simular=1 (sem rede para o servidor, sem microfone).
// Chrome real (channel:'chrome') e, se existir, WebKit (motor do Safari). Um navegador de cada vez, headless.
// Uso: node web_professora/testes/e2e_professora_v2.mjs [pasta_do_site] [pasta_provas]
import { createRequire } from 'node:module';
import { execSync } from 'node:child_process';
import http from 'node:http';
import fs from 'node:fs';
import path from 'node:path';

const aqui = path.dirname(new URL(import.meta.url).pathname.replace(/^\/([A-Z]:)/, '$1'));
const site = path.resolve(process.argv[2] || path.join(aqui, '..', 'site'));
const provas = path.resolve(process.argv[3] || path.join(aqui, '..', 'replica', 'provas', 'v2'));
fs.mkdirSync(provas, { recursive: true });

function carregarPlaywright() {
  const sitios = [process.cwd(), 'C:/Users/danil/AppData/Roaming/npm/node_modules', 'C:/BoraLocal/projetosflutter/partsflow_demo', 'C:/Users/danil/Desktop/tmp/pwshot'];
  for (const s of sitios) { try { return createRequire(path.join(s, 'x.js'))('playwright'); } catch {} }
  throw new Error('playwright não encontrado');
}
const { chromium, webkit } = carregarPlaywright();

function ramLivre() { try { return Number(execSync('powershell -NoProfile -Command "(Get-CimInstance Win32_PerfFormattedData_PerfOS_Memory).AvailableMBytes"').toString().trim()); } catch { return -1; } }
const espera = (ms) => new Promise((r) => setTimeout(r, ms));
async function portaoRam() {
  for (let i = 0; i < 10; i++) { const mb = ramLivre(); console.log(`RAM livre: ${mb} MB`); if (mb < 0 || mb >= 900) return mb; await espera(60000); }
  throw new Error('RAM abaixo de 900 MB há 10 minutos');
}

// servidor estático local
const tipos = { '.html': 'text/html; charset=utf-8', '.js': 'text/javascript; charset=utf-8', '.css': 'text/css; charset=utf-8', '.json': 'application/json', '.webmanifest': 'application/manifest+json', '.svg': 'image/svg+xml', '.png': 'image/png', '.webp': 'image/webp', '.md': 'text/markdown' };
const srv = http.createServer((q, r) => {
  let f = path.join(site, decodeURIComponent(q.url.split('?')[0]));
  if (q.url.split('?')[0] === '/') f = path.join(site, 'index.html');
  if (!f.startsWith(site) || !fs.existsSync(f) || fs.statSync(f).isDirectory()) { r.writeHead(404); return r.end(); }
  r.writeHead(200, { 'Content-Type': tipos[path.extname(f)] || 'application/octet-stream', 'Cache-Control': 'no-cache' }); fs.createReadStream(f).pipe(r);
}).listen(8792);
const URL0 = 'http://localhost:8792/';

const relatorio = [];
let motor = '';
const nota = (passo, ok, detalhe = '') => { relatorio.push({ motor, passo, ok: !!ok, detalhe: String(detalhe) }); console.log(`${ok ? 'PASSOU' : 'FALHOU'} [${motor}] ${passo}: ${detalhe}`); };
const errosConsola = [];
const ignorar = (t) => /fonts\.(googleapis|gstatic)\.com/.test(t);

async function novaPagina(ctx) {
  const page = await ctx.newPage();
  page.on('pageerror', (e) => errosConsola.push(`[${motor}] pageerror: ${e}`));
  page.on('console', (m) => { if (m.type() === 'error' && !ignorar(m.text() + ' ' + (m.location()?.url || ''))) errosConsola.push(`[${motor}] ${m.text()} @ ${m.location()?.url || ''}`); });
  page.on('requestfailed', (q) => { if (!ignorar(q.url())) errosConsola.push(`[${motor}] pedido falhou: ${q.url()}`); });
  return page;
}
const P = (page) => ({
  tela: () => page.evaluate(() => window.__professora.tela()),
  dados: () => page.evaluate(() => window.__professora.dados()),
  est: () => page.evaluate(() => window.__professora.estado()),
  serv: (o) => page.evaluate((o) => window.__simServ.mudar(o), o),
  ate: async (fn, ms = 8000) => { const t0 = Date.now(); while (Date.now() - t0 < ms) { try { if (await fn()) return true; } catch {} await espera(120); } return false; },
});
const foto = async (page, nome) => { await espera(400); return page.screenshot({ path: path.join(provas, `${motor}-${nome}.png`) }); };
async function semCortes(page) {
  return page.evaluate(() => {
    const W = innerWidth, maus = [];
    const raiz = [...document.querySelectorAll('section.ec:not([hidden]), .veu')];
    for (const r of raiz) for (const el of r.querySelectorAll('*')) {
      const b = el.getBoundingClientRect(); if (!b.width || !b.height) continue;
      if (b.right > W + 1 || b.left < -1) maus.push(`${el.tagName.toLowerCase()}.${el.className && el.className.baseVal === undefined ? el.className : ''} ${Math.round(b.left)}..${Math.round(b.right)}`);
    }
    const sc = document.scrollingElement; if (sc.scrollWidth > sc.clientWidth + 1) maus.push('página com scroll horizontal');
    for (const c of document.querySelectorAll('.corpo')) if (c.scrollWidth > c.clientWidth + 1) maus.push('corpo com scroll horizontal');
    return maus.slice(0, 6);
  });
}
async function entrarPorCodigo(page, codigo = '123456') {
  await page.click('[data-a=eCodigo]');
  for (const k of codigo) await page.click(`#teclado [data-v="${k}"]`);
}
async function aula(page, p, clicarSeletor) {
  await page.click(clicarSeletor);
  const ligou = await p.ate(async () => (await p.est()).pronto);
  const cartao = await p.ate(async () => !!(await page.evaluate(() => window.__professora.cartao())));
  return { ligou, cartao };
}
async function pararAula(page, p) {
  await page.click('#btnMic');
  return p.ate(async () => !(await p.est()).ligado, 10000);
}

// =====================================================================
async function correrChrome() {
  motor = 'chrome';
  await portaoRam();
  const browser = await chromium.launch({ channel: 'chrome', headless: true, args: ['--autoplay-policy=no-user-gesture-required'] });
  try {
    const ctx = await browser.newContext({ viewport: { width: 390, height: 844 }, deviceScaleFactor: 2, isMobile: true, hasTouch: true, locale: 'pt-PT' });
    const page = await novaPagina(ctx); const p = P(page);
    await page.goto(URL0 + '?simular=1&min=10');
    await page.waitForSelector('section.ec-entrada');
    nota('01 entrada abre com 3 caminhos', await page.locator('.grande').count() === 3, `${await page.locator('.grande').count()} botões grandes`);
    await foto(page, '01-entrada');

    // código errado
    await entrarPorCodigo(page, '000000');
    const erro = await p.ate(async () => /errado/i.test(await page.locator('#msgE').innerText()));
    nota('02 código errado mostra erro', erro, await page.locator('#msgE').innerText());
    for (const k of '12345') await page.click(`#teclado [data-v="${k}"]`);
    await foto(page, '02-codigo');
    await page.click('#teclado [data-v="6"]');
    nota('03 entrada por código 123456', await p.ate(async () => (await p.tela()) === 'linguas'), await p.tela());
    await foto(page, '03-linguas');

    await page.click('[data-a=lingua][data-v=en]');
    await p.ate(async () => (await p.tela()) === 'profs');
    await page.click('[data-a=prof][data-v=lia]');
    await foto(page, '04-professoras');
    await page.click('#bOnb');
    const d0 = await p.dados();
    nota('04 escolher inglês e a Lia', (await p.tela()) === 'inicio' && d0.lingua === 'en' && d0.prof === 'lia', `tela=${await p.tela()} lingua=${d0.lingua} prof=${d0.prof}`);
    await espera(400); await foto(page, '05-inicio');
    const anel = await page.locator('#anelI b').innerText();
    nota('05 anel de minutos mostra 10', /^10/.test(anel.trim()), anel.replace(/\s+/g, ' '));

    // aula simulada
    const r1 = await aula(page, p, '.falar');
    await espera(1200); await foto(page, '06-aula');
    const d1 = await p.dados();
    nota('06 aula liga, mostra cartão e guarda frase', r1.ligou && r1.cartao && d1.cursos.en.frases.length === 1, `pronto=${r1.ligou} cartão=${r1.cartao} frases=${d1.cursos.en.frases.length}`);
    const parou = await pararAula(page, p);
    const d2 = await p.dados();
    nota('07 parar faz resumo, marca a aula e o dia', parou && d2.cursos.en.feitas['a0-ola'] && d2.dias.length === 1 && d2.cursos.en.aulas === 1, `parou=${parou} feita=${d2.cursos.en.feitas['a0-ola']} dias=${d2.dias.length}`);
    await page.click('#aSair');
    await p.ate(async () => (await p.tela()) === 'inicio');

    // mudar de língua e voltar
    await page.click('[data-a=linguas]');
    await p.ate(async () => (await p.tela()) === 'linguas');
    await page.click('[data-a=lingua][data-v=es]');
    await p.ate(async () => (await p.tela()) === 'inicio');
    const d3 = await p.dados();
    const txtEs = await page.locator('.bandeira').innerText();
    await espera(300); await foto(page, '07-espanhol');
    nota('08 muda para espanhol com progresso novo', d3.lingua === 'es' && d3.cursos.es.frases.length === 0 && d3.cursos.en.frases.length === 1 && /Espanhol/.test(txtEs), `bandeira="${txtEs.trim()}" es=${d3.cursos.es.frases.length} en=${d3.cursos.en.frases.length}`);
    await page.click('[data-a=linguas]'); await p.ate(async () => (await p.tela()) === 'linguas');
    const estrelasEn = await page.locator('[data-a=lingua][data-v=en] .estrelas').innerText();
    await page.click('[data-a=lingua][data-v=en]'); await p.ate(async () => (await p.tela()) === 'inicio');
    const d4 = await p.dados();
    nota('09 volta ao inglês sem perder nada', d4.lingua === 'en' && d4.cursos.en.frases.length === 1 && d4.cursos.en.feitas['a0-ola'] && !!d4.cursos.es && /Inglês/.test(await page.locator('.bandeira').innerText()), `en frases=${d4.cursos.en.frases.length} estrelas=${estrelasEn}`);

    // mapa
    await page.click('[data-a=ir][data-v=mapa]'); await p.ate(async () => (await p.tela()) === 'mapa');
    const nos = await page.locator('.no').count(), feitos = await page.locator('.no.feito').count(), agora = await page.locator('.no.agora').count();
    await page.evaluate(() => document.querySelector('.corpo').scrollTo(0, 0)); await espera(200); await foto(page, '08-mapa');
    nota('10 mapa A0→C1 com 24 aulas, 1 feita, 1 a seguir', nos === 24 && feitos === 1 && agora === 1 && await page.locator('.faixa').count() === 6, `nós=${nos} feitos=${feitos} agora=${agora}`);
    await page.click('.no.agora'); await page.waitForSelector('.veu');
    nota('11 tocar numa aula abre a folha com Começar', await page.locator('.veu [data-a=comecarAula]').count() === 1, await page.locator('.veu h2').first().innerText());
    await page.click('.veu [data-a=fecharFolha]');
    await page.click('[data-a=voltar]'); await p.ate(async () => (await p.tela()) === 'inicio');

    // temas
    await page.click('[data-a=ir][data-v=temas]'); await p.ate(async () => (await p.tela()) === 'temas');
    nota('12 temas da vida real por imagem', await page.locator('.tema').count() === 7 && await page.locator('.tema svg').count() === 7, `${await page.locator('.tema').count()} temas`);
    await foto(page, '09-temas');
    await page.click('[data-a=abrirTema][data-v=restaurante]'); await page.waitForSelector('.veu');
    await foto(page, '10-tema-folha');
    const r2 = await aula(page, p, '.veu [data-a=comecarTema]');
    const titulo = await page.locator('#aTitulo').innerText();
    await pararAula(page, p);
    const d5 = await p.dados();
    nota('13 tema restaurante abre a cena e fica feito', r2.ligou && /Restaurante/.test(titulo) && !!d5.cursos.en.temas.restaurante, `título="${titulo}" feito=${d5.cursos.en.temas.restaurante}`);
    await page.click('#aSair'); await p.ate(async () => (await p.tela()) === 'temas');
    await page.click('[data-a=voltar]'); await p.ate(async () => (await p.tela()) === 'inicio');

    // progresso
    await page.click('[data-a=ir][data-v=progresso]'); await p.ate(async () => (await p.tela()) === 'progresso');
    const meds = await page.locator('.med.sim').count();
    await foto(page, '11-progresso');
    nota('14 progresso com medalhas e dias do mês', meds >= 2 && /1/.test(await page.locator('.num').nth(1).innerText()), `medalhas ganhas=${meds}`);
    await page.click('[data-a=voltar]'); await p.ate(async () => (await p.tela()) === 'inicio');

    // definições
    await page.click('[data-a=defs]'); await p.ate(async () => (await p.tela()) === 'defs');
    await page.click('[data-a=def][data-v=devagar]');
    await page.click('[data-a=def][data-v=legendas]');
    await page.click('[data-a=esc][data-v="1.3"]');
    const escala = await page.evaluate(() => getComputedStyle(document.documentElement).getPropertyValue('--esc').trim());
    const d6 = await p.dados();
    await foto(page, '12-definicoes');
    nota('15 definições: devagar, legendas, letras', d6.defs.devagar && d6.defs.legendas && escala === '1.3', `devagar=${d6.defs.devagar} legendas=${d6.defs.legendas} --esc=${escala}`);
    await page.click('[data-a=esc][data-v="1"]');
    await page.click('[data-a=voltar]'); await p.ate(async () => (await p.tela()) === 'inicio');

    // minutos acabados SEM pagar ligado
    await p.serv({ usados: 600, limite: 600, pagar: false, pacote: false, convite: true });
    await page.click('.falar');
    const fim1 = await p.ate(async () => (await p.tela()) === 'fim');
    const tem = async () => ({ c: await page.locator('#sConvite').count(), t: await page.locator('#sTokens').count(), k: await page.locator('#sPacote').count(), inc: await page.locator('.incentivo').count() });
    const s1 = await tem();
    await foto(page, '13-fim-sem-pagar');
    nota('16 minutos acabados sem pagar: só o convite (nunca botão morto)', fim1 && s1.c === 1 && s1.t === 0 && s1.k === 0 && s1.inc === 1, JSON.stringify(s1));

    // minutos acabados COM tokens e pacote
    await p.serv({ pagar: true, pacote: true });
    await page.click('[data-a=irInicio]'); await p.ate(async () => (await p.tela()) === 'inicio');
    await page.click('.falar');
    await p.ate(async () => (await p.tela()) === 'fim');
    await p.ate(async () => (await page.locator('#sPacote').count()) === 1, 3000);
    const s2 = await tem();
    const ordem = await page.evaluate(() => [...document.querySelectorAll('.saida')].map((x) => x.id).join(','));
    await foto(page, '14-fim-3-saidas');
    nota('17 três saídas pela ordem a) b) c) + incentivo', s2.c === 1 && s2.t === 1 && s2.k === 1 && ordem === 'sConvite,sTokens,sPacote', ordem);
    await page.click('[data-a=tokens][data-v="10"]');
    await p.ate(async () => (await p.tela()) === 'inicio');
    await espera(300);
    const anel2 = (await page.locator('#anelI b').innerText()).trim();
    const saldo = (await page.evaluate(() => window.__simServ.ler())).saldo;
    nota('18 +10 minutos com 50 tokens', /^10/.test(anel2) && saldo === 190, `anel=${anel2.replace(/\s+/g, ' ')} saldo=${saldo}`);

    // MB WAY
    await p.serv({ usados: 1200 });
    await page.click('.falar'); await p.ate(async () => (await p.tela()) === 'fim');
    await p.ate(async () => (await page.locator('#sPacote').count()) === 1, 3000);
    await page.click('[data-a=pacote]'); await page.waitForSelector('#mbTec');
    for (const k of '912345678') await page.click(`#mbTec [data-v="${k}"]`);
    await foto(page, '15-mbway');
    await page.click('#mbTec [data-v="✔"]');
    const mb = await p.ate(async () => (await p.tela()) === 'inicio' && !(await page.locator('.veu').count()), 15000);
    await espera(300);
    nota('19 comprar 1 hora por MB WAY (pendente → confirmado)', mb && /^60/.test((await page.locator('#anelI b').innerText()).trim()), (await page.locator('#anelI b').innerText()).replace(/\s+/g, ' '));

    // fim de tempo a meio da aula pelo pulso: deixa acabar a frase, fecha e mostra as saídas
    await p.serv({ usados: 0, limite: 600 });
    await page.evaluate(() => {}); // estado novo vem com o token
    const r3 = await aula(page, p, '.falar');
    await p.serv({ usados: 600 });
    await page.evaluate(() => window.__professora.pulsoAgora());
    const fim3 = await p.ate(async () => (await p.tela()) === 'fim', 8000);
    nota('20 pulso com 0 s restantes: fecha depois da frase e mostra as saídas', r3.ligou && fim3 && !(await p.est()).ligado, `tela=${await p.tela()}`);

    // escola cheia
    await p.serv({ total: true });
    await page.click('[data-a=irInicio]'); await p.ate(async () => (await p.tela()) === 'inicio');
    await page.click('.falar');
    const cheia = await p.ate(async () => /escola está cheia/i.test(await page.locator('section.ec').first().innerText()));
    await foto(page, '16-escola-cheia');
    nota('21 limite_total: "Hoje a escola está cheia"', cheia, '');
    await p.serv({ total: false, usados: 0 });
    await page.click('[data-a=irInicio]'); await p.ate(async () => (await p.tela()) === 'inicio');

    // ecrã pequeno 360x640
    await page.setViewportSize({ width: 360, height: 640 });
    const cortes = {};
    const verificar = async (nome) => { await espera(350); const m = await semCortes(page); cortes[nome] = m; await foto(page, `17-360-${nome}`); };
    await verificar('inicio');
    for (const [a, v, nome] of [['ir', 'mapa', 'mapa'], ['ir', 'temas', 'temas'], ['ir', 'progresso', 'progresso'], ['ir', 'profs', 'profs']]) {
      await page.click(`[data-a=${a}][data-v=${v}]`); await p.ate(async () => (await p.tela()) === nome); await verificar(nome);
      await page.click('[data-a=voltar]'); await p.ate(async () => (await p.tela()) === 'inicio');
    }
    await page.click('[data-a=defs]'); await p.ate(async () => (await p.tela()) === 'defs'); await verificar('defs'); await page.click('[data-a=voltar]');
    await p.ate(async () => (await p.tela()) === 'inicio');
    await page.click('[data-a=linguas]'); await p.ate(async () => (await p.tela()) === 'linguas'); await verificar('linguas'); await page.click('[data-a=voltar]');
    await p.ate(async () => (await p.tela()) === 'inicio');
    await p.serv({ usados: 1e6, pagar: true, pacote: true });
    await page.click('.falar'); await p.ate(async () => (await p.tela()) === 'fim'); await p.ate(async () => (await page.locator('#sPacote').count()) === 1, 3000); await verificar('fim');
    await p.serv({ usados: 0 });
    await page.click('[data-a=irInicio]'); await p.ate(async () => (await p.tela()) === 'inicio');
    await page.click('.falar'); await p.ate(async () => (await p.est()).pronto); await espera(800); await verificar('aula'); await pararAula(page, p); await page.click('#aSair');
    const malCortados = Object.entries(cortes).filter(([, m]) => m.length);
    nota('22 ecrã 360x640 sem cortes nem scroll horizontal (9 ecrãs)', malCortados.length === 0, malCortados.length ? JSON.stringify(malCortados) : Object.keys(cortes).join(','));
    await page.setViewportSize({ width: 390, height: 844 });

    // sair da conta
    await p.ate(async () => (await p.tela()) === 'inicio');
    await page.click('[data-a=defs]'); await p.ate(async () => (await p.tela()) === 'defs');
    await page.click('[data-a=sair]'); await page.waitForSelector('.veu');
    await page.click('[data-a=sairSim]');
    const saiu = await p.ate(async () => (await p.tela()) === 'entrada' && !(await page.evaluate(() => localStorage.getItem('bora-entrada'))));
    const progServ = (await page.evaluate(() => window.__simServ.ler())).progresso;
    nota('23 sair da conta: volta à entrada e o progresso fica no servidor', saiu && progServ && progServ.cursos.en.frases.length >= 1, `entrada apagada=${saiu} frases no servidor=${progServ?.cursos?.en?.frases?.length}`);
    // voltar a entrar traz tudo de volta
    await entrarPorCodigo(page);
    const volta = await p.ate(async () => (await p.tela()) === 'inicio' && (await p.dados()).cursos.en?.frases.length >= 1);
    nota('24 voltar a entrar recupera as línguas do servidor', volta, `tela=${await p.tela()}`);
    await page.close();

    // vindo do Bora App com ?b=
    const ctx2 = await browser.newContext({ viewport: { width: 390, height: 844 }, isMobile: true, hasTouch: true });
    const pg2 = await novaPagina(ctx2); const p2 = P(pg2);
    await pg2.goto(URL0 + '?simular=1&b=0123456789abcdef0123456789abcdef');
    const auto = await p2.ate(async () => (await p2.tela()) === 'linguas');
    nota('25 ?b= entra sozinho e tira o bilhete do endereço', auto && !/[?&]b=/.test(pg2.url()), pg2.url());
    // email e senha
    const pg3 = await novaPagina(await browser.newContext({ viewport: { width: 390, height: 844 } })); const p3 = P(pg3);
    await pg3.goto(URL0 + '?simular=1'); await pg3.waitForSelector('section.ec-entrada');
    await pg3.click('[data-a=eSenha]'); await pg3.fill('#iEmail', 'ana@exemplo.pt'); await pg3.fill('#iSenha', '123456');
    await foto(pg3, '18-email');
    await pg3.click('#bSenha');
    nota('26 entrada por email e senha', await p3.ate(async () => (await p3.tela()) === 'linguas'), await p3.tela());

    // sem simulação: página de entrada + service worker + manifesto
    const pg4 = await novaPagina(await browser.newContext());
    await pg4.goto(URL0); await pg4.waitForSelector('section.ec-entrada');
    const swOk = await pg4.evaluate(async () => { const r = await Promise.race([navigator.serviceWorker.ready, new Promise((x) => setTimeout(() => x(null), 6000))]); return !!(r && r.active); });
    const man = await pg4.evaluate(async () => { const r = await fetch('manifest.webmanifest'); const j = await r.json(); return j.icons.length + ' ícones, ' + j.display; });
    nota('27 PWA: service worker ativo e manifesto', swOk && /standalone/.test(man), `sw=${swOk} ${man}`);
    await pg4.reload(); await pg4.waitForSelector('section.ec-entrada');
    nota('28 recarregar pelo service worker (rede primeiro) abre bem', await pg4.evaluate(() => !!navigator.serviceWorker.controller), '');
  } finally { await browser.close(); }
}

async function correrWebkit() {
  motor = 'webkit';
  await portaoRam();
  let browser;
  try { browser = await webkit.launch({ headless: true }); } catch (e) { nota('webkit disponível', false, String(e).split('\n')[0]); return; }
  try {
    const ctx = await browser.newContext({ viewport: { width: 360, height: 640 }, isMobile: true, hasTouch: true, deviceScaleFactor: 2, locale: 'pt-PT', userAgent: 'Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1' });
    const page = await novaPagina(ctx); const p = P(page);
    await page.goto(URL0 + '?simular=1&min=10'); await page.waitForSelector('section.ec-entrada');
    await foto(page, '01-entrada');
    await entrarPorCodigo(page);
    await p.ate(async () => (await p.tela()) === 'linguas');
    await page.click('[data-a=lingua][data-v=fr]'); await p.ate(async () => (await p.tela()) === 'profs');
    await page.click('[data-a=prof][data-v=tome]'); await page.click('#bOnb');
    nota('01 Safari: entrar, francês, Tomé', await p.ate(async () => (await p.tela()) === 'inicio'), await p.tela());
    await espera(300); await foto(page, '02-inicio');
    const r = await aula(page, p, '.falar');
    await espera(800); await foto(page, '03-aula');
    const parou = await pararAula(page, p);
    nota('02 Safari: aula liga (AudioContext depois do toque) e para', r.ligou && r.cartao && parou, `pronto=${r.ligou} parou=${parou}`);
    await page.click('#aSair'); await p.ate(async () => (await p.tela()) === 'inicio');
    await page.click('[data-a=ir][data-v=mapa]'); await p.ate(async () => (await p.tela()) === 'mapa'); await espera(300);
    const c1 = await semCortes(page); await foto(page, '04-mapa');
    await page.click('[data-a=voltar]'); await p.ate(async () => (await p.tela()) === 'inicio');
    const c0 = await semCortes(page);
    await p.serv({ usados: 600, pagar: true, pacote: true });
    await page.click('.falar'); await p.ate(async () => (await p.tela()) === 'fim'); await p.ate(async () => (await page.locator('#sPacote').count()) === 1, 3000);
    const c2 = await semCortes(page); await foto(page, '05-fim');
    nota('03 Safari 360x640: início, mapa e saídas sem cortes', !c0.length && !c1.length && !c2.length, JSON.stringify({ c0, c1, c2 }));
  } finally { await browser.close(); }
}

try {
  await correrChrome();
  await correrWebkit();
} catch (e) { nota('execução', false, e.stack || e); }
finally {
  motor = 'geral';
  nota('consola sem erros (todas as páginas)', errosConsola.length === 0, errosConsola.length ? errosConsola.slice(0, 8).join(' | ') : '0 erros');
  srv.close();
  const verdes = relatorio.filter((x) => x.ok).length, vermelhos = relatorio.length - verdes;
  fs.writeFileSync(path.join(provas, 'relatorio-e2e-v2.json'), JSON.stringify({ quando: new Date().toISOString(), verdes, vermelhos, relatorio }, null, 2));
  console.log(`\nRESULTADO: ${verdes} verdes, ${vermelhos} vermelhos`);
  process.exit(vermelhos ? 1 : 0);
}
