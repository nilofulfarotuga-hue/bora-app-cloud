// Gera os PNG dos ícones a partir do icon.svg. Uso: node icones.mjs ../site
import { chromium } from './pw.mjs';
import fs from 'node:fs';
const dir = process.argv[2] || new URL('../site', import.meta.url).pathname.replace(/^\/([A-Z]:)/, '$1');
const svg = fs.readFileSync(`${dir}/icon.svg`, 'utf8');
const b = await chromium.launch({ channel: 'chrome' });
const p = await b.newPage();
for (const [nome, lado, pad, fundo] of [['icon-192.png', 192, 0, 'transparent'], ['icon-512.png', 512, 0, 'transparent'], ['icon-maskable-512.png', 512, 0.12, '#16A34A']]) {
  await p.setViewportSize({ width: lado, height: lado });
  const dentro = Math.round(lado * (1 - 2 * pad));
  await p.setContent(`<html><body style="margin:0;background:${fundo};display:grid;place-items:center;width:${lado}px;height:${lado}px">${svg.replace('<svg ', `<svg width="${dentro}" height="${dentro}" `)}</body></html>`);
  await p.screenshot({ path: `${dir}/${nome}`, omitBackground: fundo === 'transparent' });
  console.log(nome, fs.statSync(`${dir}/${nome}`).size);
}
await b.close();
