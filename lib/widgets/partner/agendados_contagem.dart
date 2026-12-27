// Missão pedido-agendado-pronto-2026-12-03, adendo do Danilo (03/12 21:16):
// no painel da loja os pedidos agendados já aceites ficam numa secção
// "Agendados", ordenada pela hora de ter PRONTO, com a contagem
// "Faltam X min para ter PRONTO" (como Uber Eats / Glovo).
import 'dart:async';

import 'package:flutter/material.dart';

import '../../l10n/tr.dart';
import '../../models/order_model.dart';
import '../../services/pedido_agendado_pronto_service.dart';
import '../../utils/hora_lisboa.dart';
import '../../utils/pedido_agendado_pronto.dart';

/// Hora de PRONTO pela conta local (a mesma do servidor).
DateTime? prontoLocalDoPedido(OrderModel o) => horaProntoAgendado(
      scheduledFor: o.scheduledFor,
      distanciaKm: o.distanceKm > 0 ? o.distanceKm : null,
      readyAtPromised: o.readyAtPromised,
    );

/// Pedido agendado GUARDADO (27/12/2026, pedido do Danilo): ainda por aceitar e
/// longe da hora. Vê-se na secção "Agendados" mas não toca; toca 1 hora antes.
/// Só restaurantes parceiros com entrega do Bora — quem chama passa
/// [lojaComFluxoProprio] nas lojas que não são de comida, com entrega própria
/// ou semanal, que continuam a tocar logo.
bool agendadoGuardado(OrderModel o, DateTime agora,
        {bool lojaComFluxoProprio = false}) =>
    !lojaComFluxoProprio &&
    o.status == OrderStatus.created &&
    o.scheduledFor != null &&
    !o.isTakeaway &&
    o.isPartnerStore &&
    o.serviceType == OrderServiceType.restaurant &&
    agora.isBefore(tocaNaLojaEm(o.scheduledFor!));

/// "Pedido guardado. Avisamos com toque às 12:00 de 28/12." (hora de Lisboa).
String textoPedidoGuardado(OrderModel o) {
  String dd(int n) => n.toString().padLeft(2, '0');
  final h = horaLisboa(tocaNaLojaEm(o.scheduledFor!));
  return 'Pedido guardado. Avisamos com toque às {0} de {1}.'.trArgs([
    '${dd(h.hour)}:${dd(h.minute)}',
    '${dd(h.day)}/${dd(h.month)}',
  ]);
}

/// Vai para a secção "Agendados": pedido com hora marcada, com entrega (não
/// é levantamento), já aceite pela loja e ainda não levantado pelo estafeta.
/// Os que já tocam à espera do "aceitar" ficam em cima, com os pedidos novos;
/// os guardados ([agendadoGuardado]) entram aqui.
bool vaiParaAgendados(OrderModel o) =>
    o.scheduledFor != null &&
    !o.isTakeaway &&
    (o.status == OrderStatus.preparing ||
        o.status == OrderStatus.callingDriver ||
        o.status == OrderStatus.driverAccepted);

/// Separa os pedidos ativos: (agora, agendados), os agendados pela hora de
/// PRONTO (o mais cedo primeiro). Lojas que não são de comida (festas,
/// farmácias, lojas) ficam como estavam.
({List<OrderModel> agora, List<OrderModel> agendados}) separarAgendados(
    List<OrderModel> pedidos,
    {bool lojaNaoComida = false,
    bool Function(OrderModel)? guardado}) {
  if (lojaNaoComida) return (agora: pedidos, agendados: const <OrderModel>[]);
  final agora = <OrderModel>[];
  final agendados = <OrderModel>[];
  for (final o in pedidos) {
    (vaiParaAgendados(o) || (guardado?.call(o) ?? false) ? agendados : agora)
        .add(o);
  }
  agendados.sort((a, b) =>
      (prontoLocalDoPedido(a) ?? a.scheduledFor!)
          .compareTo(prontoLocalDoPedido(b) ?? b.scheduledFor!));
  return (agora: agora, agendados: agendados);
}

/// "Faltam 25 min para ter PRONTO" · "Faltam 2 h 05 min para ter PRONTO" ·
/// "Já devia estar PRONTO (19:45)". PT-PT com `.trArgs` (inglês no painel EN).
String textoFaltaPronto(DateTime pronto, DateTime agora) {
  final seg = pronto.difference(agora).inSeconds;
  if (seg <= 0) {
    final h = horaLisboa(pronto);
    return 'Já devia estar PRONTO ({0})'.trArgs([
      '${h.hour.toString().padLeft(2, '0')}:${h.minute.toString().padLeft(2, '0')}'
    ]);
  }
  final min = (seg + 59) ~/ 60; // 30 s em falta ainda conta como 1 min
  if (min < 60) return 'Faltam {0} min para ter PRONTO'.trArgs([min]);
  return 'Faltam {0} h {1} min para ter PRONTO'
      .trArgs([min ~/ 60, (min % 60).toString().padLeft(2, '0')]);
}

/// Cabeçalho da secção "Agendados (n)".
class CabecalhoAgendados extends StatelessWidget {
  const CabecalhoAgendados({super.key, required this.quantos});
  final int quantos;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 10),
      child: Row(
        children: [
          const Icon(Icons.event_note, color: Color(0xFF9D174D), size: 20),
          const SizedBox(width: 8),
          Text(
            'Agendados ({0})'.trArgs([quantos]),
            key: const Key('secao_agendados'),
            style: const TextStyle(
                fontWeight: FontWeight.w800,
                fontSize: 16,
                color: Color(0xFF9D174D)),
          ),
        ],
      ),
    );
  }
}

/// Faixa do pedido guardado, por cima do cartão.
class AvisoPedidoGuardado extends StatelessWidget {
  const AvisoPedidoGuardado({super.key, required this.pedido});
  final OrderModel pedido;

  @override
  Widget build(BuildContext context) {
    const cor = Color(0xFF9D174D);
    return Container(
      key: Key('guardado_${pedido.id}'),
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: cor.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: cor.withValues(alpha: 0.35)),
      ),
      child: Row(
        children: [
          const Icon(Icons.notifications_paused_outlined, color: cor, size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              textoPedidoGuardado(pedido),
              style: const TextStyle(
                  color: cor, fontWeight: FontWeight.w800, fontSize: 14),
            ),
          ),
        ],
      ),
    );
  }
}

/// Faixa com a contagem para a hora de PRONTO; atualiza a cada 20 s.
class ContagemProntoAgendado extends StatefulWidget {
  const ContagemProntoAgendado({super.key, required this.pedido, this.agora});
  final OrderModel pedido;

  /// Os testes fixam a hora.
  final DateTime Function()? agora;

  @override
  State<ContagemProntoAgendado> createState() => _ContagemProntoAgendadoState();
}

class _ContagemProntoAgendadoState extends State<ContagemProntoAgendado> {
  Timer? _timer;
  DateTime? _doServidor;

  @override
  void initState() {
    super.initState();
    _perguntar();
    _timer = Timer.periodic(const Duration(seconds: 20), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void didUpdateWidget(covariant ContagemProntoAgendado old) {
    super.didUpdateWidget(old);
    if (old.pedido.id != widget.pedido.id ||
        old.pedido.scheduledFor != widget.pedido.scheduledFor ||
        old.pedido.readyAtPromised != widget.pedido.readyAtPromised) {
      _doServidor = null;
      _perguntar();
    }
  }

  // A mesma chave do HorasPedidoAgendado: uma só pergunta por pedido.
  Future<void> _perguntar() async {
    final o = widget.pedido;
    final chave = '${o.scheduledFor?.toUtc().toIso8601String() ?? ''}|'
        '${o.readyAtPromised?.toUtc().toIso8601String() ?? ''}';
    final h = await PedidoAgendadoProntoService.doServidor(o.id, chave: chave);
    if (!mounted || h == null) return;
    setState(() => _doServidor = h);
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pronto = _doServidor ?? prontoLocalDoPedido(widget.pedido);
    if (pronto == null) return const SizedBox.shrink();
    final agora = (widget.agora ?? DateTime.now)();
    final atrasado = !pronto.isAfter(agora);
    final cor = atrasado ? const Color(0xFFDC2626) : const Color(0xFF16A34A);
    return Container(
      key: Key('contagem_agendado_${widget.pedido.id}'),
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: cor.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: cor.withValues(alpha: 0.35)),
      ),
      child: Row(
        children: [
          Icon(atrasado ? Icons.warning_amber_rounded : Icons.timer_outlined,
              color: cor, size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              textoFaltaPronto(pronto, agora),
              style: TextStyle(
                  color: cor, fontWeight: FontWeight.w800, fontSize: 14),
            ),
          ),
        ],
      ),
    );
  }
}

/// "Este pedido é agendado para 27/12 às 13:00. O estafeta é chamado sozinho
/// às 12:40." (hora de Lisboa).
String textoPedidoAgendadoAindaNao(OrderModel o) {
  String dd(int n) => n.toString().padLeft(2, '0');
  final e = horaLisboa(o.scheduledFor!);
  final c = horaLisboa(chamarEstafetaAgendado(prontoLocalDoPedido(o)!));
  return 'Este pedido é agendado para {0} às {1}. O estafeta é chamado sozinho às {2}.'
      .trArgs([
    '${dd(e.day)}/${dd(e.month)}',
    '${dd(e.hour)}:${dd(e.minute)}',
    '${dd(c.hour)}:${dd(c.minute)}',
  ]);
}

/// 26/12/2026 (caso Mileu): num pedido agendado o botão "Chamar estafeta já"
/// só aparece quando chega a hora; antes disso mostra o aviso no lugar dele.
class BotaoSoNaHoraAgendado extends StatefulWidget {
  const BotaoSoNaHoraAgendado({
    super.key,
    required this.pedido,
    required this.botao,
    this.agora,
  });
  final OrderModel pedido;
  final Widget botao;

  /// Os testes fixam a hora.
  final DateTime Function()? agora;

  @override
  State<BotaoSoNaHoraAgendado> createState() => _BotaoSoNaHoraAgendadoState();
}

class _BotaoSoNaHoraAgendadoState extends State<BotaoSoNaHoraAgendado> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    if (widget.pedido.scheduledFor == null) return;
    _timer = Timer.periodic(const Duration(seconds: 20), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final o = widget.pedido;
    final cedo = cedoParaChamarEstafeta(
      scheduledFor: o.scheduledFor,
      distanciaKm: o.distanceKm > 0 ? o.distanceKm : null,
      readyAtPromised: o.readyAtPromised,
      agora: (widget.agora ?? DateTime.now)(),
    );
    if (!cedo) return widget.botao;
    const cor = Color(0xFF9D174D);
    return Container(
      key: Key('aviso_agendado_${o.id}'),
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: cor.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: cor.withValues(alpha: 0.35)),
      ),
      child: Row(
        children: [
          const Icon(Icons.event_note, color: cor, size: 20),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              textoPedidoAgendadoAindaNao(o),
              style: const TextStyle(
                  color: cor, fontWeight: FontWeight.w700, fontSize: 14),
            ),
          ),
        ],
      ),
    );
  }
}
