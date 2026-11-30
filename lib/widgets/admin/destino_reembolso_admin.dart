/// PAINEL ADMIN — bloco "Para onde vai o dinheiro" (30/11/2026, missão
/// cancelar-escolha-reserva, ordem do Danilo de 30/11 05:09).
///
/// Usado no diálogo de cancelar pedido e nas aprovações do suporte. Mostra a
/// escolha do cliente, deixa o admin escolher saldo Bora ou meio original, e
/// diz quanto a Bora perde de taxa da Stripe se devolver ao cartão.
///
/// Avisa quem o usa pelo [onMudou]: 'carteira', 'meio', ou `null` quando não
/// há escolha a mandar (pedido em dinheiro, cartão só reservado, ou o servidor
/// não soube dizer — aí o cancelamento segue como sempre, pelo meio original).
/// Texto em PT-BR (painel).
library;

import 'package:flutter/material.dart';

import '../../config/app_colors.dart';
import '../../services/admin/admin_order_service.dart';
import '../../services/admin/previsao_cancelamento.dart';

typedef CarregarPrevisao = Future<PrevisaoCancelamento> Function(String orderId);

class DestinoReembolsoAdmin extends StatefulWidget {
  const DestinoReembolsoAdmin({
    super.key,
    required this.orderId,
    required this.onMudou,
    this.escolhaDoCliente,
    this.bloqueado = false,
    this.carregar,
  });

  final String orderId;

  /// 'carteira' | 'meio' | null (ver o cabeçalho do ficheiro).
  final ValueChanged<String?> onMudou;

  /// O que o cliente pediu ao suporte ('carteira' | 'meio'), se pediu.
  final String? escolhaDoCliente;

  /// Com o cancelamento a decorrer, as opções ficam paradas.
  final bool bloqueado;

  /// Só para testes: uma previsão de brincar.
  final CarregarPrevisao? carregar;

  @override
  State<DestinoReembolsoAdmin> createState() => _DestinoReembolsoAdminState();
}

class _DestinoReembolsoAdminState extends State<DestinoReembolsoAdmin> {
  PrevisaoCancelamento? _p;
  bool _aLer = true;
  bool _falhou = false;
  String? _destino;

  @override
  void initState() {
    super.initState();
    _ler();
  }

  Future<void> _ler() async {
    try {
      final carregar =
          widget.carregar ?? AdminOrderService().preverCancelamento;
      final p = await carregar(widget.orderId);
      if (!mounted) return;
      final destino =
          p.temEscolha ? p.destinoInicial(widget.escolhaDoCliente) : null;
      setState(() {
        _p = p;
        _aLer = false;
        _destino = destino;
      });
      widget.onMudou(destino);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _aLer = false;
        _falhou = true;
      });
      widget.onMudou(null);
    }
  }

  void _escolher(String d) {
    if (widget.bloqueado) return;
    setState(() => _destino = d);
    widget.onMudou(d);
  }

  @override
  Widget build(BuildContext context) {
    if (_aLer) {
      return const Padding(
        key: Key('destino_a_ler'),
        padding: EdgeInsets.symmetric(vertical: 8),
        child: Row(children: [
          SizedBox(
              width: 14,
              height: 14,
              child: CircularProgressIndicator(strokeWidth: 2)),
          SizedBox(width: 8),
          Text('Lendo o pagamento do pedido…', style: TextStyle(fontSize: 12)),
        ]),
      );
    }
    if (_falhou) {
      return _caixa(
        key: const Key('destino_indisponivel'),
        cor: AppColors.warning,
        icone: Icons.info_outline,
        texto:
            'Não foi possível ler o pagamento deste pedido agora. Se houver reembolso, ele volta ao meio original (cartão ou MB Way).',
      );
    }
    final p = _p!;
    if (p.reservado) {
      return _caixa(
        key: const Key('destino_reservado'),
        cor: AppColors.primary,
        icone: Icons.lock_clock_outlined,
        texto: p.textoReservado,
      );
    }
    if (!p.temEscolha) {
      // dinheiro, ou pago só com saldo: não há nada da Stripe a devolver
      if (p.meioSaldoCents <= 0) return const SizedBox.shrink();
      return _caixa(
        key: const Key('destino_so_saldo'),
        cor: AppColors.primary,
        icone: Icons.account_balance_wallet_outlined,
        texto:
            'A parte paga com saldo (€ ${(p.meioSaldoCents / 100).toStringAsFixed(2).replaceAll('.', ',')}) volta ao saldo Bora do cliente.',
      );
    }
    final escolha = PrevisaoCancelamento.rotuloDaEscolha(
        widget.escolhaDoCliente ?? p.escolhaDoCliente,
        mbway: p.eMbway);
    final aviso = p.avisoTaxa;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        const Text('Para onde vai o dinheiro',
            style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
        if (escolha != null) ...[
          const SizedBox(height: 4),
          Text(escolha,
              key: const Key('destino_escolha_cliente'),
              style: const TextStyle(
                  fontSize: 12,
                  color: AppColors.primary,
                  fontWeight: FontWeight.w600)),
        ],
        const SizedBox(height: 6),
        _opcao(kDestinoCarteira, p.tituloCarteira, p.detalheCarteira),
        const SizedBox(height: 6),
        _opcao(kDestinoMeio, p.tituloMeio, p.detalheMeio),
        if (aviso != null) ...[
          const SizedBox(height: 8),
          _caixa(
            key: const Key('destino_aviso_taxa'),
            cor: AppColors.warning,
            icone: Icons.warning_amber_rounded,
            texto: aviso,
          ),
        ],
      ],
    );
  }

  Widget _opcao(String valor, String titulo, String detalhe) {
    final marcada = _destino == valor;
    return InkWell(
      key: Key('destino_opcao_$valor'),
      onTap: widget.bloqueado ? null : () => _escolher(valor),
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
              color: marcada ? AppColors.primary : AppColors.textSubtle,
              width: marcada ? 2 : 1),
          color: marcada ? AppColors.primary.withValues(alpha: 0.06) : null,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
                marcada
                    ? Icons.radio_button_checked
                    : Icons.radio_button_off,
                size: 18,
                color: marcada ? AppColors.primary : AppColors.textSubtle),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(titulo,
                      style: const TextStyle(
                          fontWeight: FontWeight.w700, fontSize: 13)),
                  const SizedBox(height: 2),
                  Text(detalhe,
                      style: const TextStyle(
                          fontSize: 12, color: AppColors.textSecondary)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _caixa({
    required Key key,
    required Color cor,
    required IconData icone,
    required String texto,
  }) {
    return Container(
      key: key,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: cor.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: cor.withValues(alpha: 0.4)),
      ),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(icone, color: cor, size: 18),
        const SizedBox(width: 8),
        Expanded(child: Text(texto, style: const TextStyle(fontSize: 12))),
      ]),
    );
  }
}
