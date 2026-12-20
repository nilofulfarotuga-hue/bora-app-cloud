#!/usr/bin/env node
// Navegador com gravacao para os agentes do Hermes (missao equipa-reforco-2026-12-17, bloco 6).
// Toda a tarefa de navegador dos agentes corre por aqui: abre o Chromium do contentor (/usr/bin/chromium) com
// Playwright, GRAVA VIDEO da sessao inteira e deixa o video em /opt/data/videos/<despacho>-<hora>.webm.
// O emerson.py (no anfitriao) junta o caminho/link do video a prova da tarefa do despacho.
// Os videos com mais de 7 dias apagam-se pelo cron do anfitriao (limpar_videos.sh).
//
// Uso:  node /opt/data/navegador/gravar.mjs --despacho 2790 --url https://exemplo.pt [--passos '<json>'] [--max 120]
// passos (lista JSON, por ordem):
//   {"acao":"clicar","texto":"Entrar"} | {"acao":"clicar","seletor":"button.x"}
//   {"acao":"escrever","seletor":"input[name=q]","texto":"ovos"} | {"acao":"tecla","tecla":"Enter"}
//   {"acao":"esperar","ms":2000} | {"acao":"ir","url":"https://..."} | {"acao":"captura"} | {"acao":"ler"}
// Sai em JSON numa linha: {ok, video, titulo, url_final, texto, capturas, erros}
import { chromium } from 'playwright-core';
import fs from 'node:fs';
import path from 'node:path';

const PASTA = process.env.VIDEOS_DIR || '/opt/data/videos';
const args = Object.fromEntries(process.argv.slice(2).reduce((acc, a, i, arr) => {
  if (a.startsWith('--')) acc.push([a.slice(2), arr[i + 1] && !arr[i + 1].startsWith('--') ? arr[i + 1] : 'true']);
  return acc;
}, []));
const despacho = String(args.despacho || 'sem-despacho').replace(/[^0-9a-z-]/gi, '').slice(0, 30) || 'sem-despacho';
const url = String(args.url || '');
const maxS = Math.min(Number(args.max || 120), 600);
let passos = [];
try { passos = args.passos ? JSON.parse(args.passos) : []; } catch (e) { console.log(JSON.stringify({ ok: false, erro: 'passos nao sao JSON: ' + e.message })); process.exit(2); }
if (!/^https?:\/\//i.test(url)) { console.log(JSON.stringify({ ok: false, erro: 'url tem de comecar por http(s)://' })); process.exit(2); }

const hora = new Date().toISOString().replace(/[:.]/g, '-').slice(0, 19);
const base = `${despacho}-${hora}`;
const tmp = path.join(PASTA, '.a-gravar-' + base);
fs.mkdirSync(tmp, { recursive: true });

const saida = { ok: false, despacho, video: null, titulo: null, url_final: null, texto: null, capturas: [], erros: [] };
const relogio = setTimeout(() => { saida.erros.push('tempo maximo ' + maxS + ' s'); fechar(); }, maxS * 1000);
let browser, context, page;

let fechado = false;
async function fechar() {
  if (fechado) return; fechado = true;
  try { if (context) await context.close(); } catch (e) { saida.erros.push('fechar: ' + e.message); }
  try { if (browser) await browser.close(); } catch (_) {}
  clearTimeout(relogio);
  try {
    const f = fs.readdirSync(tmp).find(n => n.endsWith('.webm'));
    if (f) {
      const destino = path.join(PASTA, base + '.webm');
      fs.renameSync(path.join(tmp, f), destino);
      saida.video = destino;
      saida.video_bytes = fs.statSync(destino).size;
    } else saida.erros.push('sem ficheiro de video');
    fs.rmSync(tmp, { recursive: true, force: true });
  } catch (e) { saida.erros.push('video: ' + e.message); }
  // ficha ao lado do video: o emerson.py le-a para juntar a prova do despacho
  try { fs.writeFileSync(path.join(PASTA, base + '.json'), JSON.stringify(saida)); } catch (_) {}
  console.log(JSON.stringify(saida));
  process.exit(saida.ok ? 0 : 1);
}

try {
  browser = await chromium.launch({ executablePath: process.env.CHROMIUM || '/usr/bin/chromium', headless: true,
    args: ['--no-sandbox', '--disable-dev-shm-usage', '--lang=pt-PT'] });
  context = await browser.newContext({ locale: 'pt-PT', viewport: { width: 1280, height: 800 },
    recordVideo: { dir: tmp, size: { width: 1280, height: 800 } } });
  page = await context.newPage();
  await page.goto(url, { waitUntil: 'domcontentloaded', timeout: 45000 });
  await page.waitForTimeout(1500);
  for (const [i, p] of passos.entries()) {
    try {
      if (p.acao === 'clicar') await (p.seletor ? page.locator(p.seletor).first() : page.getByText(String(p.texto), { exact: false }).first()).click({ timeout: 15000 });
      else if (p.acao === 'escrever') await page.locator(p.seletor).first().fill(String(p.texto ?? ''), { timeout: 15000 });
      else if (p.acao === 'tecla') await page.keyboard.press(String(p.tecla || 'Enter'));
      else if (p.acao === 'esperar') await page.waitForTimeout(Math.min(Number(p.ms || 1000), 30000));
      else if (p.acao === 'ir') await page.goto(String(p.url), { waitUntil: 'domcontentloaded', timeout: 45000 });
      else if (p.acao === 'captura') { const c = path.join(PASTA, `${base}-passo${i + 1}.png`); await page.screenshot({ path: c }); saida.capturas.push(c); }
      else if (p.acao === 'ler') saida.texto = (await page.innerText('body')).slice(0, 4000);
      else saida.erros.push(`passo ${i + 1}: acao desconhecida ${p.acao}`);
      await page.waitForTimeout(800);
    } catch (e) { saida.erros.push(`passo ${i + 1} (${p.acao}): ${e.message.split('\n')[0].slice(0, 200)}`); }
  }
  saida.titulo = await page.title();
  saida.url_final = page.url();
  if (saida.texto == null) saida.texto = (await page.innerText('body')).slice(0, 2000);
  saida.ok = true;
} catch (e) {
  saida.erros.push(e.message.split('\n')[0].slice(0, 300));
}
await fechar();
