import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../l10n/tr.dart';
import '../services/pedido_agendado_pronto_service.dart';
import '../utils/pedido_agendado_pronto.dart';

/// Texto da loja (PT-PT, com `.trArgs` para quem tem a app em inglês):
/// "Entrega ao cliente às 20:00 · Ter PRONTO às 19:45".
String textoHorasAgendadoLoja(DateTime entrega, DateTime? pronto) {
  final h = horasAgendadoLisboa(entrega, pronto ?? entrega);
  if (pronto == null) return 'Entrega ao cliente às {0}'.trArgs([h.entrega]);
  return 'Entrega ao cliente às {0} · Ter PRONTO às {1}'
      .trArgs([h.entrega, h.pronto]);
}

/// Texto do painel admin (PT-BR): as duas horas e quando o entregador é chamado.
String textoHorasAgendadoPainel(DateTime entrega, DateTime? pronto) {
  final h = horasAgendadoLisboa(entrega, pronto ?? entrega);
  if (pronto == null) return 'Entrega ao cliente às ${h.entrega} (hora de Lisboa)';
  final chamar = horasAgendadoLisboa(entrega, chamarEstafetaAgendado(pronto));
  return 'Entrega ao cliente às ${h.entrega} · Ter PRONTO às ${h.pronto} '
      '(entregador chamado às ${chamar.pronto}, hora de Lisboa)';
}

/// As duas horas de um pedido agendado: a de chegar ao cliente e a de ter
/// pronto na loja. Mostra logo a conta local e troca pela do servidor
/// (`pedido_agendado_pronto_em`) quando ela chega.
class HorasPedidoAgendado extends StatefulWidget {
  const HorasPedidoAgendado({
    super.key,
    required this.orderId,
    required this.entrega,
    this.distanciaKm,
    this.readyAtPromised,
    this.painelAdmin = false,
    this.usarContaLocal = true,
    this.style,
  });

  final String orderId;

  /// `scheduled_for`: a hora de chegada ao cliente.
  final DateTime entrega;
  final double? distanciaKm;
  final DateTime? readyAtPromised;

  /// true = texto PT-BR do painel admin (com a hora de chamar o entregador).
  final bool painelAdmin;

  /// false = sem a distância à mão: só mostra a hora de pronto do servidor.
  final bool usarContaLocal;
  final TextStyle? style;

  @override
  State<HorasPedidoAgendado> createState() => _HorasPedidoAgendadoState();
}

class _HorasPedidoAgendadoState extends State<HorasPedidoAgendado> {
  DateTime? _doServidor;

  String get _chave =>
      '${widget.entrega.toUtc().toIso8601String()}|'
      '${widget.readyAtPromised?.toUtc().toIso8601String() ?? ''}';

  @override
  void initState() {
    super.initState();
    _perguntar();
  }

  @override
  void didUpdateWidget(covariant HorasPedidoAgendado old) {
    super.didUpdateWidget(old);
    if (old.orderId != widget.orderId ||
        old.entrega != widget.entrega ||
        old.readyAtPromised != widget.readyAtPromised) {
      _doServidor = null;
      _perguntar();
    }
  }

  Future<void> _perguntar() async {
    final h = await PedidoAgendadoProntoService.doServidor(widget.orderId,
        chave: _chave);
    if (!mounted || h == null) return;
    setState(() => _doServidor = h);
  }

  @override
  Widget build(BuildContext context) {
    final pronto = _doServidor ??
        (!widget.usarContaLocal && widget.readyAtPromised == null
            ? null
            : horaProntoAgendado(
          scheduledFor: widget.entrega,
          distanciaKm: widget.distanciaKm,
          readyAtPromised: widget.readyAtPromised,
        ));
    final texto = widget.painelAdmin
        ? textoHorasAgendadoPainel(widget.entrega, pronto)
        : textoHorasAgendadoLoja(widget.entrega, pronto);
    final partes = texto.split(' · ');
    if (widget.painelAdmin || partes.length != 2) {
      return Text(
        texto,
        key: Key('horas_agendado_${widget.orderId}'),
        style: widget.style,
      );
    }
    // Loja (telemóvel estreito): "Ter PRONTO às 19:45" passa inteiro para a
    // linha de baixo em vez de partir a hora.
    return Wrap(
      key: Key('horas_agendado_${widget.orderId}'),
      spacing: 6,
      children: [
        Text('${partes[0]} ·', style: widget.style),
        Text(partes[1], style: widget.style),
      ],
    );
  }
}

/// Painel admin (PT-BR): quando o lembrete "Começa agora o pedido" foi enviado
/// à loja (tabela `pedido_agendado_lembretes`). Sem lembrete ou sem a tabela:
/// diz que ainda não foi enviado.
class LembreteLojaAdmin extends StatelessWidget {
  const LembreteLojaAdmin({super.key, required this.orderId, this.carregar});
  final String orderId;

  /// Os testes trocam a leitura do servidor.
  final Future<Map<String, dynamic>?> Function(String orderId)? carregar;

  Future<Map<String, dynamic>?> _ler() async {
    if (carregar != null) return carregar!(orderId);
    try {
      return await Supabase.instance.client
          .from('pedido_agendado_lembretes')
          .select('enviado_em, comecar_em, preparo_min')
          .eq('order_id', orderId)
          .maybeSingle();
    } catch (e) {
      debugPrint('[LembreteLojaAdmin] $e');
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Map<String, dynamic>?>(
      future: _ler(),
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const SizedBox.shrink();
        }
        final enviado = DateTime.tryParse('${snap.data?['enviado_em'] ?? ''}');
        final texto = textoLembreteLojaAdmin(
            enviado, (snap.data?['preparo_min'] as num?)?.toInt());
        return Text(texto,
            key: Key('lembrete_loja_$orderId'),
            style: const TextStyle(fontSize: 12, color: Color(0xFF6B7280)));
      },
    );
  }
}

/// "Lembrete à loja enviado às 19:25 (preparo de 20 min)" (PT-BR, Lisboa).
String textoLembreteLojaAdmin(DateTime? enviado, int? preparoMin) {
  if (enviado == null) return 'Lembrete à loja ("começa agora"): ainda não enviado';
  final h = horasAgendadoLisboa(enviado, enviado).entrega;
  return 'Lembrete à loja enviado às $h'
      '${preparoMin != null ? ' (preparo de $preparoMin min)' : ''}';
}
