// nota-90 B23 (06/12/2026) — Assistente do parceiro.
// Os números conhecidos abaixo são os mesmos do duplo de partner_weekly_report_data na prova SQL
// (docs/propostas/nota-90-2026-12-05/b23/00_base_local.sql) e "factos" é exatamente o que
// partner_assistente_contexto devolveu lá (ver saida_prova.txt).
import 'package:bora_app/l10n/bora_lang.dart';
import 'package:bora_app/models/assistente_parceiro_model.dart';
import 'package:bora_app/screens/admin/admin_assistente_parceiro_screen.dart';
import 'package:bora_app/screens/partner/assistente_parceiro_screen.dart';
import 'package:bora_app/services/assistente_parceiro_service.dart';
import 'package:bora_app/services/interruptores_app.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _factos = <String, dynamic>{
  'semana_passada': {
    'inicio_txt': '24/11',
    'fim_txt': '30/11',
    'pedidos': 12,
    'pedidos_semana_anterior': 8,
    'variacao_pct': 50,
    'vendas': 340.50,
    'parte_loja': 289.43,
    'acerto_liquido': 120.25,
    'acerto_sentido': 'bora_pays_partner',
    'prato_top': {'product_id': 'p-gyoza', 'nome': 'Gyoza', 'pedidos': 9, 'vistas': 30, 'em_destaque': false},
    'hora_pico': {'hora': 20, 'pedidos': 5},
  },
  'esta_semana': {'inicio_txt': '01/12', 'pedidos': 4, 'vendas': 98.0},
  'promocao': {'nome': 'Temaki salmão', 'vistas': 40, 'pedidos': 2, 'conversao_pct': 5},
};

Map<String, dynamic> _respostaServidor({String? resposta = 'Correu bem: 12 pedidos.', String? reason}) => {
      'ok': true,
      'resposta': resposta,
      'reason': reason,
      'factos': _factos,
      'usadas': 3,
      'racao': 20,
    };

void main() {
  setUp(() => BoraLang.notifier.value = AppLang.pt);

  group('as 5 perguntas de teste dão os números certos', () {
    final f = FactosLoja.fromMap(_factos);

    test('0 · Como correu a semana?', () {
      expect(f.linhasPara(0), [
        'Semana de 24/11 a 30/11: 12 pedidos',
        'Vendas: 340,50 €',
        'Face à semana antes (8 pedidos): +50%',
      ]);
    });
    test('1 · Que prato devo pôr em promoção?', () {
      expect(f.linhasPara(1), ['Temaki salmão: 40 vistas e 2 pedidos (5% dos que viram pediram)']);
    });
    test('2 · Qual foi o prato mais vendido?', () {
      expect(f.linhasPara(2), ['Mais vendido: Gyoza (9 pedidos)']);
    });
    test('3 · A que horas vendo mais?', () {
      expect(f.linhasPara(3), ['Hora com mais pedidos: 20h (5 pedidos)']);
    });
    test('4 · Quanto vou receber esta semana?', () {
      expect(f.linhasPara(4), [
        'Acerto da semana passada: 120,25 € (o Bora paga à loja)',
        'Esta semana até agora: 4 pedidos, 98,00 €',
      ]);
    });
    test('são 5 perguntas rápidas', () {
      expect(perguntasRapidasAssistente, hasLength(5));
    });
  });

  group('modelo', () {
    test('sem dados: frases honestas, sem rebentar', () {
      final f = FactosLoja.fromMap(const {'semana_passada': {'pedidos': 0}});
      expect(f.linhasPara(1).single, contains('Ainda nenhum prato'));
      expect(f.linhasPara(2).single, contains('Ainda sem pratos'));
      expect(f.linhasPara(3).single, contains('Ainda sem pedidos'));
      expect(f.linhasPara(0), hasLength(2)); // sem comparação quando não há semana antes
    });
    test('a loja paga ao Bora mostra o valor positivo e o sentido', () {
      final f = FactosLoja.fromMap({
        'semana_passada': {'acerto_liquido': -15.5, 'acerto_sentido': 'partner_pays_bora'},
      });
      expect(f.linhasPara(4).first, 'Acerto da semana passada: 15,50 € (a loja paga ao Bora)');
    });
    test('motivos do servidor viram avisos em PT-PT', () {
      expect(RespostaAssistente.fromMap(const {'ok': false, 'reason': 'desligado'}).aviso,
          'O assistente está desligado de momento.');
      expect(RespostaAssistente.fromMap(const {'ok': false, 'reason': 'racao_esgotada', 'racao': 20}).aviso,
          'Chegaste ao limite de 20 perguntas por hoje. Volta amanhã.');
      final semIa = RespostaAssistente.fromMap(_respostaServidor(resposta: null, reason: 'ia_indisponivel'));
      expect(semIa.ok, isTrue);
      expect(semIa.resposta, isNull);
      expect(semIa.factos!.pedidos, 12);
      expect(RespostaAssistente.fromMap('lixo').ok, isFalse);
    });
  });

  group('serviço', () {
    test('manda a loja e a pergunta à Edge Function e lê a resposta', () async {
      Map<String, dynamic>? enviado;
      final s = AssistenteParceiroService(chamar: (c) async {
        enviado = c;
        return _respostaServidor();
      });
      final r = await s.perguntar('loja-a', '  Como correu a semana?  ');
      expect(enviado, {'restaurant_id': 'loja-a', 'pergunta': 'Como correu a semana?'});
      expect(r.resposta, 'Correu bem: 12 pedidos.');
      expect(r.factos!.vendas, 340.50);
      expect(r.usadas, 3);
    });
    test('pergunta vazia não chama o servidor; erro de rede vira aviso', () async {
      var chamadas = 0;
      final s = AssistenteParceiroService(chamar: (c) async {
        chamadas++;
        throw Exception('rede');
      });
      expect((await s.perguntar('loja-a', '   ')).aviso, 'Escreve uma pergunta.');
      expect(chamadas, 0);
      final r = await s.perguntar('loja-a', 'Olá?');
      expect(chamadas, 1);
      expect(r.ok, isFalse);
      expect(r.aviso, isNotNull);
    });
  });

  group('ecrã do parceiro', () {
    testWidgets('carregar na pergunta da promoção mostra a resposta e os números', (t) async {
      final s = AssistenteParceiroService(
          chamar: (c) async => _respostaServidor(resposta: 'Põe o Temaki salmão em promoção.'));
      await t.pumpWidget(MaterialApp(home: AssistenteParceiroScreen(restaurantId: 'loja-a', service: s)));
      await t.tap(find.byKey(const Key('assistente_pergunta_1')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('assistente_resposta_texto')), findsOneWidget);
      expect(find.text('Põe o Temaki salmão em promoção.'), findsOneWidget);
      expect(find.text('• Temaki salmão: 40 vistas e 2 pedidos (5% dos que viram pediram)'), findsOneWidget);
      expect(find.text('3 de 20 perguntas hoje'), findsOneWidget);
    });

    testWidgets('sem IA: aviso e os números da loja, nunca em branco', (t) async {
      final s = AssistenteParceiroService(
          chamar: (c) async => _respostaServidor(resposta: null, reason: 'ia_indisponivel'));
      await t.pumpWidget(MaterialApp(home: AssistenteParceiroScreen(restaurantId: 'loja-a', service: s)));
      await t.enterText(find.byKey(const Key('assistente_campo')), 'Como estou?');
      await t.tap(find.byKey(const Key('assistente_enviar')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('assistente_resposta_texto')), findsNothing);
      expect(find.byKey(const Key('assistente_aviso')), findsOneWidget);
      expect(find.text('• Semana de 24/11 a 30/11: 12 pedidos'), findsOneWidget);
    });

    testWidgets('o cartão de entrada só aparece com o interruptor ligado', (t) async {
      InterruptoresApp.instance.definirParaTeste({InterruptoresApp.assistenteParceiroIa: false});
      addTearDown(InterruptoresApp.instance.esquecer);
      await t.pumpWidget(const MaterialApp(home: Scaffold(body: AssistenteParceiroCartao(restaurantId: 'loja-a'))));
      await t.pump();
      expect(find.byKey(const Key('assistente_parceiro_cartao')), findsNothing);

      InterruptoresApp.instance.definirParaTeste({InterruptoresApp.assistenteParceiroIa: true});
      await t.pumpWidget(const MaterialApp(home: Scaffold(body: AssistenteParceiroCartao(key: ValueKey('ligado'), restaurantId: 'loja-b'))));
      await t.pump();
      expect(find.byKey(const Key('assistente_parceiro_cartao')), findsOneWidget);
    });
  });

  test('painel admin: CSV com cabeçalho e aspas escapadas', () {
    final csv = csvAssistenteParceiro([
      {'quando': '2026-12-06', 'loja': 'Sushi "Teste"', 'pergunta': 'Como correu?', 'resposta': 'Bem\nmuito', 'ok': true, 'custo_usd': 0.0004},
    ]);
    final linhas = csv.trim().split('\n');
    expect(linhas.first, 'quando;loja;pergunta;resposta;ok;motivo;modelo;custo_usd');
    expect(linhas[1], '"2026-12-06";"Sushi ""Teste""";"Como correu?";"Bem muito";"true";"";"";"0.0004"');
  });
}
