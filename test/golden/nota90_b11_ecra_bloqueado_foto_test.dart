import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:bora_app/config/app_colors.dart';
import 'package:bora_app/l10n/bora_lang.dart';
import 'package:bora_app/models/order_model.dart';
import 'package:bora_app/services/pedido_ecra_bloqueado.dart';

import 'fabrica_de_fotos.dart';

/// nota-90 B11 · captura do ASPETO do aviso do pedido no ecrã bloqueado.
///
/// O aviso real é desenhado pelo Android (não é um widget Flutter), por isso
/// esta foto é uma IMITAÇÃO do ecrã bloqueado do Android, cheia com o que a app
/// manda de verdade: o título, o texto e a barra saem de
/// `decidirAvisoDoPedido`, a mesma função que alimenta o
/// `AndroidNotificationDetails` (showProgress, progress = passo,
/// maxProgress = passos, cor verde #16A34A). Serve para ver de relance o que o
/// cliente lê em cada passo; a prova do comportamento está em
/// test/nota90_b11_pedido_ecra_bloqueado_test.dart.
final _agora = DateTime.utc(2026, 12, 5, 12); // 12:00 em Lisboa (inverno)

class _EcraBloqueadoAndroid extends StatelessWidget {
  const _EcraBloqueadoAndroid({required this.avisos});
  final List<AvisoPedidoVivo> avisos;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF1F2933),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(height: 48),
              const Text('12:00',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 72,
                      fontWeight: FontWeight.w300,
                      color: Colors.white)),
              const Text('sábado, 5 de dezembro',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                      fontFamily: 'Inter', fontSize: 16, color: Colors.white70)),
              const SizedBox(height: 40),
              for (final a in avisos) ...[
                _AvisoAndroid(aviso: a),
                const SizedBox(height: 8),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _AvisoAndroid extends StatelessWidget {
  const _AvisoAndroid({required this.aviso});
  final AvisoPedidoVivo aviso;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(children: [
            CircleAvatar(
                radius: 9,
                backgroundColor: AppColors.primary,
                child: Icon(Icons.delivery_dining,
                    size: 12, color: Colors.white)),
            SizedBox(width: 8),
            Text('Bora · Pedido em curso',
                style: TextStyle(
                    fontFamily: 'Inter', fontSize: 12, color: Colors.black54)),
          ]),
          const SizedBox(height: 8),
          Text(aviso.titulo,
              style: const TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: Colors.black87)),
          const SizedBox(height: 2),
          Text(aviso.texto,
              style: const TextStyle(
                  fontFamily: 'Inter', fontSize: 14, color: Colors.black87)),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: aviso.passo / aviso.passos,
              minHeight: 4,
              color: AppColors.primary,
              backgroundColor: const Color(0xFFE5E7EB),
            ),
          ),
        ],
      ),
    );
  }
}

void main() {
  setUpAll(() async {
    await carregaFonteInter();
    await carregaFontesSdk();
  });
  tearDown(() => BoraLang.notifier.value = AppLang.pt);

  AvisoPedidoVivo aviso(OrderStatus e,
          {int? minutos, bool levantar = false}) =>
      decidirAvisoDoPedido(
        estado: e,
        agora: _agora,
        horaPrevista:
            minutos == null ? null : _agora.add(Duration(minutes: minutos)),
        levantar: levantar,
      )!;

  testWidgets('B11 · o aviso no ecrã bloqueado ao longo do pedido (PT-PT)',
      (tester) async {
    BoraLang.notifier.value = AppLang.pt;
    final avisos = [
      aviso(OrderStatus.preparing, minutos: 35),
      aviso(OrderStatus.onTheWay, minutos: 8),
      aviso(OrderStatus.readyForPickup, levantar: true),
    ];
    // O que a foto mostra é o que a app manda ao Android.
    expect(avisos[0].titulo, 'A loja está a preparar');
    expect(avisos[0].texto, 'Chegada prevista: 12:35');
    expect((avisos[0].passo, avisos[0].passos), (2, 7));
    expect(avisos[1].titulo, 'O estafeta vai a caminho');
    expect(avisos[1].texto, 'Chegada prevista: 12:08');
    expect((avisos[1].passo, avisos[1].passos), (6, 7));
    expect(avisos[2].texto, 'Toca para veres o código de levantamento');
    expect(avisos[2].passos, 4);

    await fotografaTela(
      tester,
      nome: 'nota90_b11_ecra_bloqueado_pt',
      tamanho: ('telemovel', const Size(390, 844)),
      tela: _EcraBloqueadoAndroid(avisos: avisos),
    );
    expect(find.text('Chegada prevista: 12:08'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsNWidgets(3));
  });

  testWidgets('B11 · o mesmo aviso em inglês', (tester) async {
    BoraLang.notifier.value = AppLang.en;
    final a = aviso(OrderStatus.onTheWay, minutos: 8);
    expect(a.texto, 'Expected arrival: 12:08');
    await fotografaTela(
      tester,
      nome: 'nota90_b11_ecra_bloqueado_en',
      tamanho: ('telemovel', const Size(390, 844)),
      tela: _EcraBloqueadoAndroid(avisos: [a]),
    );
  });
}
