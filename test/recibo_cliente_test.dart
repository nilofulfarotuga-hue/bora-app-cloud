// fecho-20-12, bloco 6 — modelo intermediário: o prestador passa o recibo verde ao cliente.
import 'dart:typed_data';

import 'package:bora_app/screens/admin/admin_recibos_cliente_section.dart';
import 'package:bora_app/services/recibo_cliente_service.dart';
import 'package:bora_app/widgets/passa_recibo_ao_cliente.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _linha({String? nif, String cat = 'casa'}) => {
      'categoria': cat,
      'booking_id': '11111111-1111-4111-8111-111111111111',
      'valor_total_cents': 2500,
      'descricao': 'Montagem de móvel',
      'cliente_nome': 'Maria Silva',
      'cliente_nif': nif,
    };

void main() {
  test('lê a lista do servidor: nome, NIF ou consumidor final, valor total', () {
    final l = ReciboClienteService.lerLista([_linha(nif: '123456789'), _linha()]);
    expect(l.length, 2);
    expect(l[0].textoNif, 'NIF 123456789');
    expect(l[1].textoNif, 'Consumidor final');
    expect(l[0].textoValor, '25,00 €');
    expect(l[0].clienteNome, 'Maria Silva');
  });

  test('só as 3 categorias do modelo; lixo e servidor antigo dão lista vazia', () {
    expect(ReciboClienteService.lerLista([_linha(cat: 'entregas')]), isEmpty);
    expect(ReciboClienteService.lerLista(null), isEmpty);
    expect(ReciboClienteService.lerLista({'erro': 1}), isEmpty);
  });

  test('o caminho é {user}/{categoria}-{serviço}.{ext}', () {
    expect(ReciboClienteService.caminho('u1', 'casa', 'b1', 'pdf'), 'u1/casa-b1.pdf');
  });

  test('anexar: envia o ficheiro e só depois anexa; recusa tipo e tamanho', () async {
    final s = ReciboClienteService.lerLista([_linha()]).first;
    final ordem = <String>[];
    await ReciboClienteService.anexar(
      servico: s,
      bytes: Uint8List.fromList([1, 2, 3]),
      nomeFicheiro: 'recibo.PDF',
      userId: 'u1',
      enviar: (p, b, m) async => ordem.add('envia:$p:$m'),
      marcar: (p) async => ordem.add('marca:${p['p_categoria']}:${p['p_pdf_path']}'),
    );
    expect(ordem, [
      'envia:u1/casa-11111111-1111-4111-8111-111111111111.pdf:application/pdf',
      'marca:casa:u1/casa-11111111-1111-4111-8111-111111111111.pdf',
    ]);
    expect(
        () => ReciboClienteService.anexar(
            servico: s, bytes: Uint8List(1), nomeFicheiro: 'x.exe', userId: 'u1'),
        throwsA(isA<StateError>()));
    expect(
        () => ReciboClienteService.anexar(
            servico: s,
            bytes: Uint8List(ReciboClienteService.tamanhoMaximo + 1),
            nomeFicheiro: 'x.pdf',
            userId: 'u1'),
        throwsA(isA<StateError>()));
  });

  testWidgets('o cartão aparece com o serviço e fica escondido sem serviços', (tester) async {
    final s = ReciboClienteService.lerLista([_linha()]);
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: PassaReciboAoCliente(carregar: () async => s))));
    await tester.pumpAndSettle();
    expect(find.text('Passa o recibo verde ao cliente'), findsOneWidget);
    expect(find.textContaining('Maria Silva'), findsOneWidget);
    expect(find.textContaining('Consumidor final'), findsOneWidget);
    expect(find.text('Anexar recibo'), findsOneWidget);

    await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: PassaReciboAoCliente(key: const ValueKey('vazio'), carregar: () async => const []))));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('passa_recibo_ao_cliente')), findsNothing);
  });

  testWidgets('admin: por prestador, comissão a faturar e recibos em falta; sem função → aviso', (tester) async {
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: AdminRecibosClienteSection(
      ano: 2026,
      mes: 12,
      carregar: (a, m) async => {
        'prestadores': [
          {'nome': 'Ana', 'categoria': 'limpeza', 'servicos': 2, 'total_cents': 8000,
           'comissao_a_faturar_cents': 1200, 'recibos_anexados': 1, 'recibos_em_falta': 1},
        ],
      },
    ))));
    await tester.pumpAndSettle();
    expect(find.textContaining('Ana · Limpeza'), findsOneWidget);
    expect(find.text('12,00 €'), findsOneWidget);
    expect(find.textContaining('1 em falta'), findsOneWidget);
    expect(find.textContaining('a Bora só fatura a comissão ao prestador'), findsOneWidget);

    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: AdminRecibosClienteSection(
      key: const ValueKey('sem-funcao'),
      ano: 2026,
      mes: 12,
      carregar: (a, m) async => throw Exception('PGRST202 Could not find the function'),
    ))));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('recibos_cliente_indisponivel')), findsOneWidget);
  });
}
