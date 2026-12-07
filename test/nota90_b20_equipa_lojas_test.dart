// nota-90 B20 (06/12/2026): equipa da loja e várias lojas — modelo, serviço,
// ecrã do parceiro, "trocar de loja" no topo e ecrã do painel admin.
import 'dart:io';

import 'package:bora_app/models/equipa_loja.dart';
import 'package:bora_app/screens/admin/admin_equipa_lojas_screen.dart';
import 'package:bora_app/screens/admin/admin_menu_registry.dart';
import 'package:bora_app/screens/partner/equipa/partner_equipa_screen.dart';
import 'package:bora_app/screens/partner_dashboard_screen.dart';
import 'package:bora_app/services/equipa_service.dart';
import 'package:bora_app/services/interruptores_app.dart';
import 'package:bora_app/widgets/partner/trocar_loja_topo.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// RPC de brincar: guarda as chamadas e responde do mapa.
class _RpcFalsa {
  final chamadas = <(String, Map<String, dynamic>)>[];
  final respostas = <String, dynamic>{};

  Future<dynamic> call(String f, Map<String, dynamic> p) async {
    chamadas.add((f, p));
    final r = respostas[f];
    if (r is Exception) throw r;
    return r;
  }
}

Widget _app(Widget filho) => MaterialApp(home: filho);

void main() {
  group('modelo', () {
    test('ehDonoDaLoja: loja sem dono gravado não faz ninguém dono', () {
      expect(ehDonoDaLoja(null, 'u1'), isFalse);
      expect(ehDonoDaLoja('u1', null), isFalse);
      expect(ehDonoDaLoja('u1', 'u2'), isFalse);
      expect(ehDonoDaLoja('u1', 'u1'), isTrue);
    });

    test('painel usa ehDonoDaLoja (sem tratar ownerId nulo como dono)', () {
      final src =
          File('lib/screens/partner_dashboard_screen.dart').readAsStringSync();
      expect(src, contains('ehDonoDaLoja(currentRestaurant.ownerId'));
      expect(src, isNot(contains('currentRestaurant.ownerId == null ||')));
    });

    test('LojaAcessivel: dono tem tudo; equipa só o que tem', () {
      final dono = LojaAcessivel.fromMap({
        'restaurant_id': 'loja-1',
        'loja_nome': 'Tasca',
        'papel': 'dono',
        'pode_pedidos': false,
      });
      expect(dono.dono, isTrue);
      expect(dono.permissoes, PermissoesEquipa.tudo);
      final eq = LojaAcessivel.fromMap({
        'restaurant_id': 'loja-2',
        'loja_nome': 'Outra',
        'papel': 'equipa',
        'pode_pedidos': true,
        'pode_menu': false,
        'pode_dinheiro': false,
      });
      expect(eq.dono, isFalse);
      expect(eq.permissoes.dinheiro, isFalse);
      expect(eq.permissoes.pedidos, isTrue);
    });

    test('MembroEquipa lê estado e permissões', () {
      final m = MembroEquipa.fromMap({
        'id': 'm1',
        'restaurant_id': 'loja-1',
        'email': 'f@x.pt',
        'estado': 'ativo',
        'pode_pedidos': true,
        'pode_menu': true,
        'pode_dinheiro': false,
        'criado_em': '2026-12-06T10:00:00Z',
      });
      expect(m.estado, EstadoMembroEquipa.ativo);
      expect(m.permissoes,
          const PermissoesEquipa(pedidos: true, menu: true, dinheiro: false));
      expect(estadoMembroDe('qualquer'), EstadoMembroEquipa.convidado);
    });

    test('email do convite', () {
      expect(emailConviteValido('  Ana@Exemplo.PT '), isTrue);
      expect(emailConviteValido('ana@'), isFalse);
      expect(emailConviteValido('sem arroba'), isFalse);
    });

    test('CSV escapa vírgulas e marca sim/não', () {
      final csv = csvEquipa([
        const MembroEquipa(
          id: 'm1',
          restaurantId: 'loja,1',
          email: 'a@b.pt',
          permissoes: PermissoesEquipa(dinheiro: true),
          estado: EstadoMembroEquipa.convidado,
        ),
      ]);
      final linhas = csv.split('\n');
      expect(linhas.first, 'loja,email,estado,pedidos,menu,dinheiro,criado_em');
      expect(linhas[1], '"loja,1",a@b.pt,convidado,sim,nao,sim,');
    });
  });

  group('serviço', () {
    test('convidar limpa o email e manda as três permissões', () async {
      final rpc = _RpcFalsa()..respostas['equipa_convidar'] = {'ok': true, 'id': 'x'};
      final s = EquipaService(rpc: rpc.call);
      final r = await s.convidar('loja-1', '  Ana@Exemplo.PT ',
          const PermissoesEquipa(pedidos: true, menu: false, dinheiro: false));
      expect(r.ok, isTrue);
      final (f, p) = rpc.chamadas.single;
      expect(f, 'equipa_convidar');
      expect(p, {
        'p_restaurant_id': 'loja-1',
        'p_email': 'ana@exemplo.pt',
        'p_pode_pedidos': true,
        'p_pode_menu': false,
        'p_pode_dinheiro': false,
      });
    });

    test('email inválido nem chega à base', () async {
      final rpc = _RpcFalsa();
      final r = await EquipaService(rpc: rpc.call)
          .convidar('loja-1', 'nada', const PermissoesEquipa());
      expect(r.motivo, 'email_invalido');
      expect(rpc.chamadas, isEmpty);
    });

    test('recusa da base passa o motivo; erro de rede não lança', () async {
      final rpc = _RpcFalsa()
        ..respostas['equipa_aceitar'] = {'ok': false, 'motivo': 'retirado'}
        ..respostas['equipa_retirar'] = Exception('sem rede')
        ..respostas['equipa_minhas_lojas'] = Exception('sem função');
      final s = EquipaService(rpc: rpc.call);
      expect((await s.aceitar('m1')).motivo, 'retirado');
      expect((await s.retirar('m1')).motivo, 'rede');
      expect(await s.minhasLojas(), isEmpty);
      expect(fraseMotivoEquipa('sem_permissao'),
          'Só o dono da loja pode fazer isto.');
    });
  });

  group('ecrã do parceiro (Equipa)', () {
    testWidgets('mostra convite para aceitar e a equipa; aceitar chama a RPC',
        (tester) async {
      final rpc = _RpcFalsa()
        ..respostas['equipa_meus_convites'] = [
          {
            'id': 'c1',
            'restaurant_id': 'loja-9',
            'loja_nome': 'Pastelaria Guarda',
            'pode_pedidos': true,
          }
        ]
        ..respostas['equipa_aceitar'] = {'ok': true};
      final s = EquipaService(
        rpc: rpc.call,
        lerEquipa: (_) async => [
          {
            'id': 'm1',
            'restaurant_id': 'loja-1',
            'email': 'funcionario@prova.local',
            'estado': 'ativo',
            'pode_pedidos': true,
          }
        ],
      );
      await tester.pumpWidget(_app(PartnerEquipaScreen(
        restaurantId: 'loja-1',
        restaurantName: 'Tasca',
        service: s,
      )));
      await tester.pumpAndSettle();
      expect(find.text('Pastelaria Guarda'), findsOneWidget);
      expect(find.text('funcionario@prova.local'), findsOneWidget);
      expect(find.text('Ativo · Pedidos'), findsOneWidget);
      expect(find.byKey(const Key('equipa_convidar')), findsOneWidget);

      await tester.tap(find.byKey(const Key('equipa_aceitar_c1')));
      await tester.pumpAndSettle();
      expect(rpc.chamadas.any((c) => c.$1 == 'equipa_aceitar' && c.$2['p_membro_id'] == 'c1'),
          isTrue);
    });

    testWidgets('convidar: folha com email e três interruptores', (tester) async {
      final rpc = _RpcFalsa()..respostas['equipa_convidar'] = {'ok': true};
      final s = EquipaService(rpc: rpc.call, lerEquipa: (_) async => const []);
      await tester.pumpWidget(_app(PartnerEquipaScreen(
        restaurantId: 'loja-1',
        restaurantName: 'Tasca',
        service: s,
      )));
      await tester.pumpAndSettle();
      expect(find.text('Ainda não tens ninguém na equipa.'), findsOneWidget);
      await tester.tap(find.byKey(const Key('equipa_convidar')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('equipa_email')), 'gerente@prova.local');
      await tester.tap(find.byKey(const Key('equipa_perm_dinheiro')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('equipa_enviar_convite')));
      await tester.pumpAndSettle();
      final c = rpc.chamadas.firstWhere((c) => c.$1 == 'equipa_convidar');
      expect(c.$2['p_email'], 'gerente@prova.local');
      expect(c.$2['p_pode_dinheiro'], isTrue);
      expect(c.$2['p_pode_menu'], isFalse);
    });

    testWidgets('quem não é dono não vê o botão de convidar', (tester) async {
      final rpc = _RpcFalsa()..respostas['equipa_meus_convites'] = const [];
      await tester.pumpWidget(_app(PartnerEquipaScreen(
        restaurantId: 'loja-1',
        restaurantName: 'Tasca',
        dono: false,
        service: EquipaService(rpc: rpc.call),
      )));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('equipa_convidar')), findsNothing);
    });
  });

  group('trocar de loja no topo', () {
    final lojas = [
      {'restaurant_id': 'loja-1', 'loja_nome': 'Tasca', 'papel': 'dono'},
      {'restaurant_id': 'loja-3', 'loja_nome': 'Tasca II', 'papel': 'dono'},
    ];

    testWidgets('desligado: não aparece', (tester) async {
      final rpc = _RpcFalsa()..respostas['equipa_minhas_lojas'] = lojas;
      await tester.pumpWidget(_app(Scaffold(
        body: TrocarLojaTopo(
          restaurantIdAtual: 'loja-1',
          service: EquipaService(rpc: rpc.call),
          ligado: () async => false,
        ),
      )));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('trocar_loja_topo')), findsNothing);
      expect(rpc.chamadas, isEmpty);
    });

    testWidgets('ligado com 2 lojas: escolhe a outra', (tester) async {
      final rpc = _RpcFalsa()..respostas['equipa_minhas_lojas'] = lojas;
      LojaAcessivel? escolhida;
      await tester.pumpWidget(_app(Scaffold(
        body: TrocarLojaTopo(
          restaurantIdAtual: 'loja-1',
          service: EquipaService(rpc: rpc.call),
          ligado: () async => true,
          aoEscolher: (l) async => escolhida = l,
        ),
      )));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('trocar_loja_topo')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('trocar_loja_loja-3')));
      await tester.pumpAndSettle();
      expect(escolhida?.restaurantId, 'loja-3');
    });

    testWidgets('ligado com 1 loja: não aparece', (tester) async {
      final rpc = _RpcFalsa()..respostas['equipa_minhas_lojas'] = [lojas.first];
      await tester.pumpWidget(_app(Scaffold(
        body: TrocarLojaTopo(
          restaurantIdAtual: 'loja-1',
          service: EquipaService(rpc: rpc.call),
          ligado: () async => true,
        ),
      )));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('trocar_loja_topo')), findsNothing);
    });
  });

  group('separador Loja', () {
    List<String> chaves({required bool equipa}) => ligacoesDaLojaParceiro(
          reservasPro: false,
          agendaMarcacoes: false,
          aoAbrirHorarios: () {},
          aoAbrirReservasPro: () {},
          aoAbrirAgenda: () {},
          aoAbrirConta: () {},
          aoMudarModo: () {},
          equipa: equipa,
          aoAbrirEquipa: () {},
        ).map((l) => l.chave).toList();

    test('linha "Equipa" só com o interruptor ligado', () {
      expect(chaves(equipa: false), isNot(contains('equipa')));
      expect(chaves(equipa: true), contains('equipa'));
    });
  });

  group('interruptor e paridade', () {
    setUp(() => InterruptoresApp.instance.esquecer());

    test('nasce DESLIGADO na app', () {
      expect(InterruptoresApp.equipaLojas, 'feature_equipa_lojas');
      expect(InterruptoresApp.instance.ligadoAgora(InterruptoresApp.equipaLojas),
          isFalse);
    });

    test('nasce DESLIGADO na PROPOSTA, com RLS e fechada a anon', () {
      final sql = File(
              'supabase/migrations/PROPOSTA_20261206_nota90_b20_equipa_lojas.sql')
          .readAsStringSync();
      expect(sql, contains("('feature_equipa_lojas', 'false'::jsonb"));
      expect(sql,
          contains('alter table public.restaurant_members enable row level security'));
      expect(sql, contains('r.user_ = auth.uid() or r.user_id = auth.uid()'));
      for (final f in [
        'equipa_convidar',
        'equipa_aceitar',
        'equipa_retirar',
        'equipa_atualizar',
        'equipa_minhas_lojas',
        'equipa_meus_convites',
        'equipa_resumo_dinheiro',
      ]) {
        expect(RegExp('revoke all on function public\\.$f\\(.*from public, anon;')
                .hasMatch(sql),
            isTrue,
            reason: f);
      }
    });

    test('entrada no menu do painel admin', () {
      final itens = adminMenuAllItems();
      final item = itens.firstWhere((i) => i.id == 'parceiros_equipa_lojas');
      expect(item.title, 'Equipa e várias lojas');
      expect(item.builder(), isA<AdminEquipaLojasScreen>());
    });
  });

  group('painel admin (PT-BR)', () {
    testWidgets('ver, ligar, configurar, retirar e exportar', (tester) async {
      final gravados = <String, Object>{};
      final retirados = <String>[];
      await tester.pumpWidget(_app(AdminEquipaLojasScreen(
        ler: () async => const DadosEquipaAdmin(
          ligado: false,
          maximo: 10,
          membros: [
            MembroEquipa(
              id: 'm1',
              restaurantId: 'loja-1',
              email: 'funcionario@prova.local',
              permissoes: PermissoesEquipa(),
              estado: EstadoMembroEquipa.ativo,
            ),
            MembroEquipa(
              id: 'm2',
              restaurantId: 'loja-1',
              email: 'velho@prova.local',
              permissoes: PermissoesEquipa(),
              estado: EstadoMembroEquipa.retirado,
            ),
          ],
        ),
        gravar: (k, v) async => gravados[k] = v,
        retirar: (id) async {
          retirados.add(id);
          return true;
        },
      )));
      await tester.pumpAndSettle();
      expect(find.text('funcionario@prova.local'), findsOneWidget);
      expect(find.text('velho@prova.local'), findsNothing); // filtro "Ativos"

      await tester.tap(find.byKey(const Key('admin_equipa_interruptor')));
      await tester.pumpAndSettle();
      expect(gravados['feature_equipa_lojas'], isTrue);

      await tester.enterText(find.byKey(const Key('admin_equipa_maximo')), '5');
      await tester.tap(find.text('Gravar'));
      await tester.pumpAndSettle();
      expect(gravados['equipa_max_membros'], 5);

      await tester.tap(find.byKey(const Key('admin_equipa_retirar_m1')));
      await tester.pumpAndSettle();
      expect(retirados, ['m1']);

      expect(find.byKey(const Key('admin_equipa_exportar')), findsOneWidget);
    });
  });
}
