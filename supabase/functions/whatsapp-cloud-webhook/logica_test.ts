import { assert, assertEquals } from 'https://deno.land/std@0.224.0/assert/mod.ts';
import * as L from './logica.ts';

async function assinar(corpo: string, segredo: string) {
  const enc = new TextEncoder();
  const k = await crypto.subtle.importKey('raw', enc.encode(segredo), { name: 'HMAC', hash: 'SHA-256' }, false, ['sign']);
  const s = new Uint8Array(await crypto.subtle.sign('HMAC', k, enc.encode(corpo)));
  return 'sha256=' + [...s].map((x) => x.toString(16).padStart(2, '0')).join('');
}

Deno.test('assinatura: só a certa passa', async () => {
  const corpo = '{"object":"whatsapp_business_account","entry":[]}';
  const boa = await assinar(corpo, 'segredo-de-ensaio');
  assert(await L.assinaturaValida(corpo, boa, 'segredo-de-ensaio'));
  assert(!(await L.assinaturaValida(corpo + ' ', boa, 'segredo-de-ensaio')));      // corpo mexido
  assert(!(await L.assinaturaValida(corpo, boa, 'outro')));                        // segredo errado
  assert(!(await L.assinaturaValida(corpo, null, 'segredo-de-ensaio')));           // sem cabeçalho
  assert(!(await L.assinaturaValida(corpo, boa, '')));                             // sem segredo nunca passa
  assert(!(await L.assinaturaValida(corpo, boa.replace('sha256=', 'sha1='), 'segredo-de-ensaio')));
});

const aviso = {
  object: 'whatsapp_business_account',
  entry: [{ id: 'WABA', changes: [{ field: 'messages', value: {
    messaging_product: 'whatsapp', metadata: { phone_number_id: '1' },
    contacts: [{ wa_id: '351900000001', profile: { name: 'Cliente Ensaio' } }],
    messages: [
      { from: '351900000001', id: 'wamid.A', timestamp: '1766275200', type: 'text', text: { body: 'quero ovos' } },
      { from: '351900000001', id: 'wamid.B', timestamp: '1766275201', type: 'interactive', interactive: { type: 'button_reply', button_reply: { id: 'mbway', title: 'MB Way' } } },
      { from: '351900000001', id: 'wamid.C', timestamp: '1766275202', type: 'audio', audio: { id: 'MEDIA1', mime_type: 'audio/ogg' } },
      { from: '351900000002', id: 'wamid.G', timestamp: '1766275203', type: 'text', text: { body: 'num grupo' }, group_id: 'G1' },
      { from: '351900000001', id: 'wamid.D', timestamp: '1766275204', type: 'location', location: { latitude: 40.53, longitude: -7.26 } },
    ],
    statuses: [{ id: 'wamid.S', status: 'failed', errors: [{ code: 131047, title: 'Re-engagement message' }] }],
  } }] }],
};

Deno.test('ler aviso: mensagens, botões, áudio, localização; grupos fora', () => {
  const { mensagens, estados } = L.lerAviso(aviso);
  assertEquals(mensagens.map((m) => m.msg_id), ['wamid.A', 'wamid.B', 'wamid.C', 'wamid.D']);
  assertEquals(mensagens[0].texto, 'quero ovos');
  assertEquals(mensagens[0].nome, 'Cliente Ensaio');
  assertEquals(mensagens[0].ts, new Date(1766275200 * 1000).toISOString());
  assertEquals(mensagens[1].texto, 'MB Way');
  assertEquals(mensagens[2].tipo, 'audio');
  assert(mensagens[2].texto.startsWith('[a pessoa mandou uma nota de voz'));
  assertEquals(mensagens[2].media_id, 'MEDIA1');
  assert(mensagens[3].texto.includes('40.53'));
  assertEquals(estados, [{ msg_id: 'wamid.S', estado: 'failed', erro: '131047 Re-engagement message' }]);
});

Deno.test('ler aviso: outro objeto não conta', () => {
  assertEquals(L.lerAviso({ object: 'page', entry: aviso.entry }).mensagens.length, 0);
});

Deno.test('partir texto longo e contador', () => {
  assertEquals(L.partirTexto(''), []);
  assertEquals(L.partirTexto('olá'), ['olá']);
  const longo = ('linha de teste\n').repeat(600);
  const partes = L.partirTexto(longo);
  assert(partes.length >= 2 && partes.every((p) => p.length <= 4000));
  assert(!L.alarmeDoContador(799));
  assert(L.alarmeDoContador(800));
  assert(!L.alarmeDoContador(801));
  assert(L.alarmeDoContador(850));
  assertEquals(L.corpoTexto('+351 900 000 001', 'x').to, '351900000001');
});
