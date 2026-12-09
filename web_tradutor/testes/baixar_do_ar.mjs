// Descarrega o que está no ar em bora-tradutor.pages.dev para uma pasta (base da v2).
import fs from 'node:fs';
const dir = process.argv[2] || 'web_tradutor/site-v1';
fs.mkdirSync(dir, { recursive: true });
const base = 'https://bora-tradutor.pages.dev/';
const lista = ['index.html', 'manifest.webmanifest', 'manifest.json', 'sw.js', 'icon.svg', 'icon-192.png', 'icon-512.png', 'icon-maskable-512.png'];
const html = await (await fetch(base)).text();
for (const m of html.matchAll(/(?:src|href)="([^"#:]+)"/g)) if (!lista.includes(m[1].replace(/^\.?\//, ''))) lista.push(m[1].replace(/^\.?\//, ''));
for (const f of lista) {
  if (!f) continue;
  const r = await fetch(base + f);
  const t = r.headers.get('content-type') || '';
  const b = Buffer.from(await r.arrayBuffer());
  const ok = r.ok && (f.endsWith('.html') || !t.includes('text/html'));
  console.log(f, r.status, t, b.length, ok ? 'guardado' : 'ignorado');
  if (ok) { fs.mkdirSync(`${dir}/${f}`.replace(/\/[^/]+$/, ''), { recursive: true }); fs.writeFileSync(`${dir}/${f}`, b); }
}
