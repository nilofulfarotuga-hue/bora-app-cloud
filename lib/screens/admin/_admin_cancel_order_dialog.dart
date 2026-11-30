import 'package:flutter/material.dart';

import '../../config/app_colors.dart';
import '../../config/app_spacing.dart';
import '../../services/admin/admin_order_service.dart';
import '../../widgets/admin/destino_reembolso_admin.dart';

/// Modal para o admin cancelar um pedido. Recolhe `reason_code` (dropdown
/// das 9 categorias canónicas) + `reason` livre (≥10 chars).
///
/// 30/11/2026 (missão cancelar-escolha-reserva): num pedido de cartão ou MB
/// Way mostra "Para onde vai o dinheiro" — a escolha do cliente, saldo Bora
/// ou meio original, e a taxa da Stripe que a Bora perde se devolver ao
/// cartão ([DestinoReembolsoAdmin]). Antes só havia o aviso amarelo "vai
/// gerar um reembolso via Stripe" e o dinheiro ia sempre para o cartão.
///
/// Uso:
/// ```dart
/// final result = await showDialog<AdminCancelOrderResult>(
///   context: context,
///   builder: (_) => AdminCancelOrderDialog(order: order),
/// );
/// if (result != null) { /* refresh list */ }
/// ```
class AdminCancelOrderDialog extends StatefulWidget {
  const AdminCancelOrderDialog({
    super.key,
    required this.order,
    this.escolhaDoCliente,
    this.carregarPrevisao,
  });

  final Map<String, dynamic> order;

  /// O que o cliente pediu ('carteira' | 'meio'), quando se sabe.
  final String? escolhaDoCliente;

  /// Só para testes.
  final CarregarPrevisao? carregarPrevisao;

  @override
  State<AdminCancelOrderDialog> createState() => _AdminCancelOrderDialogState();
}

class _AdminCancelOrderDialogState extends State<AdminCancelOrderDialog> {
  static const _kReasonMinChars = 10;

  static const List<(String, String)> _reasonCodes = [
    ('client_request',     'Pedido do cliente'),
    ('partner_unable',     'Parceiro indisponível'),
    ('driver_unavailable', 'Entregador indisponível'),
    ('payment_failed',     'Pagamento falhou'),
    ('fraud_suspected',    'Suspeita de fraude'),
    ('system_error',       'Erro técnico'),
    ('address_invalid',    'Endereço inválida'),
    ('food_quality_issue', 'Problema de qualidade'),
    ('other',              'Outro'),
  ];

  String _code = 'client_request';
  final TextEditingController _reason = TextEditingController();
  bool _busy = false;

  /// 'carteira' | 'meio' | null (sem escolha a mandar: o servidor decide).
  String? _destino;

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  /// Pedido de cartão ou MB Way: pode haver dinheiro a devolver (ou uma
  /// reserva a liberar) — mostra-se o bloco "Para onde vai o dinheiro".
  bool get _eletronico {
    final method = widget.order['payment_method'] as String?;
    return method == 'card' || method == 'mbway';
  }

  Future<void> _confirm() async {
    final reasonText = _reason.text.trim();
    if (reasonText.length < _kReasonMinChars) return;
    final orderId = widget.order['id'] as String?;
    if (orderId == null) return;

    setState(() => _busy = true);
    try {
      final result = await AdminOrderService().cancelOrder(
        orderId:    orderId,
        reasonCode: _code,
        reason:     reasonText,
        refundDestination: _destino,
      );
      if (!mounted) return;
      Navigator.of(context).pop(result);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(result.summary),
        backgroundColor: result.refundFailed ? AppColors.error : null,
        duration: const Duration(seconds: 5),
      ));
    } on AdminOrderException catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(e.message),
        backgroundColor: AppColors.error,
        duration: const Duration(seconds: 5),
      ));
    }
  }

  @override
  Widget build(BuildContext context) {
    final reasonOk = _reason.text.trim().length >= _kReasonMinChars;

    return AlertDialog(
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Radii.lg)),
      title: const Text('Cancelar pedido'),
      content: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            DropdownButtonFormField<String>(
              value: _code,
              decoration: const InputDecoration(labelText: 'Categoria'),
              items: _reasonCodes
                  .map((c) => DropdownMenuItem(value: c.$1, child: Text(c.$2)))
                  .toList(),
              onChanged: _busy ? null : (v) => setState(() => _code = v ?? 'other'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _reason,
              decoration: InputDecoration(
                labelText: 'Motivo (mínimo $_kReasonMinChars caracteres)',
                helperText: 'Visível em audit log. Cliente vê uma versão genérica.',
              ),
              minLines: 2,
              maxLines: 5,
              enabled: !_busy,
              onChanged: (_) => setState(() {}),
            ),
            if (_eletronico && widget.order['id'] is String) ...[
              const SizedBox(height: 12),
              DestinoReembolsoAdmin(
                orderId: widget.order['id'] as String,
                escolhaDoCliente: widget.escolhaDoCliente,
                bloqueado: _busy,
                carregar: widget.carregarPrevisao,
                onMudou: (d) {
                  if (mounted) setState(() => _destino = d);
                },
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context),
          child: const Text('Voltar'),
        ),
        ElevatedButton.icon(
          onPressed: (!reasonOk || _busy) ? null : _confirm,
          icon: _busy
              ? const SizedBox(
                  width: 16, height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
              : const Icon(Icons.cancel),
          label: Text(_busy ? 'A cancelar…' : 'Confirmar cancelamento'),
          style: ElevatedButton.styleFrom(backgroundColor: AppColors.error),
        ),
      ],
    );
  }
}
