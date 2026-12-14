// Robô do Facebook e Instagram (missão robo-facebook-2026-12-14): o separador
// "Facebook e Instagram" de Conversas ao vivo lista as conversas da página,
// liga e desliga o robô e cada canal, abre a conversa e responde como Equipa
// Bora. Sem rede: o serviço é falso e o Supabase nunca é inicializado.
import 'package:bora_app/screens/admin/admin_conversas_ao_vivo_screen.dart';
import 'package:bora_app/screens/admin/admin_redes_bora_painel.dart';
import 'package:bora_app/services/admin_conversas_service.dart';
import 'package:bora_app/services/admin_redes_bora_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

Map<String, dynamic> _linha(
  int id, {
  String fio = 'fb:t1',
  String canal = 'facebook_messenger',
  String direcao = 'entrada',
  String quem = 'cliente',
  String estado = 'novo',
  String texto = 'Olá',
  String? autor = 'Ricardo França',
  String porta = 'navegador-pc',
  String? lida,
  bool escalado = false,
  String minuto = '10',
}) =>
    {
      'id': id,
      'criado_em': '2026-12-14T16:$minuto:00Z',
      'canal': canal,
      'direcao': direcao,
      'fio': fio,
      'texto': texto,
      'quem': quem,
      'estado': estado,
      'autor': autor,
      'porta': porta,
      'link':
          'https://business.facebook.com/latest/inbox/all?selected_item_id=t1',
      'lida_equipa_em': lida,
      'detalhe': {'escalado': escalado},
    };

List<MensagemRedes> _ms(List<Map<String, dynamic>> l) =>
    l.map(MensagemRedes.fromMap).toList();

class _Falso extends AdminRedesBoraService {
  _Falso({required this.linhas, this.erro});

  final List<Map<String, dynamic>> linhas;
  final Object? erro;
  bool ligado = true;
  Map<String, bool> canais = {};
  final List<String> chamadas = [];

  @override
  Future<List<FioRedes>> listar({int dias = 14, int limite = 800}) async {
    chamadas.add('listar');
    if (erro != null) throw erro!;
    return agruparFios(_ms(linhas));
  }

  @override
  Future<FioRedes> conversa(String fio) async {
    chamadas.add('conversa:$fio');
    return agruparFios(_ms(linhas.where((l) => l['fio'] == fio).toList()))
        .first;
  }

  @override
  Future<void> responder(FioRedes fio, String texto) async =>
      chamadas.add('responder:${fio.fio}:${fio.ultimaEntrada?.id}:$texto');

  @override
  Future<void> marcarLidas(FioRedes fio) async =>
      chamadas.add('lidas:${fio.fio}');

  @override
  Future<DefinicoesRedes> definicoes() async =>
      DefinicoesRedes(ligado: ligado, canais: canais);

  @override
  Future<void> ligarRobo(bool v) async {
    chamadas.add('robo:$v');
    ligado = v;
  }

  @override
  Future<void> ligarCanais(Map<String, bool> c) async {
    chamadas.add(
        'canais:${c.entries.where((e) => !e.value).map((e) => e.key).join(',')}');
    canais = c;
  }

  @override
  VoidCallback ouvir(void Function() aoMudar) {
    chamadas.add('tempo_real');
    return () => chamadas.add('desligou');
  }
}

class _ConversasVazias extends AdminConversasService {
  const _ConversasVazias();

  @override
  Future<List<ConversaAoVivo>> listar({
    int limite = 200,
    bool soEsperaEquipa = false,
    String? origem,
  }) async =>
      const [];
}

void _ecraGrande(WidgetTester t) {
  t.view.physicalSize = const Size(1000, 1800);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
}

final _conversaDinheiro = [
  _linha(1,
      fio: 'fb:t2',
      autor: 'Luis Guerrinha',
      texto: 'Paguei duas vezes',
      estado: 'escalado',
      minuto: '05'),
  _linha(2,
      fio: 'fb:t2',
      direcao: 'saida',
      quem: 'robo',
      estado: 'confirmado',
      autor: null,
      texto: 'Vamos ver isso e mandamos-te mensagem.',
      escalado: true,
      minuto: '06'),
];

final _conversaOvos = [
  _linha(3,
      texto: 'Têm ovos?',
      estado: 'respondido',
      lida: '2026-12-14T16:12:00Z',
      minuto: '08'),
  _linha(4,
      direcao: 'saida',
      quem: 'robo',
      estado: 'confirmado',
      autor: null,
      texto: 'Temos! https://app.boraguarda.com/#/loja/ovos-frescos-guarda',
      minuto: '09'),
  _linha(5, texto: 'E entregam na Sequeira?', minuto: '11'),
];

void main() {
  group('dados', () {
    test('agrupa por conversa, a mais recente primeiro', () {
      final fios = agruparFios(_ms([..._conversaDinheiro, ..._conversaOvos]));
      expect(fios.map((f) => f.fio), ['fb:t1', 'fb:t2']);
      final ovos = fios.first;
      expect(ovos.mensagens.map((m) => m.id), [3, 4, 5]);
      expect(ovos.autor, 'Ricardo França');
      expect(ovos.naoLidas, 1);
      expect(ovos.ultimaEntrada!.id, 5);
      expect(ovos.aEsperaEquipa, isFalse);
      expect(fios.last.aEsperaEquipa, isTrue);
    });

    test('resposta que falhou de vez também fica à espera da equipa', () {
      final f = agruparFios(_ms([
        _linha(1, estado: 'a-responder'),
        _linha(2, direcao: 'saida', quem: 'robo', estado: 'erro', minuto: '11'),
      ])).single;
      expect(f.aEsperaEquipa, isTrue);
    });

    test('definições: robô e canais; canal sem valor fica ligado', () {
      final d = DefinicoesRedes.dasLinhas([
        {'key': 'voz_redes_robo_ligado', 'value': true},
        {
          'key': 'voz_redes_canais',
          'value': {'instagram_dm': false}
        },
      ]);
      expect(d.ligado, isTrue);
      expect(d.canalLigado('instagram_dm'), isFalse);
      expect(d.canalLigado('facebook_messenger'), isTrue);
    });

    test('CSV: uma linha por mensagem, com canal em palavras', () {
      final linhas = linhasCsvRedes(agruparFios(_ms(_conversaOvos)));
      expect(linhas.length, 3);
      expect(linhas.first.length, kCabecalhosCsvRedes.length);
      expect(linhas.first[1], 'Messenger');
      expect(linhas[1][2], 'saída');
    });

    test('tabela por instalar é reconhecida', () {
      expect(
          redesEmFalta(const PostgrestException(
              message: 'Could not find the table', code: 'PGRST205')),
          isTrue);
      expect(redesEmFalta(Exception('outra coisa')), isFalse);
    });
  });

  group('ecrã', () {
    testWidgets('o separador Facebook e Instagram mostra as conversas',
        (t) async {
      _ecraGrande(t);
      final falso = _Falso(linhas: [..._conversaDinheiro, ..._conversaOvos]);
      await t.pumpWidget(MaterialApp(
          home: AdminConversasAoVivoScreen(
              servico: const _ConversasVazias(), redes: falso, aoVivo: false)));
      await t.pumpAndSettle();
      await t.ensureVisible(find.text('Facebook e Instagram'));
      await t.tap(find.text('Facebook e Instagram'));
      await t.pumpAndSettle();
      expect(falso.chamadas, contains('listar'));
      expect(find.text('Ricardo França'), findsOneWidget);
      expect(find.text('Luis Guerrinha'), findsOneWidget);
      expect(find.byKey(const ValueKey('fio_a_espera')), findsOneWidget);
      expect(find.byKey(const ValueKey('fio_nao_lidas')), findsWidgets);

      // Só à espera da equipa: as duas têm algo por ver (uma não lida, uma passada à equipa).
      await t.tap(find.byKey(const ValueKey('redes_so_espera')));
      await t.pumpAndSettle();
      expect(find.text('Luis Guerrinha'), findsOneWidget);
    });

    testWidgets('liga e desliga o robô e um canal', (t) async {
      _ecraGrande(t);
      final falso = _Falso(linhas: _conversaOvos);
      await t.pumpWidget(MaterialApp(
          home:
              Scaffold(body: PainelRedesBora(servico: falso, aoVivo: false))));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('redes_robo_ligado')));
      await t.pumpAndSettle();
      expect(falso.chamadas, contains('robo:false'));
      expect(find.textContaining('Robô do Facebook desligado'), findsOneWidget);

      await t.tap(find.byKey(const ValueKey('redes_canal_instagram_dm')));
      await t.pumpAndSettle();
      expect(falso.chamadas, contains('canais:instagram_dm'));
    });

    testWidgets('abre a conversa, marca lida e responde como Equipa Bora',
        (t) async {
      _ecraGrande(t);
      final falso = _Falso(linhas: _conversaOvos);
      await t.pumpWidget(MaterialApp(
          home:
              Scaffold(body: PainelRedesBora(servico: falso, aoVivo: false))));
      await t.pumpAndSettle();
      await t.tap(find.text('Ricardo França'));
      await t.pumpAndSettle();
      expect(falso.chamadas, contains('conversa:fb:t1'));
      expect(falso.chamadas, contains('lidas:fb:t1'));
      expect(find.text('E entregam na Sequeira?'), findsOneWidget);
      expect(find.textContaining('Publicada'), findsOneWidget);

      // Vazio não envia.
      await t.tap(find.byKey(const ValueKey('redes_enviar')));
      await t.pumpAndSettle();
      expect(falso.chamadas.where((c) => c.startsWith('responder')), isEmpty);

      // O aviso some antes de escrever (tapava o botão).
      await t.pump(const Duration(seconds: 5));
      await t.pumpAndSettle();
      await t.enterText(
          find.byKey(const ValueKey('redes_texto')), 'Sim, entregamos!');
      await t.tap(find.byKey(const ValueKey('redes_enviar')));
      await t.pumpAndSettle();
      expect(falso.chamadas, contains('responder:fb:t1:5:Sim, entregamos!'));
      expect(find.textContaining('Mensagem na fila'), findsOneWidget);
    });

    testWidgets('ao vivo: liga o tempo real e desliga ao sair', (t) async {
      final falso = _Falso(linhas: _conversaOvos);
      await t.pumpWidget(
          MaterialApp(home: Scaffold(body: PainelRedesBora(servico: falso))));
      await t.pump();
      expect(falso.chamadas, contains('tempo_real'));
      await t.pumpWidget(const SizedBox());
      expect(falso.chamadas, contains('desligou'));
    });

    testWidgets('sem a migração: frase calma, nunca o erro cru', (t) async {
      final falso = _Falso(
          linhas: const [],
          erro: const PostgrestException(
              message: 'relation does not exist', code: '42P01'));
      await t.pumpWidget(MaterialApp(
          home:
              Scaffold(body: PainelRedesBora(servico: falso, aoVivo: false))));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('redes_em_falta')), findsOneWidget);
      expect(find.textContaining('42P01'), findsNothing);
    });
  });
}
