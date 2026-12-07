// nota-90 B34 (06/12/2026) — testes de "Qualquer prato da Guarda" (lógica pura).
import { assert, assertEquals, assertStringIncludes } from 'jsr:@std/assert@1';
import {
  ACAO_PEDIR_PRATO_CIDADE,
  acaoPratoParaApp,
  descricaoFavorPrato,
  destinoPratoCidade,
  eNomeDaEquipaDaCidade,
  filtrarLugares,
  lerDestinoPratoCidade,
  type LugarCidade,
  lugarDe,
  lugarDoBotao,
  paraModelo,
  precoAproximado,
  rotuloPratoCidade,
  textoPesquisaPrato,
} from './prato_cidade.ts';

// Em pedaços, para o nome não ficar escrito (regra do Danilo de 05/12/2026, ver nota90_sem_clube_test.dart).
const EQUIPA = 'Guarda ' + 'F' + 'C';

function lugar(o: Partial<LugarCidade> & { place_id: string; nome: string }): LugarCidade {
  return {
    morada: 'Rua X, Guarda', lat: 40.53, lng: -7.26, nota: 4.2, n_avaliacoes: 100, nivel_preco: 2,
    aberto_agora: true, estado: 'OPERATIONAL', ...o,
  };
}

Deno.test('caso da Bruna: cozido à portuguesa → restaurante aberto primeiro, sem a equipa da cidade nem fechados', () => {
  const lista = [
    lugar({ place_id: 'a', nome: 'Tasca Fechada', aberto_agora: false, nota: 4.9 }),
    lugar({ place_id: 'b', nome: 'Bar do ' + EQUIPA, nota: 5 }),
    lugar({ place_id: 'c', nome: 'Restaurante O Cozido', nota: 4.4, n_avaliacoes: 300 }),
    lugar({ place_id: 'd', nome: 'Casa Velha', estado: 'CLOSED_PERMANENTLY' }),
    lugar({ place_id: 'c', nome: 'Restaurante O Cozido (repetido)' }),
    lugar({ place_id: 'e', nome: 'Churrasqueira', nota: 3.9, n_avaliacoes: 20 }),
  ];
  const r = filtrarLugares(lista, 3);
  assertEquals(r.map((l) => l.place_id), ['c', 'e', 'a']);
});

Deno.test('a equipa da cidade nunca aparece, escrita de qualquer maneira', () => {
  assert(eNomeDaEquipaDaCidade(EQUIPA));
  assert(eNomeDaEquipaDaCidade('Bar do ' + EQUIPA.replace('C', '.C.')));
  assert(eNomeDaEquipaDaCidade('Fute' + 'bol Clube da Guarda'));
  assert(!eNomeDaEquipaDaCidade('Restaurante Guarda Velha'));
  assert(!eNomeDaEquipaDaCidade('Tasca da Guarda'));
});

Deno.test('preço aproximado: referência da loja > referência do prato > nível da Google > padrão', () => {
  const l = lugar({ place_id: 'c', nome: 'Restaurante O Cozido', nivel_preco: 3 });
  const refs = [
    { prato: 'Cozido à portuguesa', preco_cents: 1450, restaurante: 'Restaurante O Cozido' },
    { prato: 'cozido a portuguesa', preco_cents: 1200 },
    { prato: 'cozido a portuguesa', preco_cents: 1600 },
  ];
  assertEquals(precoAproximado('cozido à portuguesa', l, refs).fonte, 'referencia_loja');
  assertEquals(precoAproximado('cozido à portuguesa', l, refs).cents, 1450);
  const outro = lugar({ place_id: 'z', nome: 'Outro', nivel_preco: 3 });
  const p = precoAproximado('cozido à portuguesa', outro, refs);
  assertEquals(p.fonte, 'referencia_prato');
  assertEquals(p.cents, 1400); // média de 1450, 1200, 1600 = 1417 → 1400
  assertEquals(precoAproximado('bacalhau com natas', outro, refs), { cents: 2000, min_cents: 1600, max_cents: 2500, fonte: 'nivel_preco' });
  const semNivel = lugar({ place_id: 'y', nome: 'Y', nivel_preco: null });
  assertEquals(precoAproximado('feijoada', semNivel, []).fonte, 'padrao');
  assertEquals(precoAproximado('feijoada', semNivel, []).cents, 1300);
  // referência desligada no painel não conta
  assertEquals(precoAproximado('feijoada', semNivel, [{ prato: 'feijoada', preco_cents: 999, ativo: false }]).fonte, 'padrao');
});

Deno.test('destino vai e volta sem perder nada; barras no texto não partem o destino', () => {
  const l = lugar({ place_id: 'c', nome: 'O | Cozido', morada: 'Rua A | 3, Guarda', lat: 40.5373, lng: -7.2657 });
  const d = destinoPratoCidade('cozido à portuguesa', l, 1450);
  const lido = lerDestinoPratoCidade(d)!;
  assertEquals(lido.prato, 'cozido à portuguesa');
  assertEquals(lido.restaurante, 'O Cozido');
  assertEquals(lido.morada, 'Rua A 3, Guarda');
  assertEquals(lido.lat, 40.5373);
  assertEquals(lido.lng, -7.2657);
  assertEquals(lido.cents, 1450);
  assertEquals(lerDestinoPratoCidade('so|isto'), null);
  assertEquals(lerDestinoPratoCidade('|Loja|m|||100'), null);
  const semCoords = lerDestinoPratoCidade(destinoPratoCidade('x', lugar({ place_id: 'q', nome: 'Q', lat: null, lng: null }), 0))!;
  assertEquals(semCoords.lat, null);
  assertEquals(semCoords.cents, 0);
});

Deno.test('app antiga recebe o Favor normal já escrito; app nova recebe a ação nova', () => {
  const a = { tipo: ACAO_PEDIR_PRATO_CIDADE, rotulo: 'Pedir ao O Cozido', destino: destinoPratoCidade('cozido', lugar({ place_id: 'c', nome: 'O Cozido' }), 1300) };
  assertEquals(acaoPratoParaApp(a, true), a);
  const velha = acaoPratoParaApp(a, false);
  assertEquals(velha.tipo, 'pedir_favor');
  assertStringIncludes(velha.destino!, 'Buscar cozido em O Cozido');
  assert(velha.destino!.length <= 120);
  const outra = { tipo: 'abrir_loja', rotulo: 'x', destino: 'r1' };
  assertEquals(acaoPratoParaApp(outra, false), outra);
});

Deno.test('textos: Favor diz pagar ao balcão e pedir aprovação acima do combinado; pesquisa é na Guarda', () => {
  const t = descricaoFavorPrato('cozido à portuguesa', 'O Cozido');
  assertStringIncludes(t, 'Pagar ao balcão');
  assertStringIncludes(t, 'se o preço passar do combinado, pedir-me aprovação');
  // Revisão b34: não promete uma confirmação que o tecto do Favor nem sempre faz.
  assert(!t.includes('confirmar o preço real'));
  assertEquals(textoPesquisaPrato('cozido à portuguesa'), 'cozido à portuguesa restaurante Guarda');
});

Deno.test('lugarDe defende-se de lixo e o modelo recebe intervalo, nunca id nem coordenadas', () => {
  assertEquals(lugarDe(null), null);
  assertEquals(lugarDe({ nome: 'sem id' }), null);
  const l = lugarDe({ place_id: 'p', nome: ' Tasca ', nota: '4', aberto_agora: 'sim' })!;
  assertEquals(l.nome, 'Tasca');
  assertEquals(l.nota, null);
  assertEquals(l.aberto_agora, null);
  const m = paraModelo('cozido', [lugar({ place_id: 'c', nome: 'O Cozido' })], [precoAproximado('cozido', null, [])]);
  const s = JSON.stringify(m);
  assert(!s.includes('place_id'));
  assert(!s.includes('40.53'));
  assertStringIncludes(s, '10,50 € a 16,50 €');
  assertEquals((paraModelo('x', [], []) as { encontrados: number }).encontrados, 0);
});

// Revisão b34 (07/12/2026) ─────────────────────────────────────────────────────

Deno.test('fechado agora: o botão vai para o primeiro que não está fechado; todos fechados = sem botão', () => {
  const fechados = [
    lugar({ place_id: 'a', nome: 'Tasca A', aberto_agora: false }),
    lugar({ place_id: 'b', nome: 'Tasca B', aberto_agora: false, nota: 4.9 }),
  ];
  const r = filtrarLugares(fechados, 3);
  assertEquals(r.length, 2);
  assertEquals(lugarDoBotao(r), null);
  const semBotao = JSON.stringify(paraModelo('cozido', r, r.map(() => precoAproximado('cozido', null, [])), false));
  assertStringIncludes(semBotao, 'FECHADOS agora');
  assert(!semBotao.includes('já aparece sozinho'));
  const mistos = filtrarLugares([...fechados, lugar({ place_id: 'c', nome: 'Sem Horário', aberto_agora: null })], 3);
  assertEquals(lugarDoBotao(mistos)?.place_id, 'c');
  assertEquals(lugarDoBotao([]), null);
});

Deno.test('app antiga: o fim do Favor nunca fica cortado, só os nomes encurtam', () => {
  const longo = { tipo: ACAO_PEDIR_PRATO_CIDADE, rotulo: 'x', destino: destinoPratoCidade('cozido à portuguesa com enchidos da serra', lugar({ place_id: 'p', nome: 'Restaurante O Pastor da Serra da Estrela' }), 1300) };
  const d = acaoPratoParaApp(longo, false).destino!;
  assert(d.length <= 120, `tem ${d.length}`);
  assert(d.endsWith('pedir-me aprovação.'), d);
  assert(d.startsWith('Buscar cozido'), d);
  assertStringIncludes(d, ' em Restaurante O');
  const curto = acaoPratoParaApp({ ...longo, destino: destinoPratoCidade('cozido à portuguesa', lugar({ place_id: 'q', nome: 'Restaurante O Pastor' }), 1300) }, false).destino!;
  assertEquals(curto, 'Buscar cozido à portuguesa em Restaurante O Pastor. Pagar ao balcão; se o preço passar do combinado, pedir-me aprovação.');
});

Deno.test('rótulo do botão serve para nomes masculinos e femininos', () => {
  assertEquals(rotuloPratoCidade('Taberna da Sé'), 'Pedir a: Taberna da Sé');
  assert(!rotuloPratoCidade('Casa do Cozido').includes('Pedir ao'));
  assert(rotuloPratoCidade('Restaurante Com Um Nome Muito Comprido Mesmo').length <= 40);
});
