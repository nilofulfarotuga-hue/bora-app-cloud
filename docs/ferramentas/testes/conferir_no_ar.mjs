// Confere por md5 que o que está no ar é igual à pasta local (todos os ficheiros, menos _headers e .md).
// Uso: node conferir_no_ar.mjs <pasta> <https://endereco.pages.dev>
import fs from 'node:fs';
import path from 'node:path';
import crypto from 'node:crypto';
const [dir, base] = process.argv.slice(2);
const h = (b) => crypto.createHash('md5').update(b).digest('hex');
const lista = [];
(function andar(d) { for (const f of fs.readdirSync(d)) { const p = path.join(d, f); if (fs.statSync(p).isDirectory()) andar(p); else lista.push(p); } })(dir);
let iguais = 0, dif = 0;
for (const p of lista) {
  const rel = path.relative(dir, p).replace(/\\/g, '/');
  if (rel === '_headers' || rel.endsWith('.md')) continue;
  const r = await fetch(`${base.replace(/\/$/, '')}/${rel}?v=${Date.now()}`);
  const b = Buffer.from(await r.arrayBuffer());
  const ok = r.ok && h(b) === h(fs.readFileSync(p));
  ok ? iguais++ : dif++;
  console.log(rel, r.status, ok ? 'IGUAL' : 'DIFERENTE');
}
console.log(`\n${iguais} iguais, ${dif} diferentes`);
