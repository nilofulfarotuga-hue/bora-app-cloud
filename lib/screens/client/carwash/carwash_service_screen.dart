import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../config/bora_tema.dart';
import '../../../config/app_spacing.dart';
import '../../../models/carwash_models.dart';
import '../../../stores/carwash_store.dart';
import '../../../utils/euros.dart';
import 'carwash_request_screen.dart';
import 'carwash_tracking_screen.dart';

import '../../../l10n/tr.dart';

/// LAVAGEM AUTO — passo 1: escolher o serviço.
/// Dois cartões grandes com o preço final. Sem taxas por cima.
class CarwashServiceScreen extends StatefulWidget {
  const CarwashServiceScreen({super.key});

  @override
  State<CarwashServiceScreen> createState() => _CarwashServiceScreenState();
}

class _CarwashServiceScreenState extends State<CarwashServiceScreen> {
  Map<CarwashServiceType, CarwashQuote> _quotes = const {};
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final store = context.read<CarwashStore>();
    await store.refreshSettings();
    await store.loadMyBookings();
    final q = await store.quoteAll();
    if (!mounted) return;
    setState(() {
      _quotes = q;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final store = context.watch<CarwashStore>();
    final ativos = store.activeBookings;

    return Scaffold(
      backgroundColor: context.tema.fundo,
      appBar: AppBar(
        title: Text('Lavagem Auto'.tr),
        backgroundColor: context.tema.barraTopo,
        foregroundColor: context.tema.sobreBarraTopo,
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.all(Spacing.lg),
                children: [
                  if (ativos.isNotEmpty) ...[
                    _AtivoCard(booking: ativos.first),
                    const SizedBox(height: Spacing.xl),
                  ],
                  Text(
                    'Vamos buscar o carro e entregamos lavado.'.tr,
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: context.tema.texto,
                    ),
                  ),
                  const SizedBox(height: Spacing.xs),
                  Text(
                    'Escolha o serviço. O preço já inclui a recolha e a entrega.'.tr,
                    style: TextStyle(color: context.tema.textoSecundario),
                  ),
                  const SizedBox(height: Spacing.lg),
                  for (final t in store.availableServices)
                    Padding(
                      padding: const EdgeInsets.only(bottom: Spacing.md),
                      child: _ServicoCard(
                        type: t,
                        quote: _quotes[t],
                        onTap: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => CarwashRequestScreen(
                              serviceType: t,
                              quote: _quotes[t],
                            ),
                          ),
                        ),
                      ),
                    ),
                  const SizedBox(height: Spacing.lg),
                  if (store.pastBookings.isNotEmpty) ...[
                    Text('Lavagens anteriores'.tr,
                        style: TextStyle(
                            fontWeight: FontWeight.w700,
                            color: context.tema.texto)),
                    const SizedBox(height: Spacing.sm),
                    for (final b in store.pastBookings.take(5))
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(Icons.local_car_wash,
                            color: context.tema.textoSuave),
                        title: Text('${b.serviceType.label} · ${b.plate}'),
                        subtitle: Text(
                          // app-15-11: "12,50 €"
                          '${b.status.clientLabel} · ${eur(b.totalEur)}',
                        ),
                        // "Marcar de novo" (04/10): mesmo serviço e carro.
                        trailing: store.availableServices
                                    .contains(b.serviceType) &&
                                _quotes[b.serviceType] != null
                            ? TextButton(
                                onPressed: () => Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) => CarwashRequestScreen(
                                      serviceType: b.serviceType,
                                      quote: _quotes[b.serviceType],
                                      repeatOf: b,
                                    ),
                                  ),
                                ),
                                child: Text('Marcar de novo'.tr),
                              )
                            : null,
                        onTap: () {
                          context.read<CarwashStore>().trackBooking(b);
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                                builder: (_) => const CarwashTrackingScreen()),
                          );
                        },
                      ),
                  ],
                ],
              ),
            ),
    );
  }
}

class _ServicoCard extends StatelessWidget {
  const _ServicoCard({required this.type, required this.quote, required this.onTap});

  final CarwashServiceType type;
  final CarwashQuote? quote;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final preco = quote == null
        ? '—'
        : '${quote!.totalEur.toStringAsFixed(0)} €';
    return InkWell(
      onTap: quote == null ? null : onTap,
      borderRadius: BorderRadius.circular(context.tema.raioLg),
      child: Container(
        padding: const EdgeInsets.all(Spacing.lg),
        decoration: BoxDecoration(
          color: context.tema.superficie,
          borderRadius: BorderRadius.circular(context.tema.raioLg),
          border: Border.all(color: context.tema.divisor),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    type.label,
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      color: context.tema.texto,
                    ),
                  ),
                ),
                Text(
                  preco,
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                    color: context.tema.marcaTexto,
                  ),
                ),
              ],
            ),
            const SizedBox(height: Spacing.sm),
            Text(
              type.description,
              style: TextStyle(
                color: context.tema.textoSecundario,
                height: 1.35,
              ),
            ),
            if (quote != null) ...[
              const SizedBox(height: Spacing.sm),
              Row(
                children: [
                  Icon(Icons.schedule, size: 15, color: context.tema.textoSuave),
                  const SizedBox(width: 4),
                  Text('cerca de {0} min'.trArgs([quote!.durationMin]),
                      style: TextStyle(
                          fontSize: 12, color: context.tema.textoSuave)),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _AtivoCard extends StatelessWidget {
  const _AtivoCard({required this.booking});
  final CarwashBooking booking;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: () {
        context.read<CarwashStore>().trackBooking(booking);
        Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => const CarwashTrackingScreen()),
        );
      },
      borderRadius: BorderRadius.circular(context.tema.raioLg),
      child: Container(
        padding: const EdgeInsets.all(Spacing.lg),
        decoration: BoxDecoration(
          color: context.tema.marcaLavada,
          borderRadius: BorderRadius.circular(context.tema.raioLg),
          border: Border.all(color: context.tema.marca.withValues(alpha: 0.35)),
        ),
        child: Row(
          children: [
            Icon(Icons.local_car_wash, color: context.tema.marcaTexto),
            const SizedBox(width: Spacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    booking.status.clientLabel,
                    style: TextStyle(
                        fontWeight: FontWeight.w800,
                        color: context.tema.texto),
                  ),
                  Text('${booking.serviceType.label} · ${booking.plate}',
                      style: TextStyle(
                          fontSize: 12, color: context.tema.textoSecundario)),
                ],
              ),
            ),
            Icon(Icons.chevron_right, color: context.tema.textoSuave),
          ],
        ),
      ),
    );
  }
}
