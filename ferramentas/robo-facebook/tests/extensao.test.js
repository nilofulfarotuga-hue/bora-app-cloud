// node --test ferramentas/robo-facebook/tests/extensao.test.js
const test = require('node:test');
const assert = require('node:assert');
const fs = require('node:fs');
const path = require('node:path');
const EXT = path.join(__dirname, '..', 'vigia-facebook-bora');
const C = require(path.join(EXT, 'content.js'));

test('canal pelo endereço e pelas pistas do ecrã', () => {
  assert.equal(C.canalPeloUrl('https://business.facebook.com/latest/inbox/messenger?asset_id=1'), 'facebook_messenger');
  assert.equal(C.canalPeloUrl('https://business.facebook.com/latest/inbox/instagram_direct?x=1'), 'instagram_dm');
  assert.equal(C.canalPeloUrl('https://business.facebook.com/latest/inbox/facebook?x=1', 'Ovos frescos'), 'facebook_comentario');
  assert.equal(C.canalPeloUrl('https://business.facebook.com/latest/inbox/facebook?x=1', 'publicou em /groups/ Negocios na guarda'), 'facebook_comentario_grupo');
  assert.equal(C.canalPeloUrl('https://business.facebook.com/latest/inbox/all?thread_type=FB_MESSAGE'), 'facebook_messenger');
  assert.equal(C.canalPeloUrl('https://business.facebook.com/latest/inbox/all?thread_type=IG_COMMENT'), 'instagram_comentario');
  assert.equal(C.canalPeloUrl('https://business.facebook.com/latest/inbox/all', 'nada'), null);
});

test('tempo da lista em minutos', () => {
  const agora = new Date(2026, 11, 14, 16, 30);
  assert.equal(C.minutosDesde('agora', agora), 0);
  assert.equal(C.minutosDesde('5 min', agora), 5);
  assert.equal(C.minutosDesde('2 h', agora), 120);
  assert.equal(C.minutosDesde('13:33', agora), 177);
  assert.equal(C.minutosDesde('sex', agora), null);
});

test('só as mensagens da pessoa depois da última da página', () => {
  const m = [{ texto: 'Boas', dePagina: false }, { texto: 'Olá! Em que posso ajudar?', dePagina: true },
             { texto: 'Como encomendo', dePagina: false }, { texto: 'os ovos?', dePagina: false }];
  assert.deepEqual(C.ultimasDaPessoa(m), ['Como encomendo', 'os ovos?']);
  assert.deepEqual(C.ultimasDaPessoa(m.slice(0, 2)), []);
  assert.deepEqual(C.contextoPapeis(m, 2), [['user', 'Como encomendo'], ['user', 'os ovos?']]);
});

test('id da conversa no endereço', () => {
  assert.equal(C.idDaConversa('https://business.facebook.com/latest/inbox/all?selected_item_id=123&x=1'), '123');
  assert.equal(C.idDaConversa('https://business.facebook.com/latest/inbox/all'), null);
});

test('manifesto válido, só a caixa do Business Suite e a porta 8793; nunca o WhatsApp', () => {
  const m = JSON.parse(fs.readFileSync(path.join(EXT, 'manifest.json'), 'utf8'));
  assert.equal(m.manifest_version, 3);
  assert.deepEqual(m.content_scripts[0].matches, ['https://business.facebook.com/latest/inbox/*']);
  assert.ok(m.host_permissions.includes('http://127.0.0.1:8793/*'));
  for (const f of ['manifest.json', 'background.js', 'content.js']) {
    const t = fs.readFileSync(path.join(EXT, f), 'utf8');
    assert.ok(!/web\.whatsapp\.com/.test(t.replace(/Nunca abre[^\n]*WhatsApp[^\n]*/gi, '').replace(/\/\*[\s\S]*?\*\//g, '').replace(/\/\/[^\n]*/g, '')), f + ' fala com o WhatsApp');
    assert.ok(!/127\.0\.0\.1:879[0-2]/.test(t), f + ' usa a porta de outro robô');
  }
});
