// B38 · prova das partes puras da Edge pedido-telefone (logica.ts), em Node 22 (tira os tipos).
//   node --experimental-strip-types docs/propostas/nota-90-2026-12-05/b38/prova_logica.mjs
// A assinatura da Zadarma é comparada com uma conta feita À PARTE em Python (a regra do PHP:
// http_build_query + md5 + hmac_sha1 em hexadecimal + base64), escrita aqui como valor fixo:
//   python3 -c "import hashlib,hmac,base64,urllib.parse as u; p={'number':'351936000111','message':\"Bora: Olá Rui (Tasca da Sé) 17,69 €! ~ok* 'x'\"}; e=lambda s:u.quote_plus(s,safe='').replace('~','%7E'); c='&'.join(e(k)+'='+e(p[k]) for k in sorted(p)); print(c); print(base64.b64encode(hmac.new(b'segredo-teste',('/v1/sms/send/'+c+hashlib.md5(c.encode()).hexdigest()).encode(),hashlib.sha1).hexdigest().encode()).decode())"
import assert from 'node:assert/strict';
import { assinaturaZadarma, codigoValido, numeroZadarma, telefonePt, urlencodePhp } from '../../../../supabase/functions/pedido-telefone/logica.ts';

const casos = [];
const ok = (nome, f) => { f(); casos.push(nome); console.log('OK  ' + nome); };

ok('telemóvel: 912 345 678, +351 e 00351 dão +351912345678', () => {
  assert.equal(telefonePt('912 345 678'), '+351912345678');
  assert.equal(telefonePt('+351 912-345-678'), '+351912345678');
  assert.equal(telefonePt('00351912345678'), '+351912345678');
});
ok('telemóvel: fixo, curto e estrangeiro recusados', () => {
  assert.equal(telefonePt('271 123 456'), null);
  assert.equal(telefonePt('91234567'), null);
  assert.equal(telefonePt('+44 7700 900123'), null);
});
ok('código do link: só 64 letras 0-9a-f', () => {
  assert.equal(codigoValido('a'.repeat(64)), true);
  assert.equal(codigoValido('A'.repeat(64)), false);
  assert.equal(codigoValido('a'.repeat(63)), false);
  assert.equal(codigoValido(null), false);
});
ok('número para a Zadarma: só algarismos', () => assert.equal(numeroZadarma('+351936000111'), '351936000111'));
ok('urlencode como o PHP (espaço +, !\'()*~ em %XX)', () => assert.equal(urlencodePhp("a b!'()*~é"), 'a+b%21%27%28%29%2A%7E%C3%A9'));
ok('assinatura Zadarma igual à conta feita à parte em Python', () => {
  const { corpo, assinatura } = assinaturaZadarma('/v1/sms/send/',
    { number: '351936000111', message: "Bora: Olá Rui (Tasca da Sé) 17,69 €! ~ok* 'x'" }, 'segredo-teste');
  assert.equal(corpo, 'message=Bora%3A+Ol%C3%A1+Rui+%28Tasca+da+S%C3%A9%29+17%2C69+%E2%82%AC%21+%7Eok%2A+%27x%27&number=351936000111');
  assert.equal(assinatura, 'YjEwMjgxMzc2YWI3ZTMxOTc4NjZkNmVjOWRjNzg5NGY0MzViNDRlMQ==');
});
console.log(`== ${casos.length} OK`);
