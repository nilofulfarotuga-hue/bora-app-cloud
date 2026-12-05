import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/app_colors.dart';
import '../l10n/tr.dart';

/// Quanto tempo a janela espera pelo MB WAY de um pedido.
///
/// noite-farmacia-17-11 (3.1): eram 120 s e o MB WAY leva ~4 min a chegar a
/// alguns clientes. A 16/11 (pedido 1006af87; antes 25/10 4c462849 e 28/10
/// 6361fa99) a janela fechou antes, o pedido foi cancelado e o cliente pagou
/// depois. Agora espera 4 minutos.
const int mbwayEsperaPedidoSegundos = 240;

/// nota-90 (B1, 05/12/2026): estados de `orders.payment_status` em que já não
/// vale a pena esperar. Desde 01/11 a Stripe recusou 7 MB WAY em 3 a 43 s
/// (número sem MB WAY, recusado na app do banco) e a janela continuava a contar
/// até aos 4 minutos, porque só olhava para "pago". O cliente ficava parado a
/// olhar para um pedido que o servidor já tinha cancelado.
const Set<String> mbwayEstadosFalhados = <String>{
  'failed',
  'cancelled_no_charge',
  'refunded',
};

/// O pagamento deste pedido já falhou no servidor?
bool mbwayPagamentoFalhou(String? estado) =>
    estado != null && mbwayEstadosFalhados.contains(estado);

/// 235 → "3:55". A contagem em minutos lê-se melhor do que "235 s".
String mbwayTempoRestante(int segundos) {
  final s = segundos < 0 ? 0 : segundos;
  return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
}

/// Janela "Aguarda a confirmação no MB WAY" do pedido.
///
/// Fecha com `true` quando o pedido fica pago e com `false` quando o tempo
/// acaba, o cliente CONFIRMA que quer cancelar, ou o servidor já deu o
/// pagamento por falhado (aí fecha logo, para o cliente tentar de novo). O botão voltar do Android já
/// não a fecha (antes fechava sem perguntar e o pedido era cancelado com o MB
/// WAY ainda vivo no telemóvel): pergunta o mesmo que o "Cancelar".
class MbwayEsperaPedidoDialog extends StatefulWidget {
  const MbwayEsperaPedidoDialog({
    super.key,
    required this.orderId,
    required this.amount,
    this.segundos = mbwayEsperaPedidoSegundos,
    this.lerEstadoPagamento,
    this.intervaloLeitura = const Duration(seconds: 3),
  });

  final String orderId;
  final double amount;
  final int segundos;

  /// Para testes: lê `orders.payment_status` (por defeito, do Supabase; um
  /// pedido já cancelado conta como `failed`).
  final Future<String?> Function(String orderId)? lerEstadoPagamento;
  final Duration intervaloLeitura;

  @override
  State<MbwayEsperaPedidoDialog> createState() => _MbwayEsperaPedidoDialogState();
}

class _MbwayEsperaPedidoDialogState extends State<MbwayEsperaPedidoDialog> {
  late int _secondsLeft = widget.segundos;
  bool _done = false;
  bool _aPerguntar = false;

  @override
  void initState() {
    super.initState();
    _countdown();
    _poll();
  }

  void _fechar(bool pago) {
    if (_done || !mounted) return;
    _done = true;
    Navigator.of(context).pop(pago);
  }

  void _countdown() async {
    while (_secondsLeft > 0 && mounted && !_done) {
      await Future.delayed(const Duration(seconds: 1));
      if (mounted && !_done) setState(() => _secondsLeft--);
    }
    // Tempo esgotado: se a pergunta "cancelar?" estiver aberta, fecha-a primeiro.
    if (mounted && !_done && _aPerguntar) Navigator.of(context).pop();
    _fechar(false);
  }

  Future<String?> _ler(String id) async {
    if (widget.lerEstadoPagamento != null) return widget.lerEstadoPagamento!(id);
    final row = await Supabase.instance.client
        .from('orders')
        .select('payment_status, status')
        .eq('id', id)
        .maybeSingle();
    final pago = row?['payment_status']?.toString();
    // Pedido cancelado (pelo servidor, quando a Stripe recusa) sem estar pago:
    // conta como falhado, seja qual for o texto do estado do pagamento.
    if (pago != 'paid' && row?['status']?.toString() == 'cancelled') {
      return 'failed';
    }
    return pago;
  }

  void _poll() async {
    while (mounted && !_done) {
      await Future.delayed(widget.intervaloLeitura);
      if (!mounted || _done) break;
      try {
        final estado = await _ler(widget.orderId);
        if (!mounted || _done) break;
        if (estado == 'paid') {
          if (_aPerguntar) Navigator.of(context).pop();
          _fechar(true);
        } else if (mbwayPagamentoFalhou(estado)) {
          // Já falhou no servidor: não se faz o cliente esperar o resto do tempo.
          if (_aPerguntar) Navigator.of(context).pop();
          _fechar(false);
        }
      } catch (_) {}
    }
  }

  /// "Cancelar" e o botão voltar: só fecha se o cliente confirmar.
  Future<void> _pedirCancelar() async {
    if (_done || _aPerguntar) return;
    _aPerguntar = true;
    final sim = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        key: const Key('mbway_cancelar_confirmar'),
        title: Text('Cancelar o pagamento?'.tr),
        content: Text('Se já aprovaste na app MB WAY, espera mais um pouco: o pedido confirma sozinho. Se cancelares, o pedido é cancelado e o pagamento no MB WAY deixa de valer.'.tr),
        actions: [
          TextButton(
            key: const Key('mbway_continuar_espera'),
            onPressed: () => Navigator.pop(c, false),
            child: Text('Continuar à espera'.tr),
          ),
          TextButton(
            key: const Key('mbway_cancelar_sim'),
            onPressed: () => Navigator.pop(c, true),
            child: Text('Cancelar pagamento'.tr),
          ),
        ],
      ),
    );
    _aPerguntar = false;
    if (sim == true) _fechar(false);
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _pedirCancelar();
      },
      child: AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Row(
          children: [
            Icon(Icons.phone_iphone, color: Colors.red.shade700),
            const SizedBox(width: 8),
            // Revisão 15/11 (nota 17): "MB WAY", como nas outras frases.
            Flexible(child: Text('Aguarda a confirmação no MB WAY'.tr)),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 4),
            Text(
              'Enviámos um pedido de {0} € para o teu telemóvel.\nAbre a app MB WAY e confirma.'
                  .trArgs([widget.amount.toStringAsFixed(2).replaceAll('.', ',')]),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            // Lembrete do que fazer: quem nunca usou não sabe que tem de sair
            // desta app e aprovar na outra.
            Container(
              key: const Key('mbway_lembrete'),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.primary.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                'Aprova na app MB WAY. Não precisas de voltar a carregar em nada aqui: assim que aprovares, o pedido segue sozinho.'
                    .tr,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 13, height: 1.35),
              ),
            ),
            const SizedBox(height: 16),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                key: const Key('mbway_barra_tempo'),
                value: widget.segundos <= 0
                    ? 0
                    : (_secondsLeft / widget.segundos).clamp(0.0, 1.0),
                minHeight: 6,
                backgroundColor: AppColors.primary.withValues(alpha: 0.15),
                color: AppColors.primary,
              ),
            ),
            const SizedBox(height: 10),
            Text(
              'Tens ainda {0} para aprovar'
                  .trArgs([mbwayTempoRestante(_secondsLeft)]),
              key: const Key('mbway_segundos'),
              style: const TextStyle(
                color: AppColors.textSecondary,
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            key: const Key('mbway_cancelar'),
            onPressed: _pedirCancelar,
            child: Text('Cancelar'.tr),
          ),
        ],
      ),
    );
  }
}
