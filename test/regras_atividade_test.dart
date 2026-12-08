// Missão cae-cadastro-2026-12-08: as peças puras do "o que a lei pede" (app e painel).
import 'dart:typed_data';

import 'package:bora_app/screens/admin/admin_codigos_atividade_screen.dart';
import 'package:bora_app/services/regras_atividade_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('texto do CAE: o certo primeiro e os aceites depois', () {
    const codigos = [
      CodigoAtividade(code: '53202', label: 'Entrega ao domicílio', curto: 'entregas ao domicílio'),
      CodigoAtividade(code: '53201', label: 'Postais', curto: 'atividades postais', nivel: 'aceite'),
    ];
    expect(
      textoCaeDoPapel(codigos),
      'Precisas de atividade aberta nas Finanças com o CAE 53202 (entregas ao domicílio). '
      'Também aceitamos: 53201 (atividades postais).',
    );
    expect(textoCaeDoPapel(const []), '');
  });

  test('o que o servidor devolve vira o modelo certo', () {
    final r = MinhasRegras.fromJson({
      'papeis': [
        {
          'papel': 'limpeza',
          'rotulo': 'limpeza',
          'codigos': [
            {'code': '81210', 'label': 'Limpeza geral de edifícios', 'nivel': 'certo'}
          ]
        }
      ],
      'itens': [
        {'chave': 'codigo_atividade', 'rotulo': 'Código', 'estado': 'ok'},
        {'chave': 'seguro_acidentes_trabalho', 'rotulo': 'Seguro', 'estado': 'falta', 'detalhe': ' '},
      ],
      'prazo_ate': '2027-01-07',
      'bloqueado': false,
    });
    expect(r.papeis.single.codigos.single.code, '81210');
    expect(r.emFalta.single.chave, 'seguro_acidentes_trabalho');
    expect(r.emFalta.single.detalhe, isNull);
    expect(r.emFalta.single.eDocumentoNovo, isTrue);
    expect(dataPt(r.prazoAte!), '07/01/2027');
  });

  test('o formato do ficheiro vem dos bytes, não do nome', () {
    expect(extensaoDe(Uint8List.fromList([0x25, 0x50, 0x44, 0x46, 0x2d]), 'x.jpg'), 'pdf');
    expect(extensaoDe(Uint8List.fromList([0xff, 0xd8, 0xff, 0xe0]), 'x.pdf'), 'jpg');
    expect(extensaoDe(Uint8List.fromList([0x89, 0x50, 0x4e, 0x47]), 'x'), 'png');
    expect(extensaoDe(Uint8List.fromList([0, 1, 2, 3]), 'x.png'), isNull);
  });

  test('CSV dos prestadores fora da regra', () {
    final csv = construirCsvRegra([
      {
        'nome': 'Teste',
        'email': 't@boraapp.test',
        'papeis': ['estafeta'],
        'aprovado': true,
        'faltas': [
          {'chave': 'seguro_acidentes_trabalho'}
        ],
        'prazo_ate': '2027-01-07',
        'dias_restantes': 30,
        'bloqueado': false,
        'codigos': ['1519'],
        'codigo_veredito': 'errado',
        'codigo_motivo_admin': 'Falta o CAE 53202.',
      }
    ]);
    final linhas = csv.trim().split('\n');
    expect(linhas.first.split(';'), kCabecalhoCsvRegra);
    expect(linhas[1], contains('Seguro de acidentes de trabalho'));
    expect(linhas[1], contains('1519'));
  });
}
