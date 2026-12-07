import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../config/bora_tema.dart';
import '../../../models/restaurant_table.dart';
import '../../../widgets/bora/bora_screen_app_bar.dart';
import '../../../stores/partner_reservas_store.dart';

import '../../../l10n/tr.dart';
/// Reservas PRO F4 — walk-in rápido (Toast TablesReady-like).
///
/// Form mínimo: pessoas → mesa filtrada por capacidade → nome opcional.
/// Submit chama `partner_seat_walk_in` que cria reservation status=arrived.
class PartnerWalkInScreen extends StatefulWidget {
  const PartnerWalkInScreen({super.key, required this.restaurantId});

  final String restaurantId;

  @override
  State<PartnerWalkInScreen> createState() => _PartnerWalkInScreenState();
}

class _PartnerWalkInScreenState extends State<PartnerWalkInScreen> {
  int _party = 2;
  RestaurantTable? _selectedTable;
  final _nameCtrl = TextEditingController(text: 'Walk-in'.tr);
  final _phoneCtrl = TextEditingController();
  bool _submitting = false;
  Future<List<RestaurantTable>>? _tablesFuture;

  @override
  void initState() {
    super.initState();
    _tablesFuture = context
        .read<PartnerReservasStore>()
        .fetchTables(restaurantId: widget.restaurantId);
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    super.dispose();
  }

  Future<void> _showLargePartyDialog() async {
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Grupos grandes'.tr),
        content: Text(
          'Para grupos com mais de 12 pessoas, combina mesas no editor da planta antes de sentar.'.tr,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }

  Future<void> _onSubmit() async {
    if (_submitting) return;
    if (_selectedTable == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Escolhe uma mesa.'.tr)),
      );
      return;
    }
    setState(() => _submitting = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await context.read<PartnerReservasStore>().seatWalkIn(
            restaurantId: widget.restaurantId,
            party: _party,
            tableId: _selectedTable!.id,
            clientName: _nameCtrl.text.trim().isEmpty
                ? 'Walk-in'
                : _nameCtrl.text.trim(),
            clientPhone:
                _phoneCtrl.text.trim().isEmpty ? null : _phoneCtrl.text.trim(),
          );
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(
          content:
              Text('Sentado na mesa {0}.'.trArgs([_selectedTable!.numero])),
          backgroundColor: context.tema.marca,
        ),
      );
      Navigator.pop(context);
    } catch (e) {
      if (!mounted) return;
      messenger.showSnackBar(SnackBar(
        content: Text(e.toString().replaceFirst('Exception: ', '')),
        backgroundColor: context.tema.erroVivo,
      ));
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.tema.fundo,
      appBar: BoraScreenAppBar(title: 'Walk-in'.tr),
      body: SafeArea(
        child: FutureBuilder<List<RestaurantTable>>(
          future: _tablesFuture,
          builder: (context, snap) {
            if (snap.connectionState != ConnectionState.done) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snap.hasError) {
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(
                    snap.error.toString().replaceFirst('Exception: '.tr, ''),
                    textAlign: TextAlign.center,
                  ),
                ),
              );
            }
            final tables = snap.data ?? const <RestaurantTable>[];
            final eligible =
                tables.where((t) => t.capacity >= _party).toList();
            // Auto-deselect se selectedTable já não cabe.
            if (_selectedTable != null &&
                !eligible.contains(_selectedTable)) {
              _selectedTable = null;
            }
            if (tables.isEmpty) {
              return _emptyTablesState();
            }
            return Column(
              children: [
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Card(
                          elevation: 1,
                          child: Padding(
                            padding: const EdgeInsets.all(14),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Pessoas'.tr,
                                  style: TextStyle(
                                    fontWeight: FontWeight.w700,
                                    color: context.tema.texto,
                                  ),
                                ),
                                const SizedBox(height: 8),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 8,
                                  children: [
                                    for (var i = 1; i <= 12; i++)
                                      ChoiceChip(
                                        label: Text('$i'),
                                        selected: _party == i,
                                        selectedColor: context.tema.marca,
                                        labelStyle: TextStyle(
                                          color: _party == i
                                              ? context.tema.sobreMarca
                                              : context.tema.texto,
                                          fontWeight: FontWeight.w600,
                                        ),
                                        onSelected: (_) =>
                                            setState(() => _party = i),
                                      ),
                                    ActionChip(
                                      label: const Text('13+'),
                                      onPressed: _showLargePartyDialog,
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        Card(
                          elevation: 1,
                          child: Padding(
                            padding: const EdgeInsets.all(14),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Mesa'.tr,
                                  style: TextStyle(
                                    fontWeight: FontWeight.w700,
                                    color: context.tema.texto,
                                  ),
                                ),
                                const SizedBox(height: 8),
                                if (eligible.isEmpty)
                                  Padding(
                                    padding: EdgeInsets.symmetric(vertical: 8),
                                    child: Text(
                                      'Sem mesas com capacidade suficiente.'.tr,
                                      style: TextStyle(
                                        color: context.tema.textoSecundario,
                                      ),
                                    ),
                                  )
                                else
                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 8,
                                    children: [
                                      for (final t in eligible)
                                        ChoiceChip(
                                          label: Text(
                                              'Mesa {0} ({1})'.trArgs([t.numero, t.capacity])),
                                          selected: _selectedTable?.id == t.id,
                                          selectedColor: context.tema.marca,
                                          labelStyle: TextStyle(
                                            color: _selectedTable?.id == t.id
                                                ? context.tema.sobreMarca
                                                : context.tema.texto,
                                            fontWeight: FontWeight.w600,
                                          ),
                                          onSelected: (_) => setState(
                                              () => _selectedTable = t),
                                        ),
                                    ],
                                  ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        Card(
                          elevation: 1,
                          child: Padding(
                            padding: const EdgeInsets.all(14),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Identificação (opcional)'.tr,
                                  style: TextStyle(
                                    fontWeight: FontWeight.w700,
                                    color: context.tema.texto,
                                  ),
                                ),
                                const SizedBox(height: 8),
                                TextField(
                                  controller: _nameCtrl,
                                  decoration: InputDecoration(
                                    labelText: 'Nome'.tr,
                                    border: OutlineInputBorder(),
                                  ),
                                ),
                                const SizedBox(height: 12),
                                TextField(
                                  controller: _phoneCtrl,
                                  keyboardType: TextInputType.phone,
                                  decoration: InputDecoration(
                                    labelText: 'Telefone'.tr,
                                    border: OutlineInputBorder(),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                SafeArea(
                  top: false,
                  minimum: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                  child: SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: _submitting ? null : _onSubmit,
                      style: FilledButton.styleFrom(
                        backgroundColor: context.tema.acao,
                        foregroundColor: context.tema.sobreAcao,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                      ),
                      icon: _submitting
                          ? SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: context.tema.sobreAcao,
                              ),
                            )
                          : const Icon(Icons.directions_walk),
                      label: Text(
                        'Sentar agora'.tr,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _emptyTablesState() {
    return Center(
      child: Padding(
        padding: EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.table_restaurant_outlined,
                size: 64, color: context.tema.pedra500),
            SizedBox(height: 16),
            Text(
              'Sem mesas configuradas'.tr,
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w700,
              ),
            ),
            SizedBox(height: 6),
            Text(
              'Configura primeiro a planta da sala.'.tr,
              style: TextStyle(color: context.tema.textoSecundario),
            ),
          ],
        ),
      ),
    );
  }
}
