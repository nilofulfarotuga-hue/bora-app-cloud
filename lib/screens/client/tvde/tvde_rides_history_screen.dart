import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../config/app_colors.dart';
import '../../../config/app_spacing.dart';
import '../../../config/bora_tema.dart';
import '../../../models/tvde_fare_view.dart';
import '../../../models/tvde_ride.dart';
import '../../../stores/tvde_store.dart';
import '../../../widgets/tvde/recibo_pago.dart';
import '../../../widgets/tvde/recibo_viagem_sheet.dart';
import '../../../widgets/bora/bora.dart';
import '../../../widgets/tvde/tvde_roundtrip_driver_notice.dart';
import '../../../utils/euros.dart';
import '../../../utils/hora_lisboa.dart';

import '../../../l10n/tr.dart';

/// [17/10/2026 · cancelamento tardio] Valor à direita de cada linha. Numa
/// corrida cancelada é a taxa que o servidor REALMENTE cobrou ("Sem custo" se
/// 0) — antes mostrava a tarifa inteira, como se a corrida tivesse sido paga.
String valorNoHistorico(TvdeRide ride, {required int packageCents}) {
  // app-15-11: formato de Portugal ("7,00 €")
  if (ride.isCancelled) {
    return ride.cancelFeeCents > 0
        ? eurCents(ride.cancelFeeCents)
        : 'Sem custo'.tr;
  }
  return eurCents(
      TvdeFareView.of(ride, packageCents: packageCents).clientTotalCents);
}

/// TVDE — Histórico de corridas do passageiro.
class TvdeRidesHistoryScreen extends StatefulWidget {
  const TvdeRidesHistoryScreen({super.key});

  @override
  State<TvdeRidesHistoryScreen> createState() => _TvdeRidesHistoryScreenState();
}

class _TvdeRidesHistoryScreenState extends State<TvdeRidesHistoryScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<TvdeStore>().loadHistory();
    });
  }

  @override
  Widget build(BuildContext context) {
    final store = context.watch<TvdeStore>();
    final rides = store.history;
    final Widget body;
    if (rides.isNotEmpty) {
      body = RefreshIndicator(
        onRefresh: () => context.read<TvdeStore>().loadHistory(),
        child: ListView.separated(
          padding: const EdgeInsets.all(Spacing.lg),
          itemCount: rides.length,
          separatorBuilder: (_, __) => const SizedBox(height: Spacing.sm),
          itemBuilder: (_, i) => _RideTile(ride: rides[i]),
        ),
      );
    } else if (store.historyFailed) {
      body = _Erro(onRetry: () => context.read<TvdeStore>().loadHistory());
    } else if (!store.historyLoaded || store.historyLoading) {
      body = const Center(child: CircularProgressIndicator());
    } else {
      body = const _Empty();
    }
    // N2 (21/10/2026): com encomendas na lista o título diz as duas coisas;
    // só passageiros (todas as contas até hoje) = o título de sempre.
    final temEncomendas = rides.any((r) => r.isEncomenda);
    return Scaffold(
      appBar: BoraScreenAppBar(
          title: temEncomendas
              ? 'As minhas corridas e encomendas'.tr
              : 'As minhas corridas'.tr),
      body: body,
    );
  }
}

/// Cada linha lê o `paid_cents` do SEU vale: no histórico convivem pacotes de
/// preços diferentes (o preço é dinâmico por distância), por isso um valor
/// único para a lista toda mostraria o número errado nas linhas antigas.
class _RideTile extends StatefulWidget {
  const _RideTile({required this.ride});
  final TvdeRide ride;

  @override
  State<_RideTile> createState() => _RideTileState();
}

class _RideTileState extends State<_RideTile> {
  int packageCents = TvdeRoundtripPrice.fallbackCents;

  @override
  void initState() {
    super.initState();
    if (!widget.ride.isRoundtripLeg) return;
    TvdeRoundtripPrice.loadForRide(context.read<TvdeStore>(), widget.ride)
        .then((v) {
      if (mounted) setState(() => packageCents = v);
    });
  }

  @override
  Widget build(BuildContext context) {
    final ride = widget.ride;
    // Data sempre na hora de Lisboa, nunca no fuso do aparelho.
    final d = ride.createdAt == null ? null : horaLisboa(ride.createdAt!);
    final date = d == null
        ? ''
        : '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
    return Container(
      padding: const EdgeInsets.all(Spacing.md),
      decoration: BoxDecoration(
        color: context.tema.superficie,
        borderRadius: BorderRadius.circular(context.tema.raioMd + 2),
        border: Border.all(color: context.tema.divisor),
      ),
      child: Row(
        children: [
          CircleAvatar(
            backgroundColor: context.tema.marcaLavada,
            child: Icon(
              ride.isFinished
                  ? Icons.check
                  : (ride.isCancelled
                      ? Icons.close
                      : (ride.isEncomenda
                          ? Icons.inventory_2_outlined
                          : Icons.directions_car)),
              color: context.tema.marcaTexto,
              size: 20,
            ),
          ),
          const SizedBox(width: Spacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // N2 (21/10/2026): encomenda diz-se na própria linha (como em
                // "As minhas reservas"); passageiros: linha igual a antes.
                if (ride.isEncomenda)
                  Text('📦 Encomenda'.tr,
                      key: const Key('historico_etiqueta_encomenda'),
                      style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: AppColors.primaryDark)),
                Text(
                  '${ride.originLabel ?? 'Recolha'} → ${ride.destLabel ?? 'Destino'}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontWeight: FontWeight.w600,
                      color: context.tema.texto),
                ),
                const SizedBox(height: 2),
                Text('$date · ${ride.statusLabel}',
                    style: TextStyle(
                        fontSize: 12, color: context.tema.textoSuave)),
                // [22/09] A marca de pago fica no histórico: quem paga tem de
                // poder voltar atrás e ver que pagou, e em quê.
                if (ReciboPago.vale(ride)) ...[
                  const SizedBox(height: 4),
                  ReciboPago(ride: ride, compacto: true),
                ],
                // [Ficha legal · 23/09] Recibo com a taxa de intermediação.
                if (ride.isFinished)
                  InkWell(
                    onTap: () => abrirReciboViagem(context, ride.id, rideKind: ride.rideKind),
                    child: Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        Icon(Icons.receipt_long_outlined,
                            size: 14, color: context.tema.marcaTexto),
                        const SizedBox(width: 4),
                        Text('Recibo'.tr,
                            style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: context.tema.marcaTexto)),
                      ]),
                    ),
                  ),
              ],
            ),
          ),
          Text(valorNoHistorico(ride, packageCents: packageCents),
              style: TextStyle(
                  fontWeight: FontWeight.w700, color: context.tema.texto)),
        ],
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty();
  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.history, size: 56, color: context.tema.textoSuave),
          const SizedBox(height: Spacing.md),
          Text('Ainda não tens corridas.'.tr,
              style: TextStyle(color: context.tema.textoSecundario)),
        ],
      ),
    );
  }
}

class _Erro extends StatelessWidget {
  const _Erro({required this.onRetry});
  final VoidCallback onRetry;
  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(Spacing.lg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.wifi_off, size: 56, color: context.tema.textoSuave),
            const SizedBox(height: Spacing.md),
            Text('Não foi possível carregar as tuas corridas.'.tr,
                textAlign: TextAlign.center,
                style: TextStyle(color: context.tema.textoSecundario)),
            const SizedBox(height: Spacing.md),
            OutlinedButton(
              onPressed: onRetry,
              child: Text('Tentar de novo'.tr),
            ),
          ],
        ),
      ),
    );
  }
}
