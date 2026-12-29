import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';

import '../config/app_colors.dart';
import '../config/app_spacing.dart';
import '../l10n/tr.dart';
import '../services/interruptores_app.dart';
import '../services/promessa_entrega_service.dart';
import '../utils/promessa_entrega.dart';
import '../config/bora_tema.dart';

/// TEMPOS JUSTOS (nota-90 · B15, 05/12/2026).
///
/// Entrega ao [builder] a promessa de entrega da loja para a morada [cliente]
/// — a MESMA em todos os ecrãs, vinda do servidor por [PromessaEntregaService].
///
/// Dá `null` enquanto não há resposta, sem rede ou com o interruptor
/// `feature_tempos_justos` desligado (o estado de fábrica): nesse caso o ecrã
/// desenha exatamente o tempo que desenhava antes.
class PromessaEntregaDaLoja extends StatefulWidget {
  const PromessaEntregaDaLoja({
    super.key,
    required this.restaurantId,
    required this.cliente,
    required this.builder,
  });

  final String? restaurantId;
  final LatLng? cliente;
  final Widget Function(BuildContext context, PromessaEntrega? promessa) builder;

  @override
  State<PromessaEntregaDaLoja> createState() => _PromessaEntregaDaLojaState();
}

class _PromessaEntregaDaLojaState extends State<PromessaEntregaDaLoja> {
  final PromessaEntregaService _servico = PromessaEntregaService.instance;

  @override
  void initState() {
    super.initState();
    _servico.addListener(_mudou);
    _servico.garantir(widget.cliente);
  }

  @override
  void didUpdateWidget(PromessaEntregaDaLoja antigo) {
    super.didUpdateWidget(antigo);
    if (antigo.cliente != widget.cliente) _servico.garantir(widget.cliente);
  }

  @override
  void dispose() {
    _servico.removeListener(_mudou);
    super.dispose();
  }

  void _mudou() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _servico.daLoja(widget.restaurantId));
}

/// A linha "Chega em 35–45 min · até às 13:10" do carrinho e do checkout.
/// Não ocupa espaço nenhum quando não há promessa (interruptor desligado).
class LinhaPromessaEntrega extends StatelessWidget {
  const LinhaPromessaEntrega({super.key, required this.restaurantId, required this.cliente, this.agora});

  final String? restaurantId;
  final LatLng? cliente;

  /// Só para testes: fixa o relógio.
  final DateTime? agora;

  @override
  Widget build(BuildContext context) {
    return PromessaEntregaDaLoja(
      restaurantId: restaurantId,
      cliente: cliente,
      builder: (context, promessa) {
        if (promessa == null) return const SizedBox.shrink();
        return Padding(
          key: const Key('linha_promessa_entrega'),
          padding: const EdgeInsets.only(bottom: Spacing.sm),
          child: Row(
            children: [
              Icon(Icons.schedule, size: 18, color: context.tema.textoSecundario),
              const SizedBox(width: Spacing.sm),
              Expanded(
                child: Text(
                  'Chega em {0}'.trArgs([textoPromessa(promessa.deMin, promessa.ateMin, agora ?? DateTime.now())]),
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: context.tema.texto),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// O aviso da página do pedido: a hora prometida (gravada no servidor quando o
/// pedido foi feito), a nova hora se a loja pediu mais tempo e, se o pedido
/// chegou atrasado e a garantia pagou, o pedido de desculpa com os tokens.
///
/// Sem promessa gravada (interruptor desligado, pedido antigo, agendado) não
/// desenha nada.
class AvisoPromessaPedido extends StatefulWidget {
  const AvisoPromessaPedido({super.key, required this.orderId, required this.entregue, this.versao});

  final String orderId;

  /// O pedido já foi entregue? Depois da entrega a hora prometida deixa de
  /// interessar: fica só a compensação, se houve.
  final bool entregue;

  /// Muda quando a loja aceita ou mexe nos minutos: a hora prometida lê-se outra
  /// vez (27/12/2026: a hora de chegada passou a contar com o preparo da loja).
  final String? versao;

  @override
  State<AvisoPromessaPedido> createState() => _AvisoPromessaPedidoState();
}

class _AvisoPromessaPedidoState extends State<AvisoPromessaPedido> {
  PromessaDoPedido? _promessa;
  bool _garantiaLigada = false;

  @override
  void initState() {
    super.initState();
    _ler();
  }

  @override
  void didUpdateWidget(AvisoPromessaPedido antigo) {
    super.didUpdateWidget(antigo);
    // Outro pedido, ou acabou de ser entregue: volta a ler (pode haver compensação).
    if (antigo.orderId != widget.orderId ||
        antigo.entregue != widget.entregue ||
        antigo.versao != widget.versao) {
      _ler();
    }
  }

  Future<void> _ler() async {
    final id = widget.orderId;
    final p = await PromessaEntregaService.instance.doPedido(id);
    final g = await InterruptoresApp.instance.ligado(InterruptoresApp.garantiaPontualidade);
    if (!mounted || id != widget.orderId) return;
    setState(() {
      _promessa = p;
      _garantiaLigada = g;
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = _promessa;
    if (p == null) return const SizedBox.shrink();
    return AvisoPromessaPedidoCorpo(
      promessa: p,
      entregue: widget.entregue,
      garantiaLigada: _garantiaLigada,
    );
  }
}

/// O desenho do aviso, sem rede (é isto que o teste de widget monta).
class AvisoPromessaPedidoCorpo extends StatelessWidget {
  const AvisoPromessaPedidoCorpo({
    super.key,
    required this.promessa,
    required this.entregue,
    required this.garantiaLigada,
  });

  final PromessaDoPedido promessa;
  final bool entregue;
  final bool garantiaLigada;

  static String _hhmm(DateTime d) {
    final l = d.toLocal();
    return '${l.hour.toString().padLeft(2, '0')}:${l.minute.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final compensado = garantiaLigada && promessa.compensadoTokens > 0;
    if (entregue && !compensado) return const SizedBox.shrink();

    final String titulo;
    final String? texto;
    final IconData icone;
    if (compensado) {
      icone = Icons.card_giftcard;
      titulo = 'Chegámos atrasados. Desculpa!'.tr;
      texto = 'Pusemos {0} tokens ({1}) na tua conta para usares no próximo pedido.'
          .trArgs([promessa.compensadoTokens, eurosDosTokens(promessa.compensadoTokens)]);
    } else if (promessa.adiadoMin > 0) {
      icone = Icons.hourglass_top;
      titulo = 'Nova hora de chegada: até às {0}'.trArgs([_hhmm(promessa.ate)]);
      texto = 'A loja precisou de mais um pouco de tempo. Obrigado pela paciência.'.tr;
    } else {
      icone = Icons.schedule;
      titulo = textoPromessaDoPedido(promessa.de, promessa.ate);
      texto = null;
    }

    return Container(
      key: const Key('aviso_promessa_pedido'),
      width: double.infinity,
      margin: const EdgeInsets.only(top: Spacing.md),
      padding: const EdgeInsets.all(Spacing.md),
      decoration: BoxDecoration(
        color: AppColors.primaryWash,
        borderRadius: BorderRadius.circular(Radii.md),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icone, size: 20, color: AppColors.primaryDark),
          const SizedBox(width: Spacing.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  titulo,
                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppColors.primaryDark),
                ),
                if (texto != null) ...[
                  const SizedBox(height: Spacing.xxs),
                  Text(texto, style: const TextStyle(fontSize: 13, color: AppColors.textPrimary)),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
