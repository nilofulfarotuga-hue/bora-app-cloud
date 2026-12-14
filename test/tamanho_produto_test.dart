// Missão estafeta-nao-se-engana (14/12/2026): tamanhoDoNome() em Dart tem de
// dar EXATAMENTE o mesmo que public.tamanho_do_produto() no servidor.
//
// Os valores esperados foram lidos do servidor a 14/12/2026 ~19:00 com:
//   select n, public.tamanho_do_produto(n) from (values (...)) ex(n);
// (prova no e2e_log, fluxo estafeta-nao-se-engana-2026-12-14, passo b1.2).
import 'package:bora_app/services/tamanho_produto.dart';
import 'package:flutter_test/flutter_test.dart';

const Map<String, String?> kDoServidor = {
  'Pantene - Champô Nutri-Plex Anticaspa, 225ml': '225 ml',
  'Carapau Médio': 'MÉDIO',
  // Lidos do servidor a 14/12/2026 ~19:20 (B6, um exemplo de cada loja).
  'Leite UHT Inteiro Mimosa (emb. 1 lt)': '1 L',
  'GEL BANHO COSMIA BIO:NUTRITIVO AZEITE 250ML': '250 ml',
  'Iogurte Natural Pack 8 Danone 120G': 'pack 8 · 120 g',
  'Ice Tea Manga 33cl': '33 cl',
  'Ovos grandes (classe L) — 60 ovos': 'GRANDE',
  'SKINCEUT CLEAN EQUALIZINGTONER 200ML': '200 ml',
  'Fluimucil, 600 mg x 20 comp eferv': null,
  'Lombo Porco Temperado Kg': null,
  'Fita Adesiva Hansaplast 5Mx1,25Cm': null,
  'Carapau Pequeno (ao peso)': 'PEQUENO',
  'Cerveja Super Bock 6 x 33 cl': '6 x 33 cl',
  'Cerveja Sagres 6x33cl': '6 x 33 cl',
  'Arroz Agulha 1 kg': '1 kg',
  'Azeite Gallo 1,5 L': '1,5 L',
  'Detergente Skip 40 doses': '40 doses',
  'Ovos Classe M 12 un': '12 un',
  'Pizza Familiar': 'FAMILIAR',
  'Batata Frita Grande': 'GRANDE',
  'Toalhitas pack 3 15 ml': 'pack 3 · 15 ml',
  'Lenços Pack de 6': 'pack 6',
  'Iogurte 4x125g': '4 x 125 g',
  'Água 1.5lt': '1.5 L',
  'Leite Mimosa 1L': '1 L',
  'Queijo 200 gr': '200 g',
  'Atum 3 x 80 g': '3 x 80 g',
  'Café 10 cápsulas': '10 cápsulas',
  'Bolachas 200g Grandes': '200 g · GRANDE',
  'Pizza 4 queijos': null,
  'Frango Inteiro kg': null,
  'Coca-Cola Lata 33cl': '33 cl',
  'Papel Higiénico 12 Rolos': '12 rolos',
  'Pão Médio 60g': '60 g · MÉDIO',
  'Sumol Ananás Lata 33cl': '33 cl',
  'Ben-u-ron 500 mg 20 comprimidos': '20 comprimidos',
  'Vinho 0,75L': '0,75 L',
  'Manteiga 250 G': '250 g',
  'Nestum 2 un x 300g': '2 un',
};

void main() {
  test('tamanhoDoNome dá o mesmo que o SQL em todos os exemplos da missão', () {
    for (final e in kDoServidor.entries) {
      expect(tamanhoDoNome(e.key), e.value, reason: e.key);
    }
  });

  test('nome vazio ou nulo: sem tamanho', () {
    expect(tamanhoDoNome(null), isNull);
    expect(tamanhoDoNome(''), isNull);
    expect(tamanhoDoNome('Big Mac'), isNull);
  });

  test('letra P/M/G e o tamanho sem a palavra', () {
    expect(letraPmg('MÉDIO'), 'M');
    expect(letraPmg('PEQUENO'), 'P');
    expect(letraPmg('200 g · GRANDE'), 'G');
    expect(letraPmg('Médio (Medium)'), 'M');
    expect(letraPmg('Grande'), 'G');
    expect(letraPmg('FAMILIAR'), isNull);
    expect(letraPmg('225 ml'), isNull);
    expect(palavraPmg('M'), 'MÉDIO');
    expect(tamanhoSemPmg('60 g · MÉDIO'), '60 g');
    expect(tamanhoSemPmg('MÉDIO'), isNull);
    expect(tamanhoSemPmg('225 ml'), '225 ml');
  });

  test('resposta da RPC estafeta_info_itens → mapa por produto', () {
    final m = EstafetaInfoItensService.deResposta([
      {
        'product_id': 'int-5c49',
        'nome': 'Pantene 225ml',
        'tamanho': '225 ml',
        'foto': 'https://x/p.jpg',
        'outros_tamanhos': ['500 ml'],
      },
      {
        'product_id': 'int-b323',
        'nome': 'Carapau Médio',
        'tamanho': 'MÉDIO',
        'foto': null,
        'outros_tamanhos': ['PEQUENO'],
      },
      {'product_id': '', 'tamanho': 'x'},
      'lixo',
    ]);
    expect(m.keys, ['int-5c49', 'int-b323']);
    expect(m['int-5c49']!.tamanho, '225 ml');
    expect(m['int-5c49']!.outrosTamanhos, ['500 ml']);
    expect(m['int-b323']!.outrosTamanhos, ['PEQUENO']);
    expect(EstafetaInfoItensService.deResposta(null), isEmpty);
  });
}
