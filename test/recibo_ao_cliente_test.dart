// Missão recibo-ao-cliente-2026-12-21 — autorização do prestador, avisos com prazo, passo a passo,
// NIF no serviço, recibo ao cliente e painel admin. O servidor é trocado por funções de brincar.
import 'package:bora_app/screens/admin/admin_prestadores_recibo_section.dart';
import 'package:bora_app/screens/prestador_autorizacao_screen.dart';
import 'package:bora_app/services/prestador_autorizacao_service.dart';
import 'package:bora_app/services/recibo_cliente_service.dart';
import 'package:bora_app/widgets/como_passar_recibo.dart';
import 'package:bora_app/widgets/fatura_nif_card.dart';
import 'package:bora_app/widgets/passa_recibo_ao_cliente.dart';
import 'package:bora_app/widgets/recibo_do_servico.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const _estado = PrestadorAutorizacaoEstado(
  mostrar: true,
  versao: 'v1-2026-12-21',
  textoCompleto: 'Autorização de intermediação — texto completo de teste.',
);

Map<String, dynamic> _servico({bool porConfirmar = false, String? prazo = '2026-12-28'}) => {
      'categoria': 'casa',
      'booking_id': 'f26ae774-e6b8-437a-9c14-9782756a6887',
      'valor_total_cents': porConfirmar ? null : 2500,
      'valor_por_confirmar': porConfirmar,
      'descricao': 'Montagem de móvel',
      'concluido_em': '2026-12-20T15:00:00Z',
      'prazo': prazo,
      'cliente_nome': 'Maria Silva',
      'cliente_nif': null,
    };

void main() {
  setUp(PrestadorAutorizacaoScreen.repor);

  group('bloco 1 — autorização à vista', () {
    testWidgets('mostra o título, as 3 frases e a do preço; um toque em Autorizo grava a versão lida',
        (tester) async {
      final gravadas = <String>[];
      bool? resultado;
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (ctx) => TextButton(
            onPressed: () async => resultado = await Navigator.of(ctx).push<bool>(MaterialPageRoute(
                builder: (_) => PrestadorAutorizacaoScreen(
                    estado: _estado, aceitar: (v) async => gravadas.add(v)))),
            child: const Text('abrir'),
          ),
        ),
      ));
      await tester.tap(find.text('abrir'));
      await tester.pumpAndSettle();
      expect(find.text('Autoriza a Bora a cobrar por ti'), findsOneWidget);
      expect(find.textContaining('O serviço é teu'), findsOneWidget);
      expect(find.textContaining('divulgar os teus serviços, marcar e receber'), findsOneWidget);
      expect(find.textContaining('fica só com a comissão'), findsOneWidget);
      expect(find.textContaining('Vês sempre o preço antes de aceitar'), findsOneWidget);

      await tester.tap(find.byKey(const Key('autorizacao_autorizo')));
      await tester.pumpAndSettle();
      expect(gravadas, ['v1-2026-12-21']);
      expect(resultado, isTrue);
      expect(find.byKey(const Key('prestador_autorizacao')), findsNothing);
    });

    testWidgets('"Ler tudo" mostra o texto completo; erro do servidor fica à vista', (tester) async {
      await tester.pumpWidget(MaterialApp(
          home: PrestadorAutorizacaoScreen(
              estado: _estado, aceitar: (v) async => throw Exception('versao_desatualizada'))));
      await tester.tap(find.byKey(const Key('autorizacao_ler_tudo')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('autorizacao_texto_completo')), findsOneWidget);
      Navigator.of(tester.element(find.byKey(const Key('autorizacao_texto_completo')))).pop();
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('autorizacao_autorizo')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('autorizacao_erro')), findsOneWidget);
      expect(find.textContaining('O texto mudou entretanto'), findsOneWidget);
    });

    testWidgets('ao abrir o lado de prestador: aparece só se o servidor mandar mostrar', (tester) async {
      Future<void> abrir(PrestadorAutorizacaoEstado? e) async {
        PrestadorAutorizacaoScreen.repor();
        await tester.pumpWidget(MaterialApp(
          key: UniqueKey(),
          home: Builder(builder: (ctx) {
            PrestadorAutorizacaoScreen.verificar(ctx, lerEstado: () async => e);
            return const Scaffold(body: Text('início do prestador'));
          }),
        ));
        await tester.pumpAndSettle();
      }

      await abrir(_estado);
      expect(find.byKey(const Key('prestador_autorizacao')), findsOneWidget);

      await abrir(const PrestadorAutorizacaoEstado(mostrar: false, versao: 'v1', textoCompleto: ''));
      expect(find.byKey(const Key('prestador_autorizacao')), findsNothing);

      // Servidor sem a função / sem rede: nunca prende o prestador.
      await abrir(null);
      expect(find.byKey(const Key('prestador_autorizacao')), findsNothing);
      expect(find.text('início do prestador'), findsOneWidget);
    });

    test('lê o estado do servidor', () {
      final e = PrestadorAutorizacaoEstado.fromJson({
        'mostrar': false,
        'versao': 'v1-2026-12-21',
        'texto_completo': 't',
        'autorizado': true,
        'aceite_em': '2026-12-21T08:16:43Z',
      });
      expect(e.mostrar, isFalse);
      expect(e.autorizado, isTrue);
      expect(e.aceiteEm, isNotNull);
    });
  });

  group('blocos 2 e 3 — prazo e passo a passo', () {
    testWidgets('a lista mostra o prazo e "Como passo?" abre os passos com botões de copiar',
        (tester) async {
      final s = ReciboClienteService.lerLista([_servico()]);
      expect(s.single.textoPrazo, '28/12/2026');
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(body: PassaReciboAoCliente(carregar: () async => s))));
      await tester.pumpAndSettle();
      expect(find.textContaining('28/12/2026'), findsOneWidget);
      await tester.tap(find.textContaining('Como passo?'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('como_passar_recibo')), findsOneWidget);
      expect(find.byKey(const Key('recibo_linha_comissao')), findsOneWidget);
      expect(find.textContaining('deixa em branco (consumidor final)'), findsOneWidget);
      expect(find.textContaining('regime de isenção'), findsOneWidget);
    });

    testWidgets('copiar o valor total põe "25,00" na área de transferência', (tester) async {
      final copiado = <String>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (c) async {
        if (c.method == 'Clipboard.setData') copiado.add((c.arguments as Map)['text'] as String);
        return null;
      });
      final s = ReciboClienteService.lerLista([_servico()]).single;
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(body: SingleChildScrollView(child: ComoPassarRecibo(servico: s)))));
      await tester.tap(find.byKey(const Key('copiar_5')));
      await tester.pump();
      expect(copiado, ['25,00']);
    });

    testWidgets('valor por confirmar: sem valor, sem "Como passo?" e sem anexar', (tester) async {
      final s = ReciboClienteService.lerLista([_servico(porConfirmar: true)]);
      expect(s.single.textoValor, 'Valor por confirmar');
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(body: PassaReciboAoCliente(carregar: () async => s))));
      await tester.pumpAndSettle();
      expect(find.textContaining('A equipa vai confirmar o valor'), findsOneWidget);
      expect(find.textContaining('Como passo?'), findsNothing);
      expect(find.textContaining('25,00'), findsNothing);
    });

    test('o prazo passou ⇒ atrasado', () {
      final s = ReciboClienteService.lerLista([_servico()]).single;
      expect(s.atrasado(DateTime(2026, 12, 28)), isFalse);
      expect(s.atrasado(DateTime(2026, 12, 29)), isTrue);
    });
  });

  group('bloco 4 — NIF gravado no serviço', () {
    test('ligado com NIF válido grava o NIF; desligado grava consumidor final', () async {
      final chamadas = <Map<String, dynamic>>[];
      final c = FaturaNifController();
      await FaturaNifDoServico.gravar(c, 'limpeza', 'b1', gravar: (p) async => chamadas.add(p));
      c.definirLigado(true);
      c.nif.text = '123456789';
      c.nome.text = 'Maria Silva';
      await FaturaNifDoServico.gravar(c, 'casa', 'b2', gravar: (p) async => chamadas.add(p));
      expect(chamadas[0], {'p_categoria': 'limpeza', 'p_booking_id': 'b1', 'p_nif': null, 'p_nome': null});
      expect(chamadas[1],
          {'p_categoria': 'casa', 'p_booking_id': 'b2', 'p_nif': '123456789', 'p_nome': 'Maria Silva'});
      c.dispose();
    });

    test('falha do servidor nunca estraga a marcação', () async {
      final ok = await ReciboClienteService.gravarNifDoServico(
          categoria: 'lavagem', bookingId: 'b3', gravar: (p) async => throw Exception('PGRST202'));
      expect(ok, isFalse);
    });

    testWidgets('a pergunta aparece ao marcar e é opcional (nasce desligada)', (tester) async {
      final c = FaturaNifController();
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(body: FaturaNifDoServico(controller: c, lerPerfil: false))));
      expect(find.text('Queres fatura com NIF?'), findsOneWidget);
      expect(c.ligado, isFalse);
      expect(c.nifPorCorrigir, isFalse);
      await tester.tap(find.byKey(const Key('fatura_nif_interruptor')));
      await tester.pump();
      expect(find.byKey(const Key('fatura_nif_campo')), findsOneWidget);
      expect(c.nifPorCorrigir, isTrue);
    });
  });

  group('bloco 5 — o recibo chega ao cliente', () {
    test('o servidor diz se há recibo', () {
      expect(ReciboDoServico.fromJson({'tem': false}), isNull);
      expect(ReciboDoServico.fromJson(null), isNull);
      final r = ReciboDoServico.fromJson({
        'tem': true,
        'pdf_path': 'u1/casa-b1.pdf',
        'anexado_em': '2026-12-22T10:00:00Z',
        'valor_total_cents': 2500,
      });
      expect(r!.pdfPath, 'u1/casa-b1.pdf');
      expect(r.valorTotalCents, 2500);
    });

    testWidgets('"Ver recibo" só aparece quando há recibo e abre o ficheiro', (tester) async {
      final abertos = <String>[];
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
              body: ReciboDoServicoCartao(
        categoria: 'casa',
        bookingId: 'b1',
        ler: (c, b) async => const ReciboDoServico(pdfPath: 'u1/casa-b1.pdf'),
        abrir: (r) async => abertos.add(r.pdfPath),
      ))));
      await tester.pumpAndSettle();
      expect(find.text('O teu recibo chegou'), findsOneWidget);
      await tester.tap(find.byKey(const Key('ver_recibo')));
      await tester.pumpAndSettle();
      expect(abertos, ['u1/casa-b1.pdf']);

      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
              body: ReciboDoServicoCartao(
                  key: const ValueKey('outro'), categoria: 'casa', bookingId: 'b2', ler: (c, b) async => null))));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('recibo_do_servico')), findsNothing);
    });
  });

  group('bloco 6 — painel admin', () {
    Map<String, dynamic> estado({bool exigir = true}) => {
          'exigir': exigir,
          'versao': 'v1-2026-12-21',
          'prestadores': [
            {
              'nome': 'Ana',
              'categorias': ['limpeza'],
              'autorizado_em': null,
              'recibos_passados': 0,
              'a_vencer': 1,
              'em_atraso': 1,
              'valor_por_confirmar': 0,
              'recibos': [],
            },
            {
              'nome': 'Rui',
              'categorias': ['casa', 'lavagem'],
              'autorizado_em': '2026-12-21T08:16:43Z',
              'versao': 'v1-2026-12-21',
              'recibos_passados': 1,
              'a_vencer': 0,
              'em_atraso': 0,
              'valor_por_confirmar': 0,
              'recibos': [
                {'pdf_path': 'u2/casa-b1.pdf'}
              ],
            },
          ],
        };

    testWidgets('mostra quem autorizou, os recibos e abre o ficheiro; interruptor e aviso', (tester) async {
      final acoes = <String>[];
      var atual = estado();
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
              body: SingleChildScrollView(
                  child: AdminPrestadoresReciboSection(
        carregar: () async => atual,
        definirExigir: (v) async {
          acoes.add('exigir:$v');
          atual = estado(exigir: v);
          return {'ok': true};
        },
        avisar: () async {
          acoes.add('avisar');
          return {'ok': true, 'avisados': 1};
        },
        abrir: (p) async => acoes.add('abrir:$p'),
      )))));
      await tester.pumpAndSettle();
      expect(find.textContaining('Não autorizou'), findsOneWidget);
      expect(find.textContaining('Autorizou em 21/12/2026 (v1-2026-12-21)'), findsOneWidget);
      expect(find.textContaining('1 em atraso'), findsOneWidget);
      expect(find.text('1 de 2 prestadores aprovados ainda não autorizaram.'), findsOneWidget);

      await tester.tap(find.byKey(const Key('avisar_prestadores')));
      await tester.pumpAndSettle();
      expect(find.text('Notificação enviada (1 prestadores)'), findsOneWidget);

      await tester.tap(find.byKey(const Key('exigir_autorizacao')));
      await tester.pumpAndSettle();
      expect(tester.widget<SwitchListTile>(find.byKey(const Key('exigir_autorizacao'))).value, isFalse);

      await tester.tap(find.textContaining('Rui ·'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('abrir_u2/casa-b1.pdf')));
      await tester.pumpAndSettle();
      expect(acoes, ['avisar', 'exigir:false', 'abrir:u2/casa-b1.pdf']);
    });

    testWidgets('servidor sem a função → aviso', (tester) async {
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
              body: AdminPrestadoresReciboSection(
                  carregar: () async => throw Exception('PGRST202')))));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('prestadores_recibo_indisponivel')), findsOneWidget);
    });
  });
}
