// Missão pedido-agendado-pronto-2026-12-03: foto da faixa do pedido agendado no
// cartão da loja (PT e EN) e da linha do painel admin, pela fábrica de fotos do
// CI. As fotos ficam em test/golden/_fotos/pedido_agendado_pronto_*.png.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:bora_app/l10n/bora_lang.dart';
import 'package:bora_app/l10n/tr.dart';
import 'package:bora_app/services/pedido_agendado_pronto_service.dart';
import 'package:bora_app/widgets/horas_pedido_agendado.dart';

import 'fabrica_de_fotos.dart';

final _entrega = DateTime.utc(2026, 12, 3, 20, 0);

// A mesma faixa rosa do cartão do pedido (partner_dashboard_screen.dart).
Widget _faixaLoja() => Scaffold(
      body: Padding(
        padding: const EdgeInsets.all(12),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: const Color(0xFFFDF2F8),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: const Color(0xFFFBCFE8)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('📅 Encomenda para {0}/{1}{2}'.trArgs(['03', '12', ' · aceite (20 min)']),
                  style: const TextStyle(
                      fontWeight: FontWeight.w600, fontSize: 12, color: Color(0xFF9D174D))),
              const SizedBox(height: 2),
              HorasPedidoAgendado(
                orderId: 'foto',
                entrega: _entrega,
                distanciaKm: 2.749,
                style: const TextStyle(
                    fontWeight: FontWeight.w800, fontSize: 14, color: Color(0xFF9D174D)),
              ),
            ],
          ),
        ),
      ),
    );

Widget _linhaPainel() => Scaffold(
      body: Padding(
        padding: const EdgeInsets.all(12),
        child: HorasPedidoAgendado(
          orderId: 'foto-admin',
          entrega: _entrega,
          distanciaKm: 2.749,
          painelAdmin: true,
          style: const TextStyle(
              color: Color(0xFF16A34A), fontSize: 13, fontWeight: FontWeight.w700),
        ),
      ),
    );

void main() {
  setUpAll(() async {
    await carregaFonteInter();
    await carregaFontesSdk();
  });
  setUp(() => PedidoAgendadoProntoService.rpcParaTestes = (_) async => null);
  tearDown(() {
    BoraLang.notifier.value = AppLang.pt;
    PedidoAgendadoProntoService.rpcParaTestes = null;
    PedidoAgendadoProntoService.limparCache();
  });

  const tel = ('telemovel', Size(390, 200));

  testWidgets('cartão da loja em português', (tester) async {
    await fotografaTela(tester, nome: 'pedido_agendado_pronto_loja_pt', tamanho: tel, tela: _faixaLoja());
    expect(find.text('Entrega ao cliente às 20:00 ·'), findsOneWidget);
    expect(find.text('Ter PRONTO às 19:45'), findsOneWidget);
  });

  testWidgets('cartão da loja em inglês', (tester) async {
    BoraLang.notifier.value = AppLang.en;
    await fotografaTela(tester, nome: 'pedido_agendado_pronto_loja_en', tamanho: tel, tela: _faixaLoja());
    expect(find.text('Delivery to customer at 20:00 ·'), findsOneWidget);
    expect(find.text('Have it READY by 19:45'), findsOneWidget);
  });

  testWidgets('painel admin', (tester) async {
    await fotografaTela(tester, nome: 'pedido_agendado_pronto_admin', tamanho: tel, tela: _linhaPainel());
    expect(
        find.text('Entrega ao cliente às 20:00 · Ter PRONTO às 19:45 '
            '(entregador chamado às 19:30, hora de Lisboa)'),
        findsOneWidget);
  });
}
