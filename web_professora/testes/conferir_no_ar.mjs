// Confere por md5 que o que está no ar em bora-professor.pages.dev é igual à pasta local.
import fs from 'node:fs';
import crypto from 'node:crypto';
const dir = process.argv[2];
const h = (b) => crypto.createHash('md5').update(b).digest('hex');
for (const f of ['index.html', 'manifest.webmanifest', 'sw.js', 'icon-192.png', 'icon-512.png', 'icon-maskable-512.png', 'icon.svg']) {
  const r = await fetch(`https://bora-professor.pages.dev/${f}?v=${Date.now()}`);
  const b = Buffer.from(await r.arrayBuffer());
  console.log(f, r.status, h(b) === h(fs.readFileSync(`${dir}/${f}`)) ? 'IGUAL' : 'DIFERENTE', r.headers.get('cache-control') || '');
}
