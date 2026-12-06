// Teste da página do convite (nota-90 A2). Correr com:
//   node --test docs/propostas/nota-90-2026-12-05/a2/site/convite.test.js
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const c = require('./c/convite.js');

const IPHONE =
  'Mozilla/5.0 (iPhone; CPU iPhone OS 18_1 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.1 Mobile/15E148 Safari/604.1';
const ANDROID =
  'Mozilla/5.0 (Linux; Android 14; SM-A366B) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36';
const WINDOWS =
  'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36';
const MAC =
  'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.1 Safari/605.1.15';

test('reconhece iPhone, Android e computador', () => {
  assert.equal(c.plataformaDe(IPHONE, 5), 'ios');
  assert.equal(c.plataformaDe(ANDROID, 5), 'android');
  assert.equal(c.plataformaDe(WINDOWS, 0), 'outro');
  assert.equal(c.plataformaDe(MAC, 0), 'outro');
  // O iPad apresenta-se como Mac, mas tem ecrã de toque.
  assert.equal(c.plataformaDe(MAC, 5), 'ios');
  assert.equal(c.plataformaDe('', 0), 'outro');
  assert.equal(c.plataformaDe(undefined, undefined), 'outro');
});

test('iPhone vai para a App Store', () => {
  const pedido = c.lerPedido('/c/BORA-ANA-1A2B', '');
  assert.equal(c.destino(pedido, c.plataformaDe(IPHONE, 5)),
    'https://apps.apple.com/app/id6809954739');
});

test('Android vai para a Play Store, sem referrer (o código vai no link da app)', () => {
  const pedido = c.lerPedido('/c/bora-ana-1a2b', '');
  const url = new URL(c.destino(pedido, c.plataformaDe(ANDROID, 5)));
  assert.equal(url.origin + url.pathname, 'https://play.google.com/store/apps/details');
  assert.equal(url.searchParams.get('id'), 'pt.boraapp.bora');
  assert.equal(url.searchParams.get('referrer'), null);
});

test('"Já tenho a app" abre a app com o código: pt.boraapp.bora://convite/<código>', () => {
  assert.equal(c.linkDaApp(c.lerPedido('/c/bora-ana-1a2b', '')),
    'pt.boraapp.bora://convite/BORA-ANA-1A2B');
  assert.equal(c.linkDaApp(c.lerPedido('/c/BORA-ANA-1A2B', '?loja=rest_12')),
    'pt.boraapp.bora://convite/BORA-ANA-1A2B?loja=rest_12');
  assert.equal(c.linkDaApp(c.lerPedido('/c/%3Cscript%3E', '')), null);
  assert.equal(c.linkDaApp({ codigo: 'x" onload="' }), null);
  assert.equal(c.linkDaApp(null), null);
});

test('computador vai para app.boraguarda.com/?c=<código>', () => {
  const pedido = c.lerPedido('/c/BORA-ANA-1A2B/', '');
  assert.equal(c.destino(pedido, c.plataformaDe(WINDOWS, 0)),
    'https://app.boraguarda.com/?c=BORA-ANA-1A2B');
});

test('destino opcional ?loja=<id> segue no endereço da web', () => {
  const pedido = c.lerPedido('/c/BORA-ANA-1A2B', '?loja=rest_12');
  assert.deepEqual(pedido, { codigo: 'BORA-ANA-1A2B', loja: 'rest_12' });
  assert.equal(c.destino(pedido, 'outro'),
    'https://app.boraguarda.com/?c=BORA-ANA-1A2B&loja=rest_12');
  // Loja com caracteres estranhos é ignorada.
  assert.equal(c.lerPedido('/c/BORA-ANA-1A2B', '?loja=../../x').loja, null);
});

test('código inválido: leva à loja ou à app sem convite, nunca a outro sítio', () => {
  for (const mau of ['/c/%3Cscript%3E', '/c/a', '/c/' + 'A'.repeat(40), '/c/a%20b', '/c/%E0%A4%A', '/outra']) {
    const pedido = c.lerPedido(mau, '');
    assert.equal(pedido.codigo, null, mau);
    assert.equal(c.destino(pedido, 'android'),
      'https://play.google.com/store/apps/details?id=pt.boraapp.bora');
    assert.equal(c.destino(pedido, 'outro'), 'https://app.boraguarda.com/');
    assert.equal(c.destino(pedido, 'ios'), 'https://apps.apple.com/app/id6809954739');
  }
  // Mesmo que alguém passe um objeto mal formado diretamente.
  assert.equal(c.destino({ codigo: 'x" onload="', loja: 'y&z' }, 'outro'),
    'https://app.boraguarda.com/');
});

test('também aceita o código em ?c= (quando o site não reescreve /c/*)', () => {
  assert.equal(c.lerPedido('/c/', '?c=bora-ana-1a2b').codigo, 'BORA-ANA-1A2B');
});

test('mostra só o primeiro nome de quem convidou', () => {
  assert.equal(c.primeiroNome('Ana Maria Silva'), 'Ana');
  assert.equal(c.primeiroNome('  João  '), 'João');
  assert.equal(c.primeiroNome('ana@exemplo.pt'), null);
  assert.equal(c.primeiroNome('912345678'), null);
  assert.equal(c.primeiroNome('<b>x</b>'), null);
  assert.equal(c.primeiroNome(''), null);
  assert.equal(c.primeiroNome(null), null);
});

test('textos: com convite válido diz o nome e os valores do servidor', () => {
  const t = c.textos({
    ativo: true, valido: true, primeiro_nome: 'Ana Silva',
    premio_amigo_cents: 500, minimo_cents: 1000,
  }, 'ios');
  assert.equal(t.titulo, 'Ana convidou-te para a Bora');
  assert.match(t.oferta, /5,00 €/);
  assert.match(t.oferta, /10,00 €/);
  assert.equal(t.botao, 'Copiar o código e abrir a App Store');
  assert.equal(t.comConvite, true);
});

test('textos: desligado, inválido ou sem resposta não promete prémio', () => {
  for (const r of [null, { ativo: false, valido: true, primeiro_nome: 'Ana', premio_amigo_cents: 500, minimo_cents: 1000 },
    { ativo: true, valido: false }]) {
    const t = c.textos(r, 'android');
    assert.equal(t.titulo, 'Bora: entregas na Guarda');
    assert.doesNotMatch(t.oferta, /€/);
    assert.equal(t.comConvite, false);
    assert.equal(t.botao, 'Abrir na Play Store');
  }
  assert.equal(c.textos(null, 'outro').botao, 'Abrir a Bora');
  // Android com convite válido: copia o código antes de ir à Play Store.
  assert.equal(c.textos({ ativo: true, valido: true, premio_amigo_cents: 500, minimo_cents: 1000 },
    'android').botao, 'Copiar o código e abrir a Play Store');
});

test('a página não traz chaves, nem dependências de fora, nem frases proibidas', () => {
  for (const f of ['c/convite.js', 'c/index.html']) {
    const texto = fs.readFileSync(path.join(__dirname, f), 'utf8');
    assert.doesNotMatch(texto, /eyJ[A-Za-z0-9_-]{10,}/, f + ': parece uma chave');
    assert.doesNotMatch(texto, /sb_(publishable|secret)_/, f + ': parece uma chave');
    assert.doesNotMatch(texto, /supabase\.co/, f + ': endereço do servidor escrito à mão');
    assert.doesNotMatch(texto, /<script[^>]+src="https?:/i, f + ': script de fora');
    assert.doesNotMatch(texto, /<link[^>]+href="https?:/i, f + ': folha de estilos de fora');
    assert.doesNotMatch(texto, /só o Bora tem|nenhuma outra app/i, f);
    assert.doesNotMatch(texto, /innerHTML/, f + ': texto do servidor só por textContent');
  }
});
