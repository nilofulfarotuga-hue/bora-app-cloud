import 'dart:async';

import 'package:flutter/material.dart';

import '../../config/app_colors.dart';
import '../../l10n/tr.dart';
import '../../models/pedido_a_espera_model.dart';
import '../../services/interruptores_app.dart';
import '../../services/pedidos_a_espera_service.dart';
import '../../widgets/bora/bora_screen_app_bar.dart';

/// nota-90 B26 (06/12/2026) — Pedidos à espera.
///
/// Lista dos pedidos perto que estão à procura de estafeta (ganho em número
/// grande, distância, paragens) e o botão "Fico com este". Quem decide é o
/// servidor (`estafeta_fico_com_este`, com trinco): se dois estafetas carregarem
/// ao mesmo tempo, só um fica; o outro vê "Outro estafeta ficou com este pedido
/// primeiro". Um pedido que o despacho está a oferecer a outro estafeta aparece
/// no fim, sem botão, até a oferta acabar.
/// Interruptor `feature_pedidos_a_espera` (nasce desligado).
class PedidosAEsperaScreen extends StatefulWidget {
  const PedidosAEsperaScreen({
    super.key,
    this.service,
    this.aoFicar,
    this.recarregarCada = const Duration(seconds: 20),
  });

  final PedidosAEsperaService? service;

  /// Chamado depois de o estafeta ficar com um pedido (o ecrã de casa recarrega
  /// os pedidos para ele aparecer logo na lista de trabalho).
  final Future<void> Function(String orderId)? aoFicar;

  /// De quanto em quanto tempo a lista se atualiza sozinha (null = nunca).
  final Duration? recarregarCada;

  @override
  State<PedidosAEsperaScreen> createState() => _PedidosAEsperaScreenState();
}

class _PedidosAEsperaScreenState extends State<PedidosAEsperaScreen> {
  late final PedidosAEsperaService _service = widget.service ?? PedidosAEsperaService();
  ListaPedidosAEspera? _lista;
  String? _aFicar;
  Timer? _relogio;

  @override
  void initState() {
    super.initState();
    _carregar();
    final cada = widget.recarregarCada;
    if (cada != null) {
      _relogio = Timer.periodic(cada, (_) {
        if (_aFicar == null) _carregar();
      });
    }
  }

  @override
  void dispose() {
    _relogio?.cancel();
    super.dispose();
  }

  Future<void> _carregar() async {
    final l = await _service.listar();
    if (mounted) setState(() => _lista = l);
  }

  Future<void> _ficar(PedidoAEspera p) async {
    if (_aFicar != null) return;
    setState(() => _aFicar = p.orderId);
    final r = await _service.ficoComEste(p.orderId);
    if (!mounted) return;
    setState(() => _aFicar = null);
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(
      key: const Key('pedidos_espera_resultado'),
      content: Text(r.mensagem, style: const TextStyle(fontSize: 16)),
      backgroundColor: r.ok ? AppColors.primary : null,
    ));
    if (r.ok) {
      await widget.aoFicar?.call(p.orderId);
      if (mounted) Navigator.of(context).maybePop(p.orderId);
      return;
    }
    await _carregar();
  }

  @override
  Widget build(BuildContext context) {
    final lista = _lista;
    final aviso = lista?.aviso;
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: BoraScreenAppBar(title: 'Pedidos à espera'.tr),
      body: lista == null
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _carregar,
              child: ListView(
                key: const Key('pedidos_espera_lista'),
                padding: EdgeInsets.fromLTRB(
                    16, 12, 16, 16 + MediaQuery.of(context).viewPadding.bottom),
                children: [
                  if (aviso != null)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 8),
                      child: Text(aviso,
                          key: const Key('pedidos_espera_aviso'),
                          textAlign: TextAlign.center,
                          style: const TextStyle(fontSize: 17, height: 1.35)),
                    )
                  else ...[
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(
                        'Pedidos a procurar estafeta até {0} de ti. Quem carregar primeiro fica com o pedido.'
                            .trArgs([kmEstafeta(lista.raioKm)]),
                        style: const TextStyle(fontSize: 15, color: AppColors.textSecondary),
                      ),
                    ),
                    for (final p in lista.pedidos)
                      _CartaoPedido(
                        pedido: p,
                        aFicar: _aFicar == p.orderId,
                        bloqueado: _aFicar != null,
                        aoCarregar: () => _ficar(p),
                      ),
                  ],
                ],
              ),
            ),
    );
  }
}

class _CartaoPedido extends StatelessWidget {
  const _CartaoPedido({
    required this.pedido,
    required this.aFicar,
    required this.bloqueado,
    required this.aoCarregar,
  });

  final PedidoAEspera pedido;
  final bool aFicar;
  final bool bloqueado;
  final VoidCallback aoCarregar;

  @override
  Widget build(BuildContext context) {
    final p = pedido;
    final detalhe = <String>[
      '${kmEstafeta(p.kmAteRecolha)} ${'até à recolha'.tr}',
      '${kmEstafeta(p.kmEntrega)} ${'de entrega'.tr}',
      p.paragensTexto,
    ].join(' · ');
    return Card(
      key: Key('pedido_espera_${p.orderId}'),
      margin: const EdgeInsets.only(bottom: 12),
      elevation: 1,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(p.loja,
                          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                      if ((p.recolha ?? '').isNotEmpty || (p.entregaZona ?? '').isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Text(
                            [
                              if ((p.recolha ?? '').isNotEmpty) p.recolha!,
                              if ((p.entregaZona ?? '').isNotEmpty) p.entregaZona!,
                            ].join(' → '),
                            style: const TextStyle(fontSize: 15, color: AppColors.textSecondary),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Semantics(
                  label: 'Ganhas {0}'.trArgs([eurosEstafeta(p.ganhoTotal)]),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(eurosEstafeta(p.ganhoTotal),
                          key: Key('pedido_espera_ganho_${p.orderId}'),
                          style: const TextStyle(
                              fontSize: 28, fontWeight: FontWeight.w800, color: AppColors.primary)),
                      if (p.gorjeta > 0)
                        Text('com {0} de gorjeta'.trArgs([eurosEstafeta(p.gorjeta)]),
                            style: const TextStyle(fontSize: 13, color: AppColors.textSecondary)),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(detalhe,
                key: Key('pedido_espera_detalhe_${p.orderId}'),
                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
            const SizedBox(height: 4),
            Text(
              [
                p.esperaTexto,
                if (p.precisaCarro) 'precisa de carro'.tr,
              ].join(' · '),
              style: const TextStyle(fontSize: 14, color: AppColors.textSecondary),
            ),
            const SizedBox(height: 12),
            if (p.oferecidoAOutro)
              Text(
                'A ser oferecido a outro estafeta. Se ninguém aceitar, fica livre daqui a {0} s.'
                    .trArgs([p.ofertaFaltamSeg ?? 30]),
                key: Key('pedido_espera_oferecido_${p.orderId}'),
                style: const TextStyle(fontSize: 15, fontStyle: FontStyle.italic),
              )
            else if (!p.podeFicar)
              Text('Já tens pedidos que chegue. Acaba uma entrega primeiro.'.tr,
                  style: const TextStyle(fontSize: 15, fontStyle: FontStyle.italic))
            else
              SizedBox(
                width: double.infinity,
                height: 52,
                child: FilledButton(
                  key: Key('pedido_espera_fico_${p.orderId}'),
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  onPressed: bloqueado ? null : aoCarregar,
                  child: aFicar
                      ? const SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white))
                      : Text('Fico com este'.tr,
                          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Atalho no cartão do topo do ecrã do estafeta (ao lado de "Onde há mais
/// pedidos"). Some com `feature_pedidos_a_espera` desligado.
class BotaoPedidosAEspera extends StatefulWidget {
  const BotaoPedidosAEspera({super.key, this.aoFicar});

  final Future<void> Function(String orderId)? aoFicar;

  @override
  State<BotaoPedidosAEspera> createState() => _BotaoPedidosAEsperaState();
}

class _BotaoPedidosAEsperaState extends State<BotaoPedidosAEspera> {
  bool _ligado = InterruptoresApp.instance.ligadoAgora(InterruptoresApp.pedidosAEspera);

  @override
  void initState() {
    super.initState();
    InterruptoresApp.instance.ligado(InterruptoresApp.pedidosAEspera).then((v) {
      if (mounted && v != _ligado) setState(() => _ligado = v);
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!_ligado) return const SizedBox.shrink();
    return InkWell(
      key: const Key('btn_pedidos_a_espera'),
      onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
          builder: (_) => PedidosAEsperaScreen(aoFicar: widget.aoFicar))),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            const Icon(Icons.pending_actions_outlined, color: AppColors.primary, size: 22),
            const SizedBox(width: 8),
            Expanded(
              child: Text('Pedidos à espera'.tr,
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
            ),
            const Icon(Icons.chevron_right),
          ],
        ),
      ),
    );
  }
}
