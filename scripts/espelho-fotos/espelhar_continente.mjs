// Espelho das fotos do Continente no Storage do Bora (missão app-leve-sem-fechar, 03/12/2026).
//
// O www.continente.pt recusa (403) a app e os servidores, mas serve um computador normal.
// Este script corre no PC: pede à Edge Function espelho-fotos a lista das fotos do
// Continente, descarrega cada uma tal como vem e entrega-a à função, que a guarda em
// product-images/espelho/continente/<sha256 da url>. A foto não muda.
//
// Uso (PowerShell):
//   $env:ESPELHO_LICENCA = '<licença válida de public.espelho_fotos_licencas>'
//   node scripts/espelho-fotos/espelhar_continente.mjs [--max 50] [--paralelo 4] [--saida resumo.json]
//
// A licença cria-se pelo conector (validade curta); nunca vai para ficheiros.

const FUNCAO = 'https://ojykpzwqrtusfeakzrna.supabase.co/functions/v1/espelho-fotos';
const licenca = process.env.ESPELHO_LICENCA || '';
if (licenca.length < 24) {
  console.error('Falta ESPELHO_LICENCA.');
  process.exit(2);
}
const arg = (nome, def) => {
  const i = process.argv.indexOf(nome);
  return i > -1 ? process.argv[i + 1] : def;
};
const MAX = Number(arg('--max', '0')) || Infinity;
const PARALELO = Number(arg('--paralelo', '4'));
const SAIDA = arg('--saida', '');

const UA = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0 Safari/537.36';
const espera = (ms) => new Promise((r) => setTimeout(r, ms));

async function listar() {
  const urls = new Set();
  let depois = '';
  for (;;) {
    const r = await fetch(`${FUNCAO}?listar=1&depois=${encodeURIComponent(depois)}`, {
      headers: { 'x-espelho-licenca': licenca },
    });
    if (!r.ok) throw new Error(`listar ${r.status} ${await r.text()}`);
    const { linhas } = await r.json();
    for (const l of linhas) urls.add(l.photo_url);
    if (linhas.length < 500) break;
    depois = linhas[linhas.length - 1].id;
  }
  return [...urls];
}

async function espelhar(url) {
  // Já espelhada? (o GET devolve 302)
  const ja = await fetch(`${FUNCAO}?u=${encodeURIComponent(url)}`, { redirect: 'manual' });
  if (ja.status === 302) return 'ja';
  let origem;
  for (let t = 0; t < 3; t++) {
    origem = await fetch(url, { headers: { 'User-Agent': UA, Accept: 'image/avif,image/webp,image/*,*/*;q=0.8' } });
    if (origem.ok || origem.status === 404) break;
    await espera(1500 * (t + 1));
  }
  if (!origem.ok) return `origem_${origem.status}`;
  const tipo = origem.headers.get('content-type') || '';
  if (!tipo.startsWith('image/')) return 'origem_nao_imagem';
  const bytes = Buffer.from(await origem.arrayBuffer());
  const r = await fetch(`${FUNCAO}?u=${encodeURIComponent(url)}`, {
    method: 'POST',
    headers: { 'x-espelho-licenca': licenca, 'content-type': tipo },
    body: bytes,
  });
  if (!r.ok) return `envio_${r.status}`;
  const j = await r.json();
  return j.ja_existia ? 'ja' : 'novo';
}

const urls = (await listar()).slice(0, MAX);
console.log(`fotos do Continente: ${urls.length}`);
const contagem = {};
const falhas = [];
let feitas = 0;
const t0 = Date.now();
async function trabalhador() {
  for (;;) {
    const url = urls.shift();
    if (!url) return;
    let r;
    try {
      r = await espelhar(url);
    } catch (e) {
      r = 'erro_rede';
    }
    contagem[r] = (contagem[r] || 0) + 1;
    if (r !== 'novo' && r !== 'ja' && falhas.length < 50) falhas.push({ url, r });
    feitas++;
    if (feitas % 250 === 0) {
      console.log(`${feitas} feitas em ${Math.round((Date.now() - t0) / 1000)} s`, JSON.stringify(contagem));
    }
  }
}
await Promise.all(Array.from({ length: PARALELO }, trabalhador));
const resumo = { feitas, segundos: Math.round((Date.now() - t0) / 1000), contagem, falhas };
console.log(JSON.stringify(resumo));
if (SAIDA) (await import('node:fs')).writeFileSync(SAIDA, JSON.stringify(resumo, null, 2));
