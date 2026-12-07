// nota-90-2026-12-05 · B29 Porta certa (06/12/2026).
//
// Na entrega o estafeta guarda o pino exato da porta e uma foto da entrada; na
// próxima entrega na mesma morada o estafeta vê o pino e a foto. Só estafetas
// (e o admin) veem. O servidor (PROPOSTA_20261206_nota90_b29_porta_certa.sql)
// prova-se à parte em docs/propostas/nota-90-2026-12-05/b29/ (Postgres local,
// em rollback). Aqui prova-se a app: serviço, cartão do estafeta e painel.
import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:bora_app/models/order_model.dart';
import 'package:bora_app/screens/admin/admin_menu_registry.dart';
import 'package:bora_app/screens/admin/admin_platform_settings_screen.dart';
import 'package:bora_app/screens/admin/admin_portas_certas_screen.dart';
import 'package:bora_app/services/interruptores_app.dart';
import 'package:bora_app/services/porta_certa_service.dart';
import 'package:bora_app/widgets/porta_certa_estafeta.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

const _url =
    'https://ojykpzwqrtusfeakzrna.supabase.co/storage/v1/object/public/order-photos/a0000000-0000-0000-0000-00000000000a/porta_o1_1.jpg';

Map<String, dynamic> _portaJson({bool destePedido = false, String? nota = 'Portão verde'}) => {
      'id': 'p1',
      'pino_lat': 40.53732,
      'pino_lng': -7.26758,
      'foto_url': _url,
      'nota': nota,
      'atualizado_em': '2026-12-06T10:00:00Z',
      'deste_pedido': destePedido,
    };

OrderModel _pedido(String id, OrderStatus estado) => OrderModel(
      id: id,
      total: 12.5,
      serviceType: OrderServiceType.restaurant,
      status: estado,
      createdAt: DateTime.utc(2026, 12, 6, 12),
      destination: const LatLng(40.5373, -7.2676),
    );

/// Servidor de brincar: guarda a porta como o servidor real (uma por morada).
class _Servidor {
  bool ligado = true;
  Map<String, dynamic>? porta;
  final chamadas = <String>[];
  Map<String, dynamic>? ultimoGuardar;
  String? erroGuardar;

  Future<dynamic> rpc(String fn, Map<String, dynamic> p) async {
    chamadas.add(fn);
    if (fn == 'estafeta_porta_certa_ler') {
      return {'ok': true, 'ligado': ligado, 'porta': porta};
    }
    if (fn == 'estafeta_porta_certa_guardar') {
      ultimoGuardar = p;
      if (erroGuardar != null) return {'ok': false, 'error': erroGuardar};
      porta = {
        'id': 'p1',
        'pino_lat': p['p_lat'],
        'pino_lng': p['p_lng'],
        'foto_url': p['p_foto_url'] ?? porta?['foto_url'],
        'nota': p['p_nota'] ?? porta?['nota'],
        'deste_pedido': true,
      };
      return {'ok': true, 'id': 'p1'};
    }
    throw StateError('rpc inesperada $fn');
  }
}

void main() {
  group('PortaCerta.deJson', () {
    test('lê pino, foto, nota e "deste pedido"', () {
      final p = PortaCerta.deJson(_portaJson(destePedido: true))!;
      expect(p.lat, 40.53732);
      expect(p.lng, -7.26758);
      expect(p.fotoUrl, _url);
      expect(p.nota, 'Portão verde');
      expect(p.destePedido, isTrue);
      expect(p.atualizadaEm, DateTime.utc(2026, 12, 6, 10));
    });
    test('sem pino não há porta; nota vazia fica nula', () {
      expect(PortaCerta.deJson(null), isNull);
      expect(PortaCerta.deJson({'foto_url': _url}), isNull);
      expect(PortaCerta.deJson(_portaJson(nota: '  '))!.nota, isNull);
    });
  });

  group('PortaCertaService', () {
    test('interruptor desligado na app: nem pergunta ao servidor', () async {
      final s = _Servidor();
      final svc = PortaCertaService(rpc: s.rpc, interruptor: () async => false);
      final l = await svc.ler('o2');
      expect(l.ligado, isFalse);
      expect(s.chamadas, isEmpty);
    });

    test('servidor diz "ligado:false": não mostra nada', () async {
      final s = _Servidor()..ligado = false..porta = _portaJson();
      final svc = PortaCertaService(rpc: s.rpc, interruptor: () async => true);
      final l = await svc.ler('o2');
      expect(l.ligado, isFalse);
      expect(l.porta, isNull);
    });

    test('erro ou sem rede: nunca lança, fica desligado', () async {
      final svc = PortaCertaService(
          rpc: (_, __) async => throw Exception('sem rede'),
          interruptor: () async => true);
      expect((await svc.ler('o2')).ligado, isFalse);
    });

    test('a foto sobe com nome porta_* e o link vai para o servidor', () async {
      final s = _Servidor();
      String? nome;
      final svc = PortaCertaService(
        rpc: s.rpc,
        interruptor: () async => true,
        enviarFoto: (bytes, n) async {
          nome = n;
          return _url;
        },
      );
      final erro = await svc.guardar(
        orderId: 'o1',
        lat: 40.53732,
        lng: -7.26758,
        foto: Uint8List.fromList([1, 2, 3]),
        nota: '  Portão verde  ',
        agora: DateTime.fromMillisecondsSinceEpoch(1765000000000),
      );
      expect(erro, isNull);
      expect(nome, 'porta_o1_1765000000000.jpg');
      expect(s.ultimoGuardar, {
        'p_order_id': 'o1',
        'p_lat': 40.53732,
        'p_lng': -7.26758,
        'p_foto_url': _url,
        'p_nota': 'Portão verde',
      });
    });

    test('sem foto e sem nota: manda nulos (o servidor guarda os de antes)', () async {
      final s = _Servidor();
      final svc = PortaCertaService(rpc: s.rpc, interruptor: () async => true);
      expect(await svc.guardar(orderId: 'o1', lat: 1, lng: 2, nota: '   '), isNull);
      expect(s.ultimoGuardar!['p_foto_url'], isNull);
      expect(s.ultimoGuardar!['p_nota'], isNull);
    });

    test('foto que não sobe: não grava o pino sem a foto que o estafeta tirou', () async {
      final s = _Servidor();
      final svc = PortaCertaService(
          rpc: s.rpc, interruptor: () async => true, enviarFoto: (_, __) async => null);
      final erro = await svc.guardar(
          orderId: 'o1', lat: 1, lng: 2, foto: Uint8List.fromList([1]));
      expect(erro, 'foto_falhou');
      expect(s.chamadas, isEmpty);
    });

    test('nota com mais de 200 letras recusa já na app', () async {
      final s = _Servidor();
      final svc = PortaCertaService(rpc: s.rpc, interruptor: () async => true);
      expect(await svc.guardar(orderId: 'o1', lat: 1, lng: 2, nota: 'x' * 201),
          'nota_longa');
      expect(s.chamadas, isEmpty);
    });

    test('o erro do servidor chega à app e tem frase em PT-PT', () async {
      final s = _Servidor()..erroGuardar = 'longe_da_morada';
      final svc = PortaCertaService(rpc: s.rpc, interruptor: () async => true);
      final erro = await svc.guardar(orderId: 'o1', lat: 1, lng: 2);
      expect(erro, 'longe_da_morada');
      expect(PortaCertaService.mensagemDoErro(erro!), contains('longe da morada'));
      for (final c in [
        'url_invalida', 'foto_falhou', 'nota_longa', 'estado_invalido',
        'desligado', 'sem_posicao', 'sem_rede', 'qualquer_outro',
      ]) {
        expect(PortaCertaService.mensagemDoErro(c), isNotEmpty);
      }
    });
    test('pedido sem ponto de entrega: mensagem própria, não a genérica', () {
      expect(PortaCertaService.mensagemDoErro('sem_ponto_entrega'),
          isNot(PortaCertaService.mensagemDoErro('qualquer_outro')));
      expect(PortaCertaService.mensagemDoErro('sem_ponto_entrega'),
          contains('ponto da morada'));
    });
  });

  group('Cartão do estafeta', () {
    Future<void> montar(WidgetTester t, Widget w) async {
      await t.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(child: w))));
      await t.pumpAndSettle();
    }

    Widget foto(String url) => SizedBox(
        key: const Key('foto_de_teste'), height: 10, child: Text(url));

    testWidgets('PRONTO B29: na 2.ª entrega na mesma morada mostra o pino e a foto',
        (t) async {
      final s = _Servidor()..porta = _portaJson();
      LatLng? aberto;
      await montar(
        t,
        PortaCertaEstafeta(
          order: _pedido('o2', OrderStatus.pickedUp),
          servico: PortaCertaService(rpc: s.rpc, interruptor: () async => true),
          fotoBuilder: foto,
          abrirPino: (p) => aberto = p,
        ),
      );
      expect(find.byKey(const Key('porta_certa_cartao')), findsOneWidget);
      expect(find.text('Um estafeta já entregou aqui e guardou a porta.'), findsOneWidget);
      expect(find.byKey(const Key('porta_certa_foto')), findsOneWidget);
      expect(find.text(_url), findsOneWidget);
      expect(find.text('“Portão verde”'), findsOneWidget);
      // Recolhido (ainda não a caminho): ver sim, guardar ainda não.
      expect(find.byKey(const Key('porta_certa_guardar')), findsNothing);
      await t.tap(find.byKey(const Key('porta_certa_ir_pino')));
      expect(aberto, const LatLng(40.53732, -7.26758));
    });

    testWidgets('1.ª entrega, a caminho: guarda o pino (GPS), a foto e a nota',
        (t) async {
      final s = _Servidor();
      Uint8List? enviada;
      final svc = PortaCertaService(
        rpc: s.rpc,
        interruptor: () async => true,
        enviarFoto: (b, n) async {
          enviada = b;
          return _url;
        },
      );
      await montar(
        t,
        PortaCertaEstafeta(
          order: _pedido('o1', OrderStatus.onTheWay),
          servico: svc,
          fotoBuilder: foto,
          obterPosicao: () async => const LatLng(40.53732, -7.26758),
          tirarFoto: () async => Uint8List.fromList([9, 9]),
        ),
      );
      expect(find.textContaining('Ainda ninguém guardou a porta'), findsOneWidget);
      expect(find.byKey(const Key('porta_certa_ir_pino')), findsNothing);
      await t.tap(find.byKey(const Key('porta_certa_guardar')));
      await t.pumpAndSettle();
      expect(find.textContaining('Só os estafetas veem isto'), findsOneWidget);
      await t.tap(find.byKey(const Key('porta_certa_tirar_foto')));
      await t.pumpAndSettle();
      expect(find.text('Foto pronta · tirar outra'), findsOneWidget);
      await t.enterText(find.byKey(const Key('porta_certa_nota_campo')), 'Portão verde');
      await t.tap(find.byKey(const Key('porta_certa_confirmar')));
      await t.pumpAndSettle();
      expect(enviada, Uint8List.fromList([9, 9]));
      expect(s.ultimoGuardar!['p_lat'], 40.53732);
      expect(s.ultimoGuardar!['p_foto_url'], _url);
      expect(s.ultimoGuardar!['p_nota'], 'Portão verde');
      expect(find.text('Porta guardada. A próxima entrega nesta morada já a mostra.'),
          findsOneWidget);
      // Depois de guardar, o cartão relê e mostra a porta deste pedido.
      expect(find.text('Guardaste a porta desta morada.'), findsOneWidget);
      expect(find.text('Atualizar a porta'), findsOneWidget);
      expect(find.byKey(const Key('porta_certa_foto')), findsOneWidget);
    });

    testWidgets('sem GPS: não grava e explica', (t) async {
      final s = _Servidor();
      await montar(
        t,
        PortaCertaEstafeta(
          order: _pedido('o1', OrderStatus.onTheWay),
          servico: PortaCertaService(rpc: s.rpc, interruptor: () async => true),
          obterPosicao: () async => null,
        ),
      );
      await t.tap(find.byKey(const Key('porta_certa_guardar')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('porta_certa_confirmar')));
      await t.pumpAndSettle();
      expect(s.ultimoGuardar, isNull);
      expect(find.textContaining('Liga a localização'), findsOneWidget);
    });

    testWidgets('desligado, ou pedido entregue, ou sem porta antes de a caminho: nada',
        (t) async {
      final desligado = _Servidor()..ligado = false..porta = _portaJson();
      await montar(
        t,
        PortaCertaEstafeta(
          order: _pedido('o2', OrderStatus.onTheWay),
          servico: PortaCertaService(rpc: desligado.rpc, interruptor: () async => true),
        ),
      );
      expect(find.byKey(const Key('porta_certa_cartao')), findsNothing);

      final entregue = _Servidor()..porta = _portaJson();
      await montar(
        t,
        PortaCertaEstafeta(
          key: const Key('entregue'),
          order: _pedido('o3', OrderStatus.delivered),
          servico: PortaCertaService(rpc: entregue.rpc, interruptor: () async => true),
        ),
      );
      expect(find.byKey(const Key('porta_certa_cartao')), findsNothing);
      expect(entregue.chamadas, isEmpty);

      final semPorta = _Servidor();
      await montar(
        t,
        PortaCertaEstafeta(
          key: const Key('sem_porta'),
          order: _pedido('o4', OrderStatus.pickedUp),
          servico: PortaCertaService(rpc: semPorta.rpc, interruptor: () async => true),
        ),
      );
      expect(find.byKey(const Key('porta_certa_cartao')), findsNothing);
    });

    testWidgets(
        'outro pedido no mesmo sítio: a porta do anterior some logo e uma resposta antiga não fica por cima',
        (t) async {
      final respostas = <String, Completer<dynamic>>{};
      Future<dynamic> rpc(String fn, Map<String, dynamic> p) =>
          (respostas[p['p_order_id'] as String] ??= Completer<dynamic>()).future;
      final svc = PortaCertaService(rpc: rpc, interruptor: () async => true);
      Widget cartao(String id) => MaterialApp(
          home: Scaffold(
              body: SingleChildScrollView(
                  child: PortaCertaEstafeta(
                      order: _pedido(id, OrderStatus.pickedUp),
                      servico: svc,
                      fotoBuilder: foto))));
      Map<String, dynamic> resposta(String nota) =>
          {'ok': true, 'ligado': true, 'porta': _portaJson(nota: nota)};

      await t.pumpWidget(cartao('o1'));
      await t.pump();
      respostas['o1']!.complete(resposta('Porta do o1'));
      await t.pumpAndSettle();
      expect(find.text('“Porta do o1”'), findsOneWidget);

      // Muda para o o2 (resposta ainda por chegar): a porta do o1 sai logo.
      await t.pumpWidget(cartao('o2'));
      await t.pump();
      expect(find.text('“Porta do o1”'), findsNothing);
      expect(find.byKey(const Key('porta_certa_cartao')), findsNothing);

      // Muda para o o3; chega primeiro o o3 e só depois o o2 (fora de ordem).
      await t.pumpWidget(cartao('o3'));
      await t.pump();
      respostas['o3']!.complete(resposta('Porta do o3'));
      await t.pumpAndSettle();
      respostas['o2']!.complete(resposta('Porta do o2'));
      await t.pumpAndSettle();
      expect(find.text('“Porta do o3”'), findsOneWidget);
      expect(find.text('“Porta do o2”'), findsNothing);
    });

    test('estados: aparece aceite/recolhido/a caminho; guarda só a caminho', () {
      for (final s in OrderStatus.values) {
        expect(PortaCertaEstafeta.mostraNoEstado(s),
            {OrderStatus.driverAccepted, OrderStatus.pickedUp, OrderStatus.onTheWay}.contains(s),
            reason: '$s');
        expect(PortaCertaEstafeta.podeGuardarNoEstado(s), s == OrderStatus.onTheWay,
            reason: '$s');
      }
    });
  });

  group('Interruptor e encaixe', () {
    test('feature_porta_certa nasce DESLIGADO na app e está no painel', () {
      InterruptoresApp.instance.esquecer();
      expect(InterruptoresApp.portaCerta, 'feature_porta_certa');
      expect(InterruptoresApp.instance.ligadoAgora(InterruptoresApp.portaCerta), isFalse);
      expect(kInterruptoresApp, contains('feature_porta_certa'));
    });

    test('o cartão está no pedido em curso do estafeta (início), não no mapa', () {
      final inicio = File('lib/screens/driver_home_screen.dart').readAsStringSync();
      expect(inicio, contains('PortaCertaEstafeta(order: order)'));
    });

    test('o painel tem a entrada "Porta certa" na secção Entregas', () {
      final entregas = adminMenuSections().firstWhere((s) => s.id == 'entregas');
      final item = entregas.items.firstWhere((i) => i.id == 'entregas_porta_certa');
      expect(item.title, 'Porta certa');
      expect(item.keywords, containsAll(['porta certa', 'pino', 'exportar']));
    });
  });

  group('Painel admin (PT-BR)', () {
    Map<String, dynamic> dados({bool ligado = false, List<Map<String, dynamic>>? portas}) => {
          'ok': true,
          'ligado': ligado,
          'raio_metros': 25,
          'distancia_max_metros': 150,
          'total_ativas': (portas ?? []).where((p) => p['ativo'] == true).length,
          'portas': portas ?? [],
        };
    Map<String, dynamic> porta({bool ativo = true}) => {
          'id': 'p1',
          'morada': 'Rua do Comércio, 12 - Guarda',
          'pino_lat': 40.53732,
          'pino_lng': -7.26758,
          'foto_url': _url,
          'nota': 'Portão verde',
          'estafeta': 'Bruno Estafeta',
          'pedido_id': 'o2',
          'ativo': ativo,
          'criado_em': '2026-12-06T10:00:00Z',
          'atualizado_em': '2026-12-06T11:00:00Z',
          'desativada_em': null,
          'desativada_motivo': null,
        };

    testWidgets('ver, ligar, editar nota, desativar com motivo e exportar', (t) async {
      var estado = dados(portas: [porta()]);
      bool? ligou;
      String? notaNova;
      String? motivo;
      String? ficheiro;
      List<String>? colunas;
      List<List<dynamic>>? linhas;
      await t.pumpWidget(MaterialApp(
        home: AdminPortasCertasScreen(
          carregar: (_) async => estado,
          configurar: (l) async {
            ligou = l;
            return estado = dados(ligado: l, portas: [porta()]);
          },
          editarNota: (id, n) async {
            notaNova = n;
            return estado;
          },
          desativar: (id, m) async {
            motivo = m;
            return estado = dados(portas: [porta(ativo: false)]);
          },
          exportar: (n, c, l) async {
            ficheiro = n;
            colunas = c;
            linhas = l;
          },
          fotoBuilder: (u) => const SizedBox(height: 10),
        ),
      ));
      await t.pumpAndSettle();
      expect(find.text('Rua do Comércio, 12 - Guarda'), findsOneWidget);
      expect(find.textContaining('Bruno Estafeta'), findsOneWidget);
      expect(find.text('Nota: Portão verde'), findsOneWidget);
      expect(find.textContaining('O cliente nunca vê'), findsOneWidget);

      await t.tap(find.byKey(const Key('admin_porta_interruptor')));
      await t.pumpAndSettle();
      expect(ligou, isTrue);

      await t.ensureVisible(find.byKey(const Key('admin_porta_editar_p1')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('admin_porta_editar_p1')));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const Key('admin_porta_texto')), 'Portão azul');
      await t.tap(find.byKey(const Key('admin_porta_texto_ok')));
      await t.pumpAndSettle();
      expect(notaNova, 'Portão azul');

      // Sem motivo não desativa.
      await t.ensureVisible(find.byKey(const Key('admin_porta_desativar_p1')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('admin_porta_desativar_p1')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('admin_porta_texto_ok')));
      await t.pumpAndSettle();
      expect(motivo, isNull);
      expect(find.text('Escreva o motivo para desativar.'), findsOneWidget);

      await t.ensureVisible(find.byKey(const Key('admin_porta_desativar_p1')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('admin_porta_desativar_p1')));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const Key('admin_porta_texto')), 'pino errado');
      await t.tap(find.byKey(const Key('admin_porta_texto_ok')));
      await t.pumpAndSettle();
      expect(motivo, 'pino errado');
      expect(find.textContaining('Desativada em'), findsOneWidget);
      expect(find.byKey(const Key('admin_porta_desativar_p1')), findsNothing);

      await t.tap(find.byKey(const Key('admin_porta_exportar')));
      await t.pumpAndSettle();
      expect(ficheiro, startsWith('bora_portas_certas_'));
      expect(colunas, [...AdminPortasCertasScreen.colunasCsv, 'link_do_pino']);
      expect(linhas!.single.last,
          'https://www.google.com/maps/search/?api=1&query=40.53732,-7.26758');
    });

    testWidgets('editar com pesquisa escrita: a lista volta filtrada pela pesquisa',
        (t) async {
      final pesquisas = <String?>[];
      await t.pumpWidget(MaterialApp(
        home: AdminPortasCertasScreen(
          carregar: (q) async {
            pesquisas.add(q);
            return dados(portas: [porta()]);
          },
          // o servidor devolve a lista sem pesquisa (como admin_porta_certa_listar(null, 200))
          editarNota: (id, n) async => dados(portas: [porta(), {...porta(), 'id': 'p2', 'morada': 'Outra rua'}]),
          fotoBuilder: (u) => const SizedBox(height: 10),
        ),
      ));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const Key('admin_porta_pesquisa')), 'Comércio');
      await t.testTextInput.receiveAction(TextInputAction.search);
      await t.pumpAndSettle();
      expect(pesquisas.last, 'Comércio');
      final antes = pesquisas.length;

      await t.ensureVisible(find.byKey(const Key('admin_porta_editar_p1')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('admin_porta_editar_p1')));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const Key('admin_porta_texto')), 'Portão azul');
      await t.tap(find.byKey(const Key('admin_porta_texto_ok')));
      await t.pumpAndSettle();
      expect(pesquisas.length, antes + 1);
      expect(pesquisas.last, 'Comércio');
      expect(find.text('Outra rua'), findsNothing);
    });

    testWidgets('sem portas: mensagem e exportar desligado', (t) async {
      await t.pumpWidget(MaterialApp(
          home: AdminPortasCertasScreen(carregar: (_) async => dados())));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('admin_porta_vazio')), findsOneWidget);
      final botao = t.widget<IconButton>(find.byKey(const Key('admin_porta_exportar')));
      expect(botao.onPressed, isNull);
    });
  });

  group('PROPOSTA do servidor', () {
    final sql = File('supabase/migrations/PROPOSTA_20261206_nota90_b29_porta_certa.sql')
        .readAsStringSync();
    test('nasce desligada e só o estafeta atribuído lê/grava', () {
      expect(sql, contains("('feature_porta_certa', 'false'::jsonb"));
      expect(sql, contains('on conflict (key) do nothing'));
      expect(sql, contains("coalesce(v_o.assigned_driver_id, '') <> v_uid::text"));
    });
    test('a foto da porta só abre ao estafeta com pedido em curso na morada', () {
      expect(sql, contains('order_photos_select_porta_certa_estafeta'));
      expect(sql, contains("o.status in ('driverAccepted', 'pickedUp', 'onTheWay')"));
    });
    test('vizinho perto com outro número não conta como a mesma morada', () {
      expect(sql, contains('function public._porta_certa_mesma_morada_perto(p_chave_a text, p_chave_b text)'));
      expect(sql, contains('and public._porta_certa_mesma_morada_perto(p.morada_chave, o.chave)'));
    });
    test('foto: o link tem de começar pelo prefixo do projeto; sem ponto de entrega recusa', () {
      expect(sql, isNot(contains("position(('/storage/v1/object/public/order-photos/'")));
      expect(sql, contains("left(v_foto, char_length('https://ojykpzwqrtusfeakzrna.supabase.co/storage/v1/object/public/order-photos/'"));
      expect(sql, contains("'error', 'sem_ponto_entrega'"));
    });
    test('valor mal escrito no painel: só esse erro se engole', () {
      expect(sql, isNot(contains('exception when others')));
      expect(sql, contains('exception when invalid_text_representation or numeric_value_out_of_range'));
    });
    test('não toca em dinheiro nem no despacho', () {
      final codigo = sql
          .split('\n')
          .where((l) => !l.trimLeft().startsWith('--'))
          .join('\n')
          .toLowerCase();
      for (final proibido in [
        'ledger_entries', 'bora_tokens', 'wallet', 'payouts', 'dispatch',
        'update public.orders', 'insert into public.orders', 'driver_earnings',
      ]) {
        expect(codigo, isNot(contains(proibido)), reason: proibido);
      }
    });
  });
}
