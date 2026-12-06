// deno test supabase/functions/_shared/recibo_verde_robo_test.ts
import { assertEquals } from 'https://deno.land/std@0.224.0/assert/mod.ts';
import { decidirRecibo, lerLeituraRecibo } from './recibo_verde_robo.ts';

const leituraBoa = () => lerLeituraRecibo({
  e_recibo_verde: true, legivel: true, nif_emitente: '123 456 789', nif_adquirente: '519686233',
  data_emissao: '2026-12-02', mes_servico: 11, valor_base: '24,75', valor_total: 24.75, confianca: 0.95,
})!;

const entrada = (over: Record<string, unknown> = {}) => ({
  leitura: leituraBoa(), nifConta: '123456789', nifAdquirente: '519686233',
  nomeAdquirente: 'Danilo Fulfaro da Silva - Unipessoal Lda', valorEsperado: 24.75, ano: 2026, mes: 11,
  hoje: '2026-12-04', confiancaMin: 0.85, ...over,
});

Deno.test('recibo certo: aprova sozinho', () => {
  const v = decidirRecibo(entrada());
  assertEquals(v.estado, 'aprovado');
  assertEquals(v.ok, true);
});

Deno.test('lê valores com vírgula e NIF com espaços', () => {
  const l = leituraBoa();
  assertEquals(l.valor_base, 24.75);
  assertEquals(l.nif_emitente, '123456789');
});

Deno.test('NIF de outra pessoa: recusa e explica', () => {
  const v = decidirRecibo(entrada({ nifConta: '999999990' }));
  assertEquals(v.estado, 'recusado');
  assertEquals(v.nif_bate, false);
  assertEquals(v.motivo_pt.includes('teu NIF'), true);
});

Deno.test('adquirente errado: diz a quem passar', () => {
  const v = decidirRecibo(entrada({ leitura: { ...leituraBoa(), nif_adquirente: '322151171' } }));
  assertEquals(v.estado, 'recusado');
  assertEquals(v.motivo_pt.includes('519686233'), true);
});

Deno.test('valor que não bate: mostra os dois valores', () => {
  const v = decidirRecibo(entrada({ valorEsperado: 30 }));
  assertEquals(v.estado, 'recusado');
  assertEquals(v.motivo_pt.includes('30,00 €'), true);
  assertEquals(v.motivo_pt.includes('24,75 €'), true);
});

Deno.test('diferença de 5 cêntimos ainda bate', () => {
  assertEquals(decidirRecibo(entrada({ valorEsperado: 24.80 })).estado, 'aprovado');
});

Deno.test('data antes do mês: recusa', () => {
  const v = decidirRecibo(entrada({ leitura: { ...leituraBoa(), data_emissao: '2026-10-20', mes_servico: null } }));
  assertEquals(v.estado, 'recusado');
  assertEquals(v.data_bate, false);
});

Deno.test('mês do serviço errado: recusa', () => {
  const v = decidirRecibo(entrada({ leitura: { ...leituraBoa(), mes_servico: 10 } }));
  assertEquals(v.estado, 'recusado');
  assertEquals(v.motivo_pt.includes('outubro'), true);
});

Deno.test('ilegível ou não é recibo: pede foto nítida', () => {
  const v = decidirRecibo(entrada({ leitura: { ...leituraBoa(), legivel: false } }));
  assertEquals(v.estado, 'recusado');
  assertEquals(v.motivo_pt.includes('foto nítida'), true);
});

Deno.test('pouca certeza sem problemas: fica para ver à mão', () => {
  const v = decidirRecibo(entrada({ leitura: { ...leituraBoa(), confianca: 0.5 } }));
  assertEquals(v.estado, 'duvida');
  assertEquals(v.ok, null);
});

Deno.test('conta sem NIF: não aprova sozinho', () => {
  assertEquals(decidirRecibo(entrada({ nifConta: null })).estado, 'duvida');
});

Deno.test('lerLeituraRecibo recusa lixo', () => {
  assertEquals(lerLeituraRecibo(null), null);
  assertEquals(lerLeituraRecibo([1, 2]), null);
});
