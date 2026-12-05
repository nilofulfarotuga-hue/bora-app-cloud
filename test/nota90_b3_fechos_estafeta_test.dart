// Missão nota-90-2026-12-05, bloco B3 — fechos da app no telemóvel do estafeta.
//
// O que a base mostrou (debug_crash_logs, screen = 'saida_app', lido a 05/12):
// 17 CRASH numa só conta de estafeta (Galaxy A36, Android 16), todos com o
// processo SEM ecrã (importância 125 ou 300) e 16 em 17 com memória 0 (processo
// acabado de nascer). O último sinal do serviço foi às 03:56:47 de 05/12,
// 6 h 00 min 46 s depois da última entrega (21:56:01 de 04/12): é o limite de
// 6 horas que o Android 15+ dá ao tipo "dataSync" do serviço em primeiro
// plano. Depois disso, cada aviso "ligado sem sinal" (04:07:00 e 04:37:00)
// tentou religar o serviço e a app rebentou 2 a 4 segundos depois.
//
// Estes testes guardam: (1) o serviço deixa de ter um tipo com limite de
// tempo; (2) a app passa a trazer o rasto do fecho; (3) o painel distingue
// "o Android libertou memória" de "erro nosso".
import 'dart:convert';
import 'dart:io';

import 'package:bora_app/models/saida_app.dart';
import 'package:bora_app/screens/admin/admin_crash_logs_screen.dart';
import 'package:bora_app/services/interruptores_app.dart';
import 'package:bora_app/services/saida_app_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

String _fonte(String caminho) =>
    File(caminho).readAsStringSync().replaceAll(String.fromCharCode(13), '');

/// O bloco `<service ...>` do manifesto cujo android:name é [nome].
String _servicoDoManifesto(String manifesto, String nome) {
  final m = RegExp('<service\\b[^>]*android:name="${RegExp.escape(nome)}"[^>]*>',
          dotAll: true)
      .firstMatch(manifesto);
  // Sem o serviço devolve vazio: o primeiro teste do grupo falha com clareza.
  return m?.group(0) ?? '';
}

Map<String, dynamic> _saida(String motivo, int carimbo,
        {int importancia = 125, Object? trace}) =>
    <String, dynamic>{
      'reason': motivo,
      'timestamp': carimbo,
      'pss_kb': 0,
      'rss_kb': 0,
      'importance': importancia,
      'status': 0,
      'description': motivo == 'CRASH' ? 'crash' : '',
      if (trace != null) 'trace': trace,
    };

String _crashes(List<Map<String, dynamic>> lista) => jsonEncode(lista);

Map<String, dynamic> _crash(int ts,
        {String excecao = 'android.app.ForegroundServiceStartNotAllowedException',
        String mensagem =
            'Time limit already exhausted for foreground service type dataSync',
        String? stack,
        int idade = 1900}) =>
    <String, dynamic>{
      'ts': ts,
      'thread': 'main',
      'exception': excecao,
      'message': mensagem,
      'stack': stack ??
          '$excecao: $mensagem\n'
              '\tat android.app.Service.startForeground(Service.java:776)\n'
              '\tat com.pravera.flutter_foreground_task.service.ForegroundService.startForegroundService(ForegroundService.kt:257)',
      'idade_processo_ms': idade,
    };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('B3 — o serviço de pedidos não pode ter prazo de validade', () {
    final manifesto = _fonte('android/app/src/main/AndroidManifest.xml');
    final servico = _servicoDoManifesto(manifesto,
        'com.pravera.flutter_foreground_task.service.ForegroundService');
    final tipos = RegExp(r'android:foregroundServiceType="([^"]*)"')
            .firstMatch(servico)
            ?.group(1)
            ?.split('|')
            .map((t) => t.trim())
            .where((t) => t.isNotEmpty)
            .toList() ??
        const <String>[];

    test('tem um tipo declarado (o Android 14+ exige)', () {
      expect(tipos, isNotEmpty);
      expect(tipos, contains('remoteMessaging'));
      expect(manifesto,
          contains('android.permission.FOREGROUND_SERVICE_REMOTE_MESSAGING'));
    });

    test('nenhum tipo com limite de tempo (Android 15+: 6 h em cada 24 h)', () {
      // dataSync e mediaProcessing: ao fim de 6 h sem a app vir ao ecrã o
      // sistema pede ao serviço para parar e, como o plugin não responde,
      // mata a app; depois recusa cada novo arranque. shortService dura 3 min.
      for (final limitado in const ['dataSync', 'mediaProcessing', 'shortService']) {
        expect(tipos, isNot(contains(limitado)),
            reason: '$limitado mata o serviço do estafeta que fica online '
                'muitas horas sem abrir a app');
      }
    });

    test('continua sem "location" (o parceiro partilha este serviço)', () {
      expect(tipos, isNot(contains('location')));
    });

    test('não morre com a app arrastada para fora', () {
      expect(servico, contains('android:stopWithTask="false"'));
    });
  });

  group('B3 — quem fechou a app', () {
    test('falta de memória com a app guardada em fundo é o Android a arrumar',
        () {
      expect(quemFechou('LOW_MEMORY', 400), QuemFechou.androidMemoriaEmFundo);
      expect(quemFechou('LOW_MEMORY', 1000), QuemFechou.androidMemoriaEmFundo);
    });

    test('falta de memória com a app em uso ou com o serviço ligado é problema',
        () {
      expect(quemFechou('LOW_MEMORY', 100), QuemFechou.androidMemoriaEmUso);
      expect(quemFechou('LOW_MEMORY', 125), QuemFechou.androidMemoriaEmUso);
      expect(quemFechou('LOW_MEMORY', 300), QuemFechou.androidMemoriaEmUso);
      // Sem importância não se pode dizer que foi normal.
      expect(quemFechou('LOW_MEMORY', null), QuemFechou.androidMemoriaEmUso);
    });

    test('crash e ANR são nossos, com ou sem ecrã', () {
      expect(quemFechou('CRASH', 125), QuemFechou.erroNosso);
      expect(quemFechou('CRASH', 300), QuemFechou.erroNosso);
      expect(quemFechou('CRASH_NATIVE', 100), QuemFechou.erroNosso);
      expect(quemFechou('INITIALIZATION_FAILURE', null), QuemFechou.erroNosso);
      expect(quemFechou('ANR', 100), QuemFechou.travouNosso);
    });

    test('morta por sinal é o sistema ou o fabricante', () {
      expect(quemFechou('SIGNALED', 230), QuemFechou.sistemaOuFabricante);
    });

    test('achado-16 — fechada por gastar demais NÃO aparece como "não é erro nosso"',
        () {
      expect(quemFechou('EXCESSIVE_RESOURCE_USAGE', 400), QuemFechou.gastouDemais);
      expect(rotuloQuemFechou(QuemFechou.gastouDemais), 'Gastou recursos demais');
      final leitura = leituraQuemFechou(QuemFechou.gastouDemais);
      expect(leitura, contains('Pode ser problema nosso'));
      expect(leitura, isNot(contains('Não é erro')));
      // Nenhuma leitura garante que a culpa não é nossa.
      for (final q in QuemFechou.values) {
        expect(leituraQuemFechou(q), isNot(contains('Não é erro do nosso código')));
      }
    });

    test('iPhone e Android antigo: fecho sem motivo; resto desconhecido', () {
      expect(quemFechou('FECHO_INESPERADO', null), QuemFechou.fechoInesperado);
      expect(quemFechou('XPTO', 100), QuemFechou.desconhecido);
    });

    test('a importância chega como número ou como texto', () {
      expect(importanciaDe(125), 125);
      expect(importanciaDe('300'), 300);
      expect(importanciaDe(400.0), 400);
      expect(importanciaDe(null), isNull);
      expect(importanciaDe('abc'), isNull);
    });
  });

  group('B3 — rasto do fecho (ANR e crash nativo)', () {
    test('ANR: fica o fio principal e cabe no limite', () {
      final cabecalho = StringBuffer('----- pid 1234 at 2026-12-05 04:07:02 -----\n'
          'Cmd line: pt.boraapp.bora\n');
      for (var i = 0; i < 400; i++) {
        cabecalho.writeln('Build fingerprint linha $i de enchimento');
      }
      final texto = '$cabecalho"main" prio=5 tid=1 Native\n'
          '  at android.os.MessageQueue.nativePollOnce(Native method)\n'
          '  at pt.boraapp.bora.MainActivity.onCreate(MainActivity.kt:33)\n'
          '${List.filled(2000, '  at x.y.Z.w(Z.java:1)').join('\n')}';
      final r = SaidaAppService.resumirRasto(utf8.encode(texto));
      expect(r.length, lessThanOrEqualTo(SaidaAppService.limiteRasto));
      expect(r, contains('"main" prio=5'));
      expect(r, contains('MainActivity.onCreate'));
      expect(r, contains('pid 1234'), reason: 'a primeira linha diz o processo');
    });

    test('crash nativo (binário): saem só os textos legíveis, sem zeros', () {
      final bytes = <int>[
        0x0a, 0x10, 0x00, 0x00, 0x01,
        ...utf8.encode('SIGSEGV'),
        0x00, 0x02, 0xff, 0x00,
        ...utf8.encode('libflutter.so'),
        0x00, 0x12, 0x03,
        ...utf8.encode('abc'), // curto demais: fica de fora
        0x00, 0x00,
        ...utf8.encode('Abort message: boom'),
        0x00,
      ];
      final r = SaidaAppService.resumirRasto(Uint8List.fromList(bytes));
      expect(r, contains('SIGSEGV'));
      expect(r, contains('libflutter.so'));
      expect(r, contains('Abort message: boom'));
      expect(r, isNot(contains('abc\n')));
      expect(r.codeUnits.where((c) => c == 0), isEmpty,
          reason: 'o Postgres recusa texto com o carácter zero');
    });

    test('vazio dá vazio; gigante corta no limite', () {
      expect(SaidaAppService.resumirRasto(const <int>[]), '');
      final r = SaidaAppService.resumirRasto(
          utf8.encode(List.filled(5000, 'linha de texto normal').join('\n')));
      expect(r.length, lessThanOrEqualTo(SaidaAppService.limiteRasto));
    });
  });

  group('B3 — crash Java: a exceção guardada cola-se à saída certa', () {
    const t = 1796443624122; // 05/12/2026 04:07:04 (um dos 17 fechos reais)

    test('a saída CRASH leva a exceção que rebentou 1 s antes', () {
      final saidas = SaidaAppService.saidasDaPonte({
        'supported': true,
        'exits': [_saida('CRASH', t, importancia: 300)],
        'crashes_java': _crashes([_crash(t - 1000)]),
      }, comRasto: true);
      expect(saidas.length, 1);
      final s = saidas.single;
      expect(s['excecao'],
          'android.app.ForegroundServiceStartNotAllowedException');
      expect(s['rasto'], contains('Time limit already exhausted'));
      expect(s['rasto'], contains('ForegroundService.startForegroundService'));
      expect(s['idade_processo_ms'], 1900);
      expect(s['thread'], 'main');
      expect(s['importance'], 300, reason: 'o que já vinha não se perde');
    });

    test('duas saídas e um crash: só a mais próxima fica com ele', () {
      final saidas = SaidaAppService.saidasDaPonte({
        'supported': true,
        'exits': [
          _saida('CRASH', t),
          _saida('CRASH', t + 120000),
        ],
        'crashes_java': _crashes([_crash(t + 119500)]),
      }, comRasto: true);
      expect(saidas.length, 2);
      expect(saidas[0].containsKey('rasto'), isFalse);
      expect(saidas[1]['rasto'], contains('Time limit'));
    });

    test('crash longe de qualquer saída segue numa linha própria', () {
      // O sistema só devolve as 10 saídas mais recentes: o primeiro crash de
      // uma série (o mais útil) pode já não estar lá.
      final saidas = SaidaAppService.saidasDaPonte({
        'supported': true,
        'exits': [_saida('CRASH', t)],
        'crashes_java': _crashes([
          _crash(t - 5 * 60 * 1000,
              excecao: 'android.app.RemoteServiceException',
              mensagem: 'A foreground service of type dataSync did not stop'),
        ]),
      }, comRasto: true);
      expect(saidas.length, 2);
      expect(saidas[0].containsKey('rasto'), isFalse);
      final so = saidas[1];
      expect(so['reason'], 'CRASH');
      expect(so['so_rasto'], isTrue);
      expect(so['timestamp'], t - 5 * 60 * 1000);
      expect(so['excecao'], 'android.app.RemoteServiceException');
      expect(so['rasto'], contains('did not stop'));
    });

    test('falta de memória nunca recebe uma exceção, mesmo à mesma hora', () {
      final saidas = SaidaAppService.saidasDaPonte({
        'supported': true,
        'exits': [_saida('LOW_MEMORY', t, importancia: 400)],
        'crashes_java': _crashes([_crash(t - 500)]),
      }, comRasto: true);
      expect(saidas.first['reason'], 'LOW_MEMORY');
      expect(saidas.first.containsKey('rasto'), isFalse);
      expect(saidas.first.containsKey('excecao'), isFalse);
    });

    test('ANR com rasto do sistema: vira texto e os bytes não seguem', () {
      final saidas = SaidaAppService.saidasDaPonte({
        'supported': true,
        'exits': [
          _saida('ANR', t,
              importancia: 100,
              trace: Uint8List.fromList(utf8.encode(
                  '----- pid 1 -----\n"main" prio=5 tid=1 Blocked\n  at a.B.c(B.java:1)'))),
        ],
      }, comRasto: true);
      final s = saidas.single;
      expect(s.containsKey('trace'), isFalse);
      expect(s['rasto'], contains('"main" prio=5'));
      // O `extra` vai para uma coluna jsonb: tem de ser tudo JSON simples.
      expect(() => jsonEncode(s), returnsNormally);
    });

    test('interruptor desligado: nada de rasto, e os bytes também não seguem',
        () {
      final saidas = SaidaAppService.saidasDaPonte({
        'supported': true,
        'exits': [
          _saida('CRASH', t),
          _saida('ANR', t + 5000, trace: Uint8List.fromList(utf8.encode('x' * 50))),
        ],
        'crashes_java': _crashes([_crash(t - 800), _crash(t - 9000000)]),
      }, comRasto: false);
      expect(saidas.length, 2, reason: 'sem linhas extra de rasto');
      for (final s in saidas) {
        expect(s.containsKey('rasto'), isFalse);
        expect(s.containsKey('trace'), isFalse);
        expect(s.containsKey('excecao'), isFalse);
        expect(() => jsonEncode(s), returnsNormally);
      }
    });

    test('rasto enorme corta no limite; lixo guardado não rebenta', () {
      final saidas = SaidaAppService.saidasDaPonte({
        'supported': true,
        'exits': [_saida('CRASH', t)],
        'crashes_java': _crashes([_crash(t - 100, stack: 'at a.b.C\n' * 5000)]),
      }, comRasto: true);
      expect((saidas.single['rasto'] as String).length,
          lessThanOrEqualTo(SaidaAppService.limiteRasto));

      for (final lixo in <Object?>['{{nao e json', '', null, 42, '{"a":1}']) {
        final r = SaidaAppService.saidasDaPonte({
          'supported': true,
          'exits': [_saida('CRASH', t)],
          'crashes_java': lixo,
        }, comRasto: true);
        expect(r.length, 1);
        expect(r.single.containsKey('rasto'), isFalse);
      }
    });

    test('app antiga (sem crashes_java nem trace) fica igual ao que era', () {
      final original = _saida('CRASH', t, importancia: 125);
      final saidas = SaidaAppService.saidasDaPonte(
          {'supported': true, 'exits': [Map<String, dynamic>.from(original)]},
          comRasto: true);
      expect(saidas.single, original);
    });
  });

  group('B3 — a linha que vai para o servidor', () {
    test('sem exceção fica como era (com a memória quando existe)', () {
      expect(SaidaAppService.mensagemDaLinha('LOW_MEMORY', {'pss_kb': 170 * 1024}),
          'App fechou: LOW_MEMORY (memoria 170 MB)');
      expect(SaidaAppService.mensagemDaLinha('CRASH', {'pss_kb': 0}),
          'App fechou: CRASH');
    });

    test('com exceção, o nome curto dela vem na primeira linha', () {
      expect(
          SaidaAppService.mensagemDaLinha('CRASH', {
            'pss_kb': 0,
            'excecao': 'android.app.ForegroundServiceStartNotAllowedException',
          }),
          'App fechou: CRASH (ForegroundServiceStartNotAllowedException)');
    });
  });

  group('achado-14 — o que o main.dart manda ao servidor por cada fecho', () {
    test('o rasto sai do extra e vai à parte; o resto fica igual', () {
      final extra = <String, dynamic>{
        'reason': 'CRASH',
        'timestamp': 1796445422278,
        'pss_kb': 0,
        'excecao': 'android.app.ForegroundServiceStartNotAllowedException',
        'rasto': 'android.app.ForegroundServiceStartNotAllowedException: x\n\tat a.b',
      };
      final l = SaidaAppService.linhaParaRegisto('CRASH', extra);
      expect(l.rasto, startsWith('android.app.ForegroundServiceStartNotAllowedException'));
      expect(l.extra.containsKey('rasto'), isFalse,
          reason: 'a coluna extra (jsonb) tem teto: o rasto não pode ir lá');
      expect(l.extra['excecao'], extra['excecao']);
      expect(l.extra['timestamp'], 1796445422278);
      expect(l.mensagem, 'App fechou: CRASH (ForegroundServiceStartNotAllowedException)');
      expect(extra.containsKey('rasto'), isTrue,
          reason: 'o mapa de quem chama (a fila) não é mexido');
    });

    test('sem rasto (ou rasto vazio): stack_trace vai vazio e nada rebenta', () {
      final a = SaidaAppService.linhaParaRegisto(
          'LOW_MEMORY', {'reason': 'LOW_MEMORY', 'pss_kb': 174080});
      expect(a.rasto, isNull);
      expect(a.mensagem, 'App fechou: LOW_MEMORY (memoria 170 MB)');
      final b = SaidaAppService.linhaParaRegisto('CRASH', {'rasto': ''});
      expect(b.rasto, isNull);
      // Um rasto que não seja texto (linha antiga guardada na fila) não rebenta.
      final c = SaidaAppService.linhaParaRegisto('CRASH', {'rasto': 42});
      expect(c.rasto, isNull);
      expect(c.extra.containsKey('rasto'), isFalse);
    });

    test('o main.dart usa esta função e mais nenhuma conta à parte', () {
      final fonte = _fonte('lib/main.dart');
      expect(fonte, contains('SaidaAppService.linhaParaRegisto(motivo, extra)'));
      expect(fonte, contains("screen: 'saida_app'"));
      expect(fonte, contains('rasto: linha.rasto'));
    });
  });

  group('B3 — leitura da ponte nativa e interruptor', () {
    const canal = MethodChannel('pt.boraapp.bora/native');
    final mensageiro =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const t = 1796445422278;

    tearDown(() => mensageiro.setMockMethodCallHandler(canal, null));

    test('sem nada para mandar, o interruptor nem é consultado', () async {
      mensageiro.setMockMethodCallHandler(canal, (call) async {
        expect(call.method, 'getUnreportedExitInfo');
        return {
          'supported': true,
          'exits': [_saida('LOW_MEMORY', t, importancia: 400)],
          'crashes_java': '',
        };
      });
      var consultas = 0;
      final r = await SaidaAppService.lerDaPonte(rastoLigado: () async {
        consultas++;
        return true;
      });
      expect(r.saidas.single['reason'], 'LOW_MEMORY');
      expect(consultas, 0);
    });

    test('com rasto e interruptor ligado, o rasto segue', () async {
      mensageiro.setMockMethodCallHandler(
          canal,
          (call) async => {
                'supported': true,
                'exits': [_saida('CRASH', t, importancia: 300)],
                'crashes_java': _crashes([_crash(t - 1200)]),
              });
      final r = await SaidaAppService.lerDaPonte(rastoLigado: () async => true);
      expect(r.saidas.single['rasto'], contains('Time limit already exhausted'));
    });

    test('interruptor desligado no painel: a linha segue sem rasto', () async {
      mensageiro.setMockMethodCallHandler(
          canal,
          (call) async => {
                'supported': true,
                'exits': [_saida('CRASH', t, importancia: 300)],
                'crashes_java': _crashes([_crash(t - 1200)]),
              });
      final r = await SaidaAppService.lerDaPonte(rastoLigado: () async => false);
      expect(r.saidas.single['reason'], 'CRASH');
      expect(r.saidas.single.containsKey('rasto'), isFalse);
    });

    test('interruptor que falha conta como ligado (o rasto é para diagnóstico)',
        () async {
      mensageiro.setMockMethodCallHandler(
          canal,
          (call) async => {
                'supported': true,
                'exits': [_saida('CRASH', t, importancia: 300)],
                'crashes_java': _crashes([_crash(t - 1200)]),
              });
      final r = await SaidaAppService.lerDaPonte(
          rastoLigado: () async => throw StateError('sem rede'));
      expect(r.saidas.single.containsKey('rasto'), isTrue);
    });

    test('Android antigo (supported=false) sem exceções: vale a marca, nada a mandar',
        () async {
      mensageiro.setMockMethodCallHandler(
          canal, (call) async => {'supported': false});
      final r = await SaidaAppService.lerDaPonte();
      expect(r.suportado, isFalse);
      expect(r.saidas, isEmpty);
    });

    test('achado-13 — Android 7 a 10: a exceção guardada segue mesmo sem a lista do sistema',
        () async {
      mensageiro.setMockMethodCallHandler(
          canal,
          (call) async => {
                'supported': false,
                'crashes_java': _crashes([_crash(t - 1200)]),
              });
      final r = await SaidaAppService.lerDaPonte(rastoLigado: () async => true);
      expect(r.suportado, isFalse, reason: 'a marca "à frente" continua a valer');
      expect(r.saidas.single['reason'], 'CRASH');
      expect(r.saidas.single['so_rasto'], isTrue);
      expect(r.saidas.single['rasto'], contains('Time limit already exhausted'));
    });

    test('achado-13 — Android antigo com o interruptor desligado: não manda rasto nenhum',
        () async {
      mensageiro.setMockMethodCallHandler(
          canal,
          (call) async => {
                'supported': false,
                'crashes_java': _crashes([_crash(t - 1200)]),
              });
      final r = await SaidaAppService.lerDaPonte(rastoLigado: () async => false);
      expect(r.saidas, isEmpty);
    });

    test('a chave do interruptor existe, nasce ligada e desliga-se', () async {
      expect(InterruptoresApp.rastoSaidaApp, 'saida_app_guardar_rasto');
      final fonte = _fonte('lib/services/interruptores_app.dart');
      expect(fonte, contains('rastoSaidaApp: true'),
          reason: 'valor de recurso: ligado');
      InterruptoresApp.instance
          .definirParaTeste({InterruptoresApp.rastoSaidaApp: false});
      expect(
          await InterruptoresApp.instance.ligado(InterruptoresApp.rastoSaidaApp),
          isFalse);
      InterruptoresApp.instance.esquecer();

      final sql = _fonte(
          'supabase/migrations/20261205115744_nota90_b3_interruptor_rasto_saida_app.sql');
      expect(sql, contains("'saida_app_guardar_rasto'"));
      expect(sql, contains('on conflict (key) do nothing'));
    });
  });

  group('achado-12 — a pista do fecho só sai do aparelho com o servidor a confirmar', () {
    const t = 1796445422278;

    Future<SharedPreferences> prefsVazias() async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      return SharedPreferences.getInstance();
    }

    Map<String, dynamic> crashComRasto() => <String, dynamic>{
          ..._saida('CRASH', t, importancia: 300),
          'rasto': 'java.lang.IllegalStateException: sem rede\n\tat pt.boraapp.X',
        };

    test('servidor confirma: a linha segue e a fila fica vazia', () async {
      final prefs = await prefsVazias();
      final recebidas = <Map<String, dynamic>>[];
      final n = await SaidaAppService.despacharFila(prefs, (motivo, extra) async {
        recebidas.add({'motivo': motivo, ...extra});
        return true;
      }, novas: [crashComRasto()]);
      expect(n, 1);
      expect(recebidas.single['motivo'], 'CRASH');
      expect(recebidas.single['rasto'], contains('IllegalStateException'));
      expect(recebidas.single.containsKey('reenvio'), isFalse);
      expect(SaidaAppService.lerFila(prefs), isEmpty);
      expect(prefs.getString(SaidaAppService.chaveFila), isNull);
    });

    test('sem rede: a linha fica guardada COM o rasto e segue no arranque seguinte',
        () async {
      final prefs = await prefsVazias();
      // 1.º arranque: quem regista tira o rasto do mapa (como o main.dart) e falha.
      final n1 = await SaidaAppService.despacharFila(prefs, (motivo, extra) async {
        extra.remove('rasto');
        return false;
      }, novas: [crashComRasto()]);
      expect(n1, 0);
      final guardada = SaidaAppService.lerFila(prefs).single;
      expect(guardada['tentativas'], 1);
      expect((guardada['linha'] as Map)['rasto'], contains('IllegalStateException'),
          reason: 'a fila guarda a sua cópia: o rasto não se pode perder');

      // 2.º arranque: sem saídas novas, o servidor responde.
      final recebidas = <Map<String, dynamic>>[];
      final n2 = await SaidaAppService.despacharFila(prefs, (motivo, extra) async {
        recebidas.add({'motivo': motivo, ...extra});
        return true;
      });
      expect(n2, 1);
      expect(recebidas.single['motivo'], 'CRASH');
      expect(recebidas.single['rasto'], contains('IllegalStateException'));
      expect(recebidas.single['reenvio'], 1, reason: 'o painel vê que é 2.ª tentativa');
      expect(SaidaAppService.lerFila(prefs), isEmpty);
    });

    test('quem regista rebenta ou não responde: conta como falha, sem rebentar a app',
        () async {
      final prefs = await prefsVazias();
      final n = await SaidaAppService.despacharFila(
          prefs, (motivo, extra) async => throw StateError('sem sessão'),
          novas: [crashComRasto()]);
      expect(n, 0);
      expect(SaidaAppService.lerFila(prefs).single['tentativas'], 1);
    });

    test('uma linha que falha sempre é largada ao fim de ${SaidaAppService.maxTentativas} arranques',
        () async {
      final prefs = await prefsVazias();
      Future<bool> falha(String m, Map<String, dynamic> e) async => false;
      await SaidaAppService.despacharFila(prefs, falha, novas: [crashComRasto()]);
      for (var i = 1; i < SaidaAppService.maxTentativas; i++) {
        expect(SaidaAppService.lerFila(prefs), hasLength(1), reason: 'arranque $i');
        await SaidaAppService.despacharFila(prefs, falha);
      }
      expect(SaidaAppService.lerFila(prefs), isEmpty);
    });

    test('a fila tem teto: ficam as ${SaidaAppService.maxNaFila} mais recentes',
        () async {
      final prefs = await prefsVazias();
      final muitas = [
        for (var i = 0; i < SaidaAppService.maxNaFila + 5; i++)
          _saida('LOW_MEMORY', t + i),
      ];
      await SaidaAppService.despacharFila(prefs, (m, e) async => false, novas: muitas);
      final fila = SaidaAppService.lerFila(prefs);
      expect(fila, hasLength(SaidaAppService.maxNaFila));
      expect((fila.first['linha'] as Map)['timestamp'], t + 5);
      expect((fila.last['linha'] as Map)['timestamp'], t + SaidaAppService.maxNaFila + 4);
    });

    test('só a que falhou fica: as confirmadas não se repetem', () async {
      final prefs = await prefsVazias();
      await SaidaAppService.despacharFila(prefs, (motivo, extra) async {
        return extra['timestamp'] != t + 1;
      }, novas: [_saida('ANR', t), _saida('CRASH', t + 1), _saida('LOW_MEMORY', t + 2)]);
      final fila = SaidaAppService.lerFila(prefs);
      expect((fila.single['linha'] as Map)['timestamp'], t + 1);
    });

    test('texto estragado nas preferências conta como fila vazia', () async {
      SharedPreferences.setMockInitialValues(
          <String, Object>{SaidaAppService.chaveFila: '{isto não é uma lista'});
      final prefs = await SharedPreferences.getInstance();
      expect(SaidaAppService.lerFila(prefs), isEmpty);
      expect(await SaidaAppService.despacharFila(prefs, (m, e) async => true), 0);
    });

    test('sem preferências (aparelho sem armazenamento): manda na mesma', () async {
      final n = await SaidaAppService.despacharFila(null, (m, e) async => true,
          novas: [crashComRasto()]);
      expect(n, 1);
    });

    test('o main.dart devolve o resultado do servidor a quem guarda a fila', () {
      final fonte = _fonte('lib/main.dart');
      expect(fonte, contains('Future<bool> _registarSaidaApp('));
      expect(fonte, contains('Future<bool> _gravarLinhaDiagnostico('));
      expect(fonte, contains("await supabase.rpc('log_client_crash'"));
    });
  });

  group('B3 — lado nativo (só o CI compila: guarda-se o essencial)', () {
    final manifesto = _fonte('android/app/src/main/AndroidManifest.xml');
    final app = _fonte(
        'android/app/src/main/kotlin/pt/boraapp/bora/BoraApplication.kt');
    final atividade =
        _fonte('android/app/src/main/kotlin/pt/boraapp/bora/MainActivity.kt');

    test('a Application da Bora está ligada no manifesto', () {
      expect(manifesto, contains('android:name="pt.boraapp.bora.BoraApplication"'));
      expect(app, contains('class BoraApplication : android.app.Application()'));
    });

    test('guarda a exceção e entrega SEMPRE ao tratador que já lá estava', () {
      expect(app, contains('Thread.setDefaultUncaughtExceptionHandler'));
      expect(app, contains('Thread.getDefaultUncaughtExceptionHandler()'));
      expect(app, contains('anterior.uncaughtException(fio, erro)'),
          reason: 'sem isto a app ficava pendurada em vez de fechar');
      expect(app, contains('.commit()'),
          reason: 'o processo morre a seguir: apply() podia não chegar ao disco');
      expect(app, contains('MAX_RASTO'));
      expect(app, contains('MAX_CRASHES'));
    });

    test('achado-13 — em Android antigo a ponte entrega as exceções guardadas', () {
      expect(
          atividade,
          contains(
              'return hashMapOf("supported" to false, "crashes_java" to entregarCrashesJava(prefs))'));
      expect(atividade, isNot(contains('return hashMapOf("supported" to false)')));
    });

    test('a ponte devolve os crashes guardados e o rasto do sistema com teto', () {
      expect(atividade, contains('"crashes_java" to'));
      expect(atividade, contains('BoraApplication.CHAVE_CRASHES'));
      expect(atividade, contains('traceInputStream'));
      expect(atividade, contains('MAX_BYTES_RASTO'));
      // As duas pontas têm de usar o mesmo ficheiro de preferências.
      expect(app, contains('const val PREFS_SAIDA = "bora_saida_app"'));
      expect(atividade, contains('getSharedPreferences(BoraApplication.PREFS_SAIDA'));
    });
  });

  group('B3 — painel admin (PT-BR)', () {
    Map<String, dynamic> linha(String motivo, int importancia,
            {String? stack, String? excecao}) =>
        {
          'platform': 'android',
          'screen': 'saida_app',
          'device_model': 'samsung SM-A366B',
          'user_id': 'u1',
          'created_at': '2026-12-05T08:01:15Z',
          'stack_trace': stack,
          'extra': {
            'reason': motivo,
            'importance': importancia,
            'pss_kb': 0,
            if (excecao != null) 'excecao': excecao,
          },
        };

    test('cada leitura explica em português simples', () {
      expect(leituraQuemFechou(QuemFechou.androidMemoriaEmFundo),
          allOf(contains('normal'), contains('segundo plano')));
      expect(leituraQuemFechou(QuemFechou.erroNosso), contains('Erro nosso'));
      expect(leituraQuemFechou(QuemFechou.travouNosso), contains('ANR'));
      for (final q in QuemFechou.values) {
        expect(leituraQuemFechou(q), isNotEmpty);
        expect(rotuloQuemFechou(q), isNotEmpty);
      }
    });

    test('a importância do processo vem com o termo técnico entre parênteses',
        () {
      expect(nomeImportancia(125), contains('FOREGROUND_SERVICE'));
      expect(nomeImportancia(125), contains('sem tela aberta'));
      expect(nomeImportancia(400), contains('CACHED'));
      expect(nomeImportancia(100), contains('na tela'));
      expect(nomeImportancia(null), '—');
      expect(nomeImportancia(777), '777');
    });

    test('conta quem fechou e quantas linhas trazem rastro', () {
      final rows = [
        linha('LOW_MEMORY', 400),
        linha('LOW_MEMORY', 400),
        linha('CRASH', 125, stack: 'java.lang.X\n at a.b', excecao: 'java.lang.X'),
        linha('CRASH', 300),
        linha('SIGNALED', 230),
      ];
      final c = contarQuemFechou(rows);
      expect(c[QuemFechou.androidMemoriaEmFundo], 2);
      expect(c[QuemFechou.erroNosso], 2);
      expect(c[QuemFechou.sistemaOuFabricante], 1);
      expect(c[QuemFechou.androidMemoriaEmUso], isNull);
      final grupos = agruparFechos(rows);
      final crash = grupos.firstWhere((g) => g.motivo == 'CRASH');
      expect(crash.comRastro, 1);
      expect(grupos.firstWhere((g) => g.motivo == 'LOW_MEMORY').comRastro, 0);
    });

    testWidgets('o resumo mostra quem fechou, com as contas', (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: ResumoQuemFechou(rows: [
              linha('LOW_MEMORY', 400),
              linha('LOW_MEMORY', 400),
              linha('LOW_MEMORY', 400),
              linha('CRASH', 125, stack: 'x'),
              linha('CRASH', 300),
            ]),
          ),
        ),
      ));
      expect(find.byKey(const Key('fechos_quem_fechou')), findsOneWidget);
      expect(find.textContaining('2 × Erro nosso (crash)'), findsOneWidget);
      expect(find.textContaining('3 × Android liberou memória (normal)'),
          findsOneWidget);
      expect(find.textContaining('1 com rastro'), findsOneWidget);
      expect(find.textContaining('arrastar para fora'), findsOneWidget,
          reason: 'diz que o fecho pela pessoa não aparece aqui');
      expect(tester.takeException(), isNull);
    });

    test('detalhe de um fecho: motivo, importância, leitura e exceção', () {
      final linhas = linhasDoDetalheDoFecho(linha('CRASH', 300,
          excecao: 'android.app.ForegroundServiceStartNotAllowedException')
        ..['extra'] = {
          'reason': 'CRASH',
          'importance': 300,
          'excecao': 'android.app.ForegroundServiceStartNotAllowedException',
          'idade_processo_ms': 1900,
          'timestamp': 1796445422278,
        });
      final texto = linhas.join('\n');
      expect(texto, contains('Erro no código Java/Kotlin (CRASH)'));
      expect(texto, contains('SERVICE'));
      expect(texto, contains('Erro nosso'));
      expect(texto, contains('ForegroundServiceStartNotAllowedException'));
      expect(texto, contains('1,9 s'), reason: 'idade do processo ao morrer');
      expect(texto, contains('05/12 04:37'),
          reason: 'hora do fecho no celular, em Lisboa');
      // Linha que não é de fecho não ganha nada.
      expect(linhasDoDetalheDoFecho({'screen': null, 'extra': null}), isEmpty);
    });
  });

  // achado-17 (05/12/2026, revisão do B3): quando o que rebenta está dentro de
  // um serviço (onCreate/onStartCommand), o Android embrulha a exceção num
  // RuntimeException ("Unable to start service …"). É o caso do fecho que este
  // bloco persegue: o startForeground do plugin é chamado no onStartCommand.
  // Sem ler a linha "Caused by:", a primeira linha do registo e o campo
  // `excecao` diziam só "RuntimeException".
  group('achado-17 — exceção embrulhada pelo Android: vale a causa de dentro', () {
    const t = 1796443624122;
    const embrulho = 'java.lang.RuntimeException';
    const deDentro = 'android.app.ForegroundServiceStartNotAllowedException';
    const rastoReal = '$embrulho: Unable to start service '
        'com.pravera.flutter_foreground_task.service.ForegroundService@9a1b2c '
        'with Intent { cmp=pt.boraapp.bora/com.pravera.flutter_foreground_task.service.ForegroundService }: '
        '$deDentro: Time limit already exhausted for foreground service type dataSync\n'
        '\tat android.app.ActivityThread.handleServiceArgs(ActivityThread.java:5268)\n'
        '\tat android.app.ActivityThread\$H.handleMessage(ActivityThread.java:2531)\n'
        '\tat android.os.Looper.loop(Looper.java:342)\n'
        'Caused by: $deDentro: Time limit already exhausted for foreground service type dataSync\n'
        '\tat android.app.Service.startForeground(Service.java:776)\n'
        '\tat com.pravera.flutter_foreground_task.service.ForegroundService.startForegroundService(ForegroundService.kt:257)\n'
        '\t... 9 more\n';

    CrashJava crash(String stack, {String excecao = embrulho}) => CrashJava(
        carimboMs: t, thread: 'main', excecao: excecao, mensagem: '', stack: stack);

    test('lê a última "Caused by:" do rasto', () {
      expect(crash(rastoReal).causaRaiz, deDentro);
      // Cadeia de três: vale a mais funda.
      expect(
          crash('a.A: x\n\tat a.A.f(A.kt:1)\n'
                  'Caused by: b.B: y\n\tat b.B.g(B.kt:2)\n'
                  'Caused by: c.C\$Dentro: z\n\tat c.C.h(C.kt:3)\n')
              .causaRaiz,
          r'c.C$Dentro');
    });

    test('sem causa encadeada (ou igual à de fora) não inventa nada', () {
      expect(
          crash('android.app.RemoteServiceException: did not stop within its timeout\n'
                  '\tat android.app.ActivityThread.throwRemoteServiceException(ActivityThread.java:2200)\n',
              excecao: 'android.app.RemoteServiceException')
              .causaRaiz,
          '');
      expect(crash('', excecao: deDentro).causaRaiz, '');
      expect(
          crash('x.X: a\n\tat x.X.f(X.kt:1)\nCaused by: x.X: b\n', excecao: 'x.X')
              .causaRaiz,
          '');
      // "Caused by" a meio de uma mensagem não conta: só no início da linha.
      expect(crash('x.X: falhou. Caused by: nada\n\tat x.X.f(X.kt:1)\n').causaRaiz, '');
    });

    test('a saída CRASH leva a causa, e a primeira linha do registo diz o nome dela', () {
      final s = SaidaAppService.saidasDaPonte({
        'supported': true,
        'exits': [_saida('CRASH', t, importancia: 300)],
        'crashes_java': _crashes([
          _crash(t - 1000, excecao: embrulho, mensagem: 'Unable to start service', stack: rastoReal),
        ]),
      }, comRasto: true).single;
      expect(s['excecao'], embrulho, reason: 'a de fora continua a seguir');
      expect(s['causa'], deDentro);
      final linha = SaidaAppService.linhaParaRegisto('CRASH', s);
      expect(linha.mensagem,
          'App fechou: CRASH (ForegroundServiceStartNotAllowedException)');
      expect(linha.extra['causa'], deDentro);
      expect(linha.rasto, contains('Caused by: $deDentro'));
    });

    test('sem causa a linha fica como era (não aparece o campo)', () {
      final s = SaidaAppService.saidasDaPonte({
        'supported': true,
        'exits': [_saida('CRASH', t, importancia: 300)],
        'crashes_java': _crashes([_crash(t - 1000)]),
      }, comRasto: true).single;
      expect(s.containsKey('causa'), isFalse);
      expect(SaidaAppService.linhaParaRegisto('CRASH', s).mensagem,
          'App fechou: CRASH (ForegroundServiceStartNotAllowedException)');
    });

    test('painel: o detalhe do fecho mostra a causa de dentro, em PT-BR', () {
      final texto = linhasDoDetalheDoFecho({
        'screen': 'saida_app',
        'stack_trace': rastoReal,
        'extra': {
          'reason': 'CRASH',
          'importance': 300,
          'excecao': embrulho,
          'causa': deDentro,
        },
      }).join('\n');
      expect(texto, contains('Exceção: $embrulho'));
      expect(texto, contains('Causa (exceção de dentro): $deDentro'));
      // Linha sem causa não ganha a linha a mais.
      final semCausa = linhasDoDetalheDoFecho({
        'screen': 'saida_app',
        'extra': {'reason': 'CRASH', 'importance': 300, 'excecao': embrulho},
      }).join('\n');
      expect(semCausa, isNot(contains('Causa (')));
    });
  });
}
