const { abrir, semantica, textos, tocar, tocarV } = require('./navegador.js');
const passos = process.argv.slice(2);
(async () => {
  const { b, p, logs } = await abrir();
  await p.goto('https://app.boraguarda.com/', { waitUntil: 'load', timeout: 90000 });
  await p.waitForTimeout(18000);
  await semantica(p);
  await tocar(p, 'Rejeitar', { exato: true });
  await tocar(p, 'Sou Cliente');
  await p.waitForTimeout(4000);
  await tocar(p, 'Agora não', { exato: true });
  await tocarV(p, 'Restaurantes', { exato: true, espera: 6000 });
  await tocarV(p, 'Boom! Burger', { espera: 8000 });
  await tocarV(p, 'Entrega', { exato: true, espera: 9000 });
  let i = 0;
  for (const passo of passos) {
    i++;
    const exato = passo.startsWith('=');
    const t = exato ? passo.slice(1) : passo;
    console.log('>>', t, await tocarV(p, t, { exato, espera: 5000 }));
    await p.screenshot({ path: `p${i}.png` });
    console.log(JSON.stringify((await textos(p)).slice(0, 45)));
  }
  console.log(logs.filter(l => !/cloudflareinsights|firebase|TUNNEL/.test(l)).slice(0, 8).join('\n'));
  await b.close();
})();
