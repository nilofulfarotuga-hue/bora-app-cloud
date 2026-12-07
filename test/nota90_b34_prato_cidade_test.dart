// nota-90 B34 (06/12/2026) — "Qualquer prato da Guarda".
// Sem rede: o servidor do painel é trocado por uma porta de mentira.
import 'dart:io';

import 'package:bora_app/screens/admin/admin_prato_cidade_screen.dart';
import 'package:bora_app/screens/client/assistant/assistant_acoes.dart';
import 'package:bora_app/services/assistant_service.dart';
import 'package:bora_app/services/interruptores_app.dart';
import 'package:bora_app/utils/prato_cidade.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _ApiFalsa implements PratoCidadeApi {
  bool ligado = false;
  final List<String> chamadas = [];
  List<Map<String, dynamic>> refs = [
    {'id': 'r1', 'prato': 'cozido à portuguesa', 'preco_cents': 1450, 'restaurante': 'Tasca do Teste', 'ativo': true},
  ];
  List<Map<String, dynamic>> pesq = [
    {
      'id': 'p1',
      'prato': 'cozido à portuguesa',
      'resultados': [
        {'nome': 'Tasca do Teste', 'preco_cents': 1450},
        {'nome': 'Casa Dois', 'preco_cents': 1300},
      ],
      'preco_aprox_cents': 1450,
      'fonte_preco': 'referencia_loja',
      // 13:00 UTC em dezembro = 13:00 em Lisboa.
      'criado_em': '2026-12-06T13:00:00Z',
    },
  ];

  @override
  Future<PratoCidadeDefinicoes> definicoes() async => PratoCidadeDefinicoes.deLinhas({
        kPratoCidadeChave: ligado,
        kPratoCidadeMax: 3,
        kPratoCidadeNiveis: {'2': 1250},
      });

  @override
  Future<void> gravarDefinicao(String chave, Object valor) async {
    chamadas.add('def:$chave=$valor');
    if (chave == kPratoCidadeChave) ligado = valor == true;
  }

  @override
  Future<List<PratoReferencia>> referencias() async => refs.map(PratoReferencia.fromMap).toList();

  @override
  Future<void> gravarReferencia({
    String? id,
    required String prato,
    required int precoCents,
    String? restaurante,
    required bool ativo,
  }) async {
    chamadas.add('ref:${id ?? 'nova'}:$prato:$precoCents:${restaurante ?? '-'}:$ativo');
  }

  @override
  Future<List<PratoPesquisa>> pesquisas() async => pesq.map(PratoPesquisa.fromMap).toList();
}

/// Tela alta: a lista do painel cabe toda sem rolar.
void _telaAlta(WidgetTester t) {
  t.view.physicalSize = const Size(1200, 3000);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
}

void main() {
  // O mesmo texto que o servidor escreve (prato_cidade.ts, destinoPratoCidade).
  const destinoDoServidor = 'cozido à portuguesa|O Cozido|Rua A 3, Guarda|40.537300|-7.265700|1450';

  group('destino da ação pedir_prato_cidade', () {
    test('lê o que o servidor manda', () {
      final d = lerDestinoPratoCidade(destinoDoServidor)!;
      expect(d.prato, 'cozido à portuguesa');
      expect(d.restaurante, 'O Cozido');
      expect(d.local, 'O Cozido, Rua A 3, Guarda');
      expect(d.lat, closeTo(40.5373, 1e-9));
      expect(d.lng, closeTo(-7.2657, 1e-9));
      expect(d.cents, 1450);
    });

    test('lixo não abre nada; sem coordenadas fica sem coordenadas', () {
      expect(lerDestinoPratoCidade(null), isNull);
      expect(lerDestinoPratoCidade('cozido|O Cozido'), isNull);
      expect(lerDestinoPratoCidade('|O Cozido|m|||100'), isNull);
      final s = lerDestinoPratoCidade('x|Loja||40.5||0')!;
      expect(s.lat, isNull);
      expect(s.lng, isNull);
      expect(s.cents, 0);
      expect(s.local, 'Loja');
    });

    test('o Favor sai preenchido: compra ao balcão, estimativa e coordenadas', () {
      final p = prefillPratoCidade(lerDestinoPratoCidade(destinoDoServidor)!);
      // Revisão b34 (07/12/2026): igual ao texto do servidor (prato_cidade.ts)
      // e sem prometer uma confirmação que o tecto do Favor nem sempre faz.
      expect(
          p.description,
          'Buscar cozido à portuguesa em O Cozido. Pagar ao balcão; se o '
          'preço passar do combinado, pedir-me aprovação.');
      expect(p.description, contains('Pagar ao balcão'));
      expect(p.description, isNot(contains('confirmar o preço real')));
      expect(p.location, 'O Cozido, Rua A 3, Guarda');
      expect(p.hasPurchase, isTrue);
      expect(p.estimatedCents, 1450);
      expect(p.locationLat, closeTo(40.5373, 1e-9));
      expect(p.locationLng, closeTo(-7.2657, 1e-9));
    });
  });

  group('interruptor', () {
    test('nasce desligado na app (sem resposta do servidor)', () {
      InterruptoresApp.instance.esquecer();
      expect(InterruptoresApp.instance.ligadoAgora(InterruptoresApp.pratoDaCidade), isFalse);
      expect(InterruptoresApp.pratoDaCidade, 'feature_prato_da_cidade');
    });

    test('a app só diz ao Amigo que sabe abrir o pedido com o interruptor ligado', () {
      final desligado = montarCorpoAssistente(conversationId: null, platform: 'android');
      expect(desligado['acoes_suportadas'], ['pedir_farmacia']);
      final ligado = montarCorpoAssistente(conversationId: null, platform: 'android', pratoDaCidade: true);
      expect(ligado['acoes_suportadas'], ['pedir_farmacia', kAcaoPedirPratoCidade]);
    });
  });

  group('painel admin (PT-BR)', () {
    testWidgets('mostra desligado, liga, lista referências e pesquisas e exporta', (t) async {
      _telaAlta(t);
      final api = _ApiFalsa();
      String? csv;
      await t.pumpWidget(MaterialApp(
        home: AdminPratoCidadeScreen(api: api, exportar: (c) async => csv = c),
      ));
      await t.pumpAndSettle();
      expect(find.text('Qualquer prato da Guarda'), findsOneWidget);
      expect(find.text('Desligado'), findsOneWidget);
      expect(find.textContaining('2 = 12,50 €'), findsOneWidget);
      expect(find.text('Ligação automática ao restaurante: fora'), findsOneWidget);
      // Revisão b34: o painel explica que a aprovação só vem acima do teto.
      expect(find.textContaining('o preço real passar do combinado (teto da compra)'), findsOneWidget);
      expect(find.textContaining('Dentro do teto paga sem pedir'), findsOneWidget);
      expect(find.textContaining('14,50 € · Tasca do Teste · ativo'), findsOneWidget);
      expect(find.textContaining('06/12 13:00 · Tasca do Teste / Casa Dois · ~14,50 € (referência do restaurante)'),
          findsOneWidget);

      await t.tap(find.byKey(const Key('prato-cidade-ligado')));
      await t.pumpAndSettle();
      expect(api.chamadas, contains('def:feature_prato_da_cidade=true'));
      expect(find.text('Ligado'), findsOneWidget);

      await t.tap(find.byKey(const Key('prato-cidade-exportar')));
      await t.pumpAndSettle();
      expect(csv, startsWith('Quando (Lisboa);Prato;Restaurantes encontrados;Preço aproximado;De onde veio o preço'));
      expect(csv, contains('cozido à portuguesa;Tasca do Teste / Casa Dois;14,50 €;referência do restaurante'));
    });

    testWidgets('adiciona um preço de referência e recusa preço fora dos limites', (t) async {
      _telaAlta(t);
      final api = _ApiFalsa();
      await t.pumpWidget(MaterialApp(home: AdminPratoCidadeScreen(api: api)));
      await t.pumpAndSettle();

      await t.tap(find.byKey(const Key('prato-ref-novo')));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const Key('prato-ref-prato')), 'francesinha');
      await t.enterText(find.byKey(const Key('prato-ref-preco')), '0,10');
      await t.tap(find.byKey(const Key('prato-ref-salvar')));
      await t.pumpAndSettle();
      expect(api.chamadas.where((c) => c.startsWith('ref:')), isEmpty);
      expect(find.textContaining('entre 0,50 € e 200,00 €'), findsOneWidget);

      await t.tap(find.byKey(const Key('prato-ref-novo')));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const Key('prato-ref-prato')), 'francesinha');
      await t.enterText(find.byKey(const Key('prato-ref-preco')), '11,5');
      await t.tap(find.byKey(const Key('prato-ref-salvar')));
      await t.pumpAndSettle();
      expect(api.chamadas, contains('ref:nova:francesinha:1150:-:true'));
    });

    test('preço em texto → cêntimos, só entre 0,50 € e 200 €', () {
      expect(centsDeTexto('14,50'), 1450);
      expect(centsDeTexto('14.5 €'), 1450);
      expect(centsDeTexto('0,10'), isNull);
      expect(centsDeTexto('abc'), isNull);
      expect(centsDeTexto('250'), isNull);
    });
  });

  group('PROPOSTA do B34 (sem confirmação humana no Supabase)', () {
    final f = File('supabase/migrations/PROPOSTA_20261206_nota90_b34_prato_da_cidade.sql');
    final codigo = [
      for (final l in f.readAsLinesSync())
        if (l.trim().isNotEmpty && !l.trim().startsWith('--')) l.trim().toLowerCase(),
    ];

    test('nenhum DROP, nenhum ALTER FUNCTION', () {
      expect(codigo.where((l) => l.startsWith('drop') || l.contains('drop constraint')), isEmpty);
      expect(codigo.where((l) => l.startsWith('alter function')), isEmpty);
    });

    test('REVOKE só sobre as duas tabelas novas', () {
      final revokes = codigo.where((l) => l.startsWith('revoke')).toList();
      expect(revokes, hasLength(2));
      for (final r in revokes) {
        expect(r, anyOf(contains('public.prato_cidade_referencias '), contains('public.prato_cidade_pesquisas ')));
      }
      final tudo = codigo.join('\n');
      expect(tudo, contains('create table if not exists public.prato_cidade_referencias'));
      expect(tudo, contains('create table if not exists public.prato_cidade_pesquisas'));
    });

    test('o interruptor nasce false e nada que já exista muda', () {
      final tudo = codigo.join('\n');
      expect(tudo, contains("('feature_prato_da_cidade', 'false'::jsonb"));
      expect(tudo, contains('on conflict (key) do nothing'));
      expect(tudo, isNot(contains('update public.platform_settings')));
      // não toca em tabelas de dinheiro nem de pedidos
      for (final t in ['orders', 'wallets', 'ledger_entries', 'bora_tokens', 'drivers', 'payouts']) {
        expect(tudo, isNot(contains('public.$t ')), reason: t);
      }
    });
  });

  test('a equipa da cidade não aparece em nenhum ficheiro do bloco (regra de 05/12)', () {
    // Em pedaços, para este ficheiro não se apanhar a si próprio.
    const proibidas = ['guarda ' 'fc', 'guarda' 'fc', 'fute' 'bol', 'só o bora ' 'tem'];
    final ficheiros = [
      'lib/screens/admin/admin_prato_cidade_screen.dart',
      'lib/utils/prato_cidade.dart',
      'supabase/functions/client-assistant/prato_cidade.ts',
      'supabase/functions/client-assistant/prato_cidade_test.ts',
      'supabase/functions/places-proxy/index.ts',
      'supabase/migrations/PROPOSTA_20261206_nota90_b34_prato_da_cidade.sql',
      'tool/l10n/traducoes/pt-en-53-nota-90-b34.json',
    ];
    final achados = <String>[];
    for (final c in ficheiros) {
      final linhas = File(c).readAsLinesSync();
      for (var i = 0; i < linhas.length; i++) {
        if (proibidas.any(linhas[i].toLowerCase().contains)) achados.add('$c:${i + 1}');
      }
    }
    expect(achados, isEmpty);
  });
}
