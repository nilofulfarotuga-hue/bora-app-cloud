import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../config/app_colors.dart';
import '../../config/app_spacing.dart';
import '../../models/cleaning_qualidade_models.dart';
import '../../services/limpeza_qualidade_service.dart';
import 'tempo_extra_cliente.dart' show horaCurta;

/// App da PROFISSIONAL — «O cliente pede mais 1 h». Adendo do Danilo de 30/11 05:47.
///
/// Enquanto o pedido espera resposta, o cartão fica no topo com o ganho em NÚMERO GRANDE
/// (regra de ouro: o ganho dela vê-se logo), a contagem dos 5 minutos e toca/vibra a cada
/// leitura — a «chamada persistente» dentro da app; o servidor repete o push a cada minuto.
/// Aceitar não cobra nada: o servidor confere a limpeza seguinte dela e só depois se cobra.
class PedidoTempoExtraProfissional extends StatefulWidget {
  const PedidoTempoExtraProfissional({
    super.key,
    required this.bookingId,
    this.api,
    this.intervalo = const Duration(seconds: 5),
    this.agora,
  });

  final String bookingId;
  final LimpezaQualidadeApi? api;

  /// De quanto em quanto tempo relê o servidor. Duration.zero = não relê (testes).
  final Duration intervalo;
  final DateTime Function()? agora;

  @override
  State<PedidoTempoExtraProfissional> createState() => _PedidoTempoExtraProfissionalState();
}

class _PedidoTempoExtraProfissionalState extends State<PedidoTempoExtraProfissional> {
  late final LimpezaQualidadeApi _api = widget.api ?? LimpezaQualidadeService();
  TempoExtraEstado _estado = TempoExtraEstado.nada;
  Timer? _timer;
  bool _aResponder = false;

  DateTime get _agora => (widget.agora ?? DateTime.now)();

  @override
  void initState() {
    super.initState();
    _ler();
    if (widget.intervalo > Duration.zero) {
      _timer = Timer.periodic(widget.intervalo, (_) => _ler());
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _ler() async {
    final e = await _api.tempoExtra(widget.bookingId);
    if (!mounted) return;
    setState(() => _estado = e);
    final p = e.pedidoAberto;
    // Toca enquanto ELA não respondeu (na equipa, depois de aceitar fica à espera das outras sem tocar).
    if (p != null && p.estado == 'pedido' && p.respostaDe(widget.bookingId) == null &&
        widget.intervalo > Duration.zero) {
      SystemSound.play(SystemSoundType.alert);
      HapticFeedback.heavyImpact();
    }
  }

  Future<void> _responder(TempoExtraPedido p, bool aceitar) async {
    if (_aResponder) return;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _aResponder = true);
    try {
      final r = await _api.responderTempoExtra(p.id, aceitar);
      // Cartão guardado: cobra-se já, sem depender de o cliente ter a app aberta (01/12).
      if (r.estado == 'a_cobrar' && r.metodo == 'card') {
        unawaited(_api.cobrarTempoExtra(r.id).then((_) => _ler()).catchError((_) {}));
      }
      messenger.showSnackBar(SnackBar(
          content: Text(switch (r.estado) {
        'pago' => 'Combinado: ficas mais ${r.horas} h. Recebes ${euros(r.proCents)} em dinheiro do cliente.',
        'a_cobrar' => 'Aceite. Assim que o cliente pagar, ficas mais ${r.horas} h.',
        'pedido' => 'Aceite. À espera das outras profissionais da equipa.',
        'recusado' when r.erro == 'outra_limpeza_a_seguir' => 'Tens outra limpeza a seguir: o pedido foi recusado.',
        'recusado' => 'Pedido recusado.',
        'expirado' => 'O tempo para responder acabou.',
        _ => 'Resposta enviada.',
      })));
      await _ler();
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(mensagemQualidade(e))));
    } finally {
      if (mounted) setState(() => _aResponder = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = _estado.pedidoAberto;
    if (p == null) {
      final pago = _estado.horasPagas;
      if (pago == 0) return const SizedBox.shrink();
      final acaba = _estado.acabaAs;
      return Padding(
        padding: const EdgeInsets.only(bottom: Spacing.sm),
        child: Text(
            acaba == null ? 'Tempo extra pago: +$pago h' : 'Tempo extra pago: +$pago h · agora acabas às ${horaCurta(acaba)}',
            key: const Key('limpeza_tempo_extra_pago_pro'),
            style: const TextStyle(color: AppColors.primary, fontWeight: FontWeight.w600)),
      );
    }
    if (p.estado == 'a_cobrar') {
      return const Padding(
        padding: EdgeInsets.only(bottom: Spacing.sm),
        child: Text('Aceitaste o tempo extra. À espera do pagamento do cliente…',
            key: Key('limpeza_tempo_extra_a_cobrar_pro'),
            style: TextStyle(color: AppColors.textSecondary)),
      );
    }
    // Equipa: ela já aceitou, faltam as outras.
    if (p.respostaDe(widget.bookingId) == 'aceite') {
      return Padding(
        padding: const EdgeInsets.only(bottom: Spacing.sm),
        child: Text('Aceitaste. À espera das outras profissionais (${p.aceites} de ${p.profissionais}).',
            key: const Key('limpeza_tempo_extra_espera_equipa'),
            style: const TextStyle(color: AppColors.textSecondary)),
      );
    }
    final s = p.segundosParaResponder(_agora);
    final relogio = '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
    final acaba = _estado.acabaAs;
    final ate = acaba == null ? '' : ' (até às ${horaCurta(acaba.add(Duration(hours: p.horas)))})';
    return Container(
      key: const Key('limpeza_tempo_extra_pedido_pro'),
      margin: const EdgeInsets.only(bottom: Spacing.sm),
      padding: const EdgeInsets.all(Spacing.lg),
      decoration: BoxDecoration(
        color: AppColors.accent.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.accent, width: 2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('O cliente pede mais ${p.horas} h$ate',
              key: const Key('limpeza_tempo_extra_titulo_pro'),
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
          const SizedBox(height: Spacing.xs),
          Text('+${euros(p.proCents)}',
              key: const Key('limpeza_tempo_extra_ganho'),
              style: const TextStyle(fontSize: 36, fontWeight: FontWeight.w800, color: AppColors.primary)),
          Text(
            p.metodo == 'cash'
                ? 'O cliente paga em dinheiro, a ti, no fim.'
                : 'O cliente paga na app. Só ficas depois de pago.',
            style: const TextStyle(color: AppColors.textSecondary, fontSize: 12),
          ),
          const SizedBox(height: Spacing.xs),
          Text('Responde em $relogio', key: const Key('limpeza_tempo_extra_relogio'),
              style: const TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(height: Spacing.md),
          Row(children: [
            Expanded(
              child: OutlinedButton(
                key: const Key('limpeza_tempo_extra_recusar'),
                onPressed: _aResponder ? null : () => _responder(p, false),
                child: const Text('Não posso'),
              ),
            ),
            const SizedBox(width: Spacing.sm),
            Expanded(
              child: FilledButton(
                key: const Key('limpeza_tempo_extra_aceitar'),
                style: FilledButton.styleFrom(backgroundColor: AppColors.primary),
                onPressed: _aResponder ? null : () => _responder(p, true),
                child: const Text('Aceito'),
              ),
            ),
          ]),
        ],
      ),
    );
  }
}
