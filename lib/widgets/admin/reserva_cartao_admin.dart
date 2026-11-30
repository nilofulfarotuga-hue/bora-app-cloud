/// PAINEL ADMIN — cartão com o valor RESERVADO, por cobrar (30/11/2026, missão
/// cancelar-escolha-reserva, bloco B2).
///
/// Quando o pedido está `payment_status = 'authorized'`, o separador
/// Pagamento do pedido mostra este cartão: quanto está reservado, até quando
/// a reserva dura, a última falha ao cobrar (se houve) e dois botões —
/// "Cobrar agora" (pedido vivo) e "Liberar reserva" (pedido cancelado que
/// ficou com a reserva presa). Os dois chamam a Edge `capturar-reserva-pedido`,
/// que é quem fala com a Stripe; aqui não se faz conta nenhuma.
///
/// As colunas `reserva_*` leem-se numa consulta à parte e tolerante: o resto
/// do ecrã do pedido nunca depende delas. Texto em PT-BR (painel).
library;

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../config/app_colors.dart';
import '../../utils/hora_lisboa_ext.dart';

/// O estado do pagamento em palavras de gente, para o painel.
String rotuloEstadoPagamentoAdmin(String? estado) {
  switch (estado) {
    case 'authorized':
      return 'Reservado no cartão (ainda não cobrado)';
    case 'cancelled_no_charge':
      return 'Cancelado sem cobrança';
    case null:
    case '':
      return '—';
    default:
      return estado;
  }
}

/// O que dizer ao admin depois de carregar num dos botões.
String resumoDaAcaoNaReserva(Map<String, dynamic>? r) {
  String reais(Object? cents) => cents is num
      ? '€ ${(cents / 100).toStringAsFixed(2).replaceAll('.', ',')}'
      : '';
  if (r == null || r['ok'] != true) {
    return 'Não deu certo: ${r?['error'] ?? 'sem resposta do servidor'}';
  }
  switch (r['acao']) {
    case 'capturada':
      return 'Cobrado ${reais(r['cents'])} no cartão do cliente. O pedido está pago.';
    case 'ja_capturada':
      return 'Este pedido já estava cobrado.';
    case 'libertada':
      return 'Reserva liberada ${reais(r['reservado_cents'])}: o cliente não paga nada.';
    case 'ja_libertada':
      return 'A reserva já estava liberada.';
    case 'nao_reservada':
      return 'Este pedido já não tem reserva por tratar.';
    case 'pedido_vivo_nao_se_liberta':
      return 'O pedido ainda está em andamento: para liberar a reserva, cancele o pedido.';
    case 'falhou_tentar_de_novo':
      return 'A Stripe não respondeu agora (${r['erro'] ?? '?'}). O sistema tenta de novo sozinho em 2 minutos.';
    case 'falhou_definitivo':
      return 'A reserva caiu e não há como cobrar (${r['erro'] ?? '?'}). O pedido foi cancelado e o cliente avisado.';
    case 'cobrado_em_pedido_morto':
      return 'O pedido cancelado tinha sido cobrado: o valor foi devolvido ao cartão.';
    default:
      return 'Feito (${r['acao'] ?? '?'}).';
  }
}

String _dataHora(DateTime d) {
  String dois(int n) => n.toString().padLeft(2, '0');
  return '${dois(d.day)}/${dois(d.month)} ${dois(d.hour)}:${dois(d.minute)}';
}

typedef ChamarReserva = Future<Map<String, dynamic>?> Function(
    String acao, String orderId);

class ReservaCartaoAdmin extends StatefulWidget {
  const ReservaCartaoAdmin({
    super.key,
    required this.orderId,
    required this.statusDoPedido,
    this.onFeito,
    this.lerReserva,
    this.chamar,
  });

  final String orderId;
  final String statusDoPedido;
  final VoidCallback? onFeito;

  /// Só para testes.
  final Future<Map<String, dynamic>?> Function(String orderId)? lerReserva;
  final ChamarReserva? chamar;

  @override
  State<ReservaCartaoAdmin> createState() => _ReservaCartaoAdminState();
}

class _ReservaCartaoAdminState extends State<ReservaCartaoAdmin> {
  Map<String, dynamic>? _r;
  bool _ocupado = false;

  bool get _pedidoMorto =>
      widget.statusDoPedido == 'cancelled' ||
      widget.statusDoPedido == 'rejected';

  @override
  void initState() {
    super.initState();
    _ler();
  }

  Future<void> _ler() async {
    try {
      final ler = widget.lerReserva ??
          (String id) async => await Supabase.instance.client
              .from('orders')
              .select(
                  'reserva_cents, reserva_expira_em, reserva_tentativas, reserva_erro')
              .eq('id', id)
              .maybeSingle()
              .timeout(const Duration(seconds: 8));
      final r = await ler(widget.orderId);
      if (mounted) setState(() => _r = r);
    } catch (_) {
      // colunas ainda por criar ou sem rede: o cartão mostra-se sem os detalhes
    }
  }

  Future<void> _agir(String acao) async {
    final cobrar = acao == 'capturar';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(cobrar ? 'Cobrar agora?' : 'Liberar a reserva?'),
        content: Text(cobrar
            ? 'O cartão do cliente vai ser cobrado no valor reservado. Use só se o pedido vai mesmo seguir.'
            : 'A reserva no cartão do cliente é cancelada. Ele não paga nada.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Voltar')),
          ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(cobrar ? 'Cobrar' : 'Liberar')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _ocupado = true);
    Map<String, dynamic>? resp;
    try {
      final chamar = widget.chamar ??
          (String a, String id) async {
            final res = await Supabase.instance.client.functions
                .invoke('capturar-reserva-pedido',
                    body: {'acao': a, 'order_id': id})
                .timeout(const Duration(seconds: 40));
            return (res.data as Map?)?.cast<String, dynamic>();
          };
      resp = await chamar(acao, widget.orderId);
    } catch (e) {
      resp = {'ok': false, 'error': '$e'};
    }
    if (!mounted) return;
    setState(() => _ocupado = false);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(resumoDaAcaoNaReserva(resp)),
      duration: const Duration(seconds: 6),
    ));
    widget.onFeito?.call();
  }

  @override
  Widget build(BuildContext context) {
    final cents = _r?['reserva_cents'];
    final expira = _r?['reserva_expira_em']?.toString();
    final erro = _r?['reserva_erro']?.toString();
    final tentativas = _r?['reserva_tentativas'];
    DateTime? ate;
    if (expira != null && expira.isNotEmpty) ate = DateTime.tryParse(expira);
    return Card(
      key: const Key('reserva_cartao_admin'),
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: AppColors.primary.withValues(alpha: 0.5)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Reserva no cartão',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          Text(
            cents is num
                ? 'O cartão do cliente tem € ${(cents / 100).toStringAsFixed(2).replaceAll('.', ',')} reservados. Ainda não foi cobrado.'
                : 'O cartão do cliente só tem o valor reservado. Ainda não foi cobrado.',
            style: const TextStyle(fontSize: 13),
          ),
          const SizedBox(height: 4),
          const Text(
            'Cobra sozinho quando o restaurante parceiro aceita ou o entregador aceita. Se o pedido for cancelado antes, a reserva é liberada sem custo.',
            style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
          ),
          if (ate != null) ...[
            const SizedBox(height: 4),
            Text('A reserva dura até ${_dataHora(ate.toLisboa())} (hora de Lisboa).',
                style: const TextStyle(fontSize: 12)),
          ],
          if (erro != null && erro.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              'Última falha ao cobrar${tentativas is num && tentativas > 0 ? ' ($tentativas tentativa${tentativas == 1 ? '' : 's'})' : ''}: $erro',
              key: const Key('reserva_erro'),
              style: const TextStyle(fontSize: 12, color: AppColors.error),
            ),
          ],
          const SizedBox(height: 10),
          if (_pedidoMorto)
            OutlinedButton.icon(
              key: const Key('reserva_btn_liberar'),
              onPressed: _ocupado ? null : () => _agir('libertar'),
              icon: const Icon(Icons.lock_open),
              label: const Text('Liberar reserva'),
            )
          else
            OutlinedButton.icon(
              key: const Key('reserva_btn_cobrar'),
              onPressed: _ocupado ? null : () => _agir('capturar'),
              icon: const Icon(Icons.payments_outlined),
              label: const Text('Cobrar agora'),
            ),
        ]),
      ),
    );
  }
}
