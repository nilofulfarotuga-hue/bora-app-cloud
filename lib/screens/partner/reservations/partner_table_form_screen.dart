import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../config/bora_tema.dart';
import '../../../models/restaurant_table.dart';
import '../../../widgets/bora/bora_screen_app_bar.dart';
import '../../../stores/partner_reservas_store.dart';

import '../../../l10n/tr.dart';
/// Reservas PRO F4 — form add/edit mesa.
///
/// Modo dual via constructor `existing`:
///   - existing == null → ADD (cria nova mesa via partner_add_table)
///   - existing != null → EDIT (UPDATE direct campos editáveis)
class PartnerTableFormScreen extends StatefulWidget {
  const PartnerTableFormScreen({
    super.key,
    required this.restaurantId,
    this.floorPlanId,
    this.existing,
  });

  final String restaurantId;
  final String? floorPlanId;
  final RestaurantTable? existing;

  bool get isEdit => existing != null;

  @override
  State<PartnerTableFormScreen> createState() =>
      _PartnerTableFormScreenState();
}

class _PartnerTableFormScreenState extends State<PartnerTableFormScreen> {
  final _numeroCtrl = TextEditingController();
  final _notesCtrl = TextEditingController();
  int _capacity = 4;
  String _zona = 'interior';
  String _shape = 'rectangle';
  bool _submitting = false;

  static const _zonas = <String, String>{
    'interior': 'Interior',
    'esplanada': 'Esplanada',
    'balcao': 'Balcão',
    'privado': 'Privado',
  };

  static const _shapes = <String, String>{
    'rectangle': 'Rectangular',
    'square': 'Quadrada',
    'circle': 'Redonda',
  };

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    if (e != null) {
      _numeroCtrl.text = e.numero;
      _capacity = e.capacity;
      _zona = e.zona;
      _shape = e.shape;
      _notesCtrl.text = e.notes ?? '';
    }
  }

  @override
  void dispose() {
    _numeroCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  Future<void> _onSubmit() async {
    if (_submitting) return;
    final numero = _numeroCtrl.text.trim();
    if (numero.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Número da mesa é obrigatório.'.tr)),
      );
      return;
    }
    setState(() => _submitting = true);
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    try {
      final store = context.read<PartnerReservasStore>();
      final notes = _notesCtrl.text.trim();
      if (widget.isEdit) {
        await store.updateTable(
          tableId: widget.existing!.id,
          numero: numero,
          capacity: _capacity,
          zona: _zona,
          shape: _shape,
          notes: notes,
        );
      } else {
        await store.addTable(
          restaurantId: widget.restaurantId,
          numero: numero,
          capacity: _capacity,
          zona: _zona,
          floorPlanId: widget.floorPlanId,
          shape: _shape,
          notes: notes.isEmpty ? null : notes,
        );
      }
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(
          content: Text(widget.isEdit ? 'Mesa actualizada.'.tr : 'Mesa criada.'.tr),
          backgroundColor: context.tema.marca,
        ),
      );
      navigator.pop(true);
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
      appBar: BoraScreenAppBar(
        title: widget.isEdit ? 'Editar mesa'.tr : 'Adicionar mesa'.tr,
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: Card(
                  elevation: 1,
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        TextField(
                          controller: _numeroCtrl,
                          maxLength: 20,
                          decoration: InputDecoration(
                            labelText: 'Número / Identificação'.tr,
                            hintText: 'Ex: 12, A1, T-3'.tr,
                            border: OutlineInputBorder(),
                          ),
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                'Capacidade'.tr,
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: context.tema.texto,
                                ),
                              ),
                            ),
                            IconButton(
                              tooltip: 'Menos lugares'.tr,
                              onPressed: _capacity > 1
                                  ? () => setState(() => _capacity--)
                                  : null,
                              icon: const Icon(Icons.remove_circle_outline),
                            ),
                            SizedBox(
                              width: 40,
                              child: Text(
                                '$_capacity',
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            IconButton(
                              tooltip: 'Mais lugares'.tr,
                              onPressed: _capacity < 30
                                  ? () => setState(() => _capacity++)
                                  : null,
                              icon: const Icon(Icons.add_circle_outline),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        DropdownButtonFormField<String>(
                          initialValue: _zona,
                          decoration: InputDecoration(
                            labelText: 'Zona'.tr,
                            border: OutlineInputBorder(),
                          ),
                          items: [
                            for (final entry in _zonas.entries)
                              DropdownMenuItem(
                                value: entry.key,
                                child: Text(entry.value.tr),
                              ),
                          ],
                          onChanged: (v) {
                            if (v != null) setState(() => _zona = v);
                          },
                        ),
                        const SizedBox(height: 12),
                        DropdownButtonFormField<String>(
                          initialValue: _shape,
                          decoration: InputDecoration(
                            labelText: 'Forma'.tr,
                            border: OutlineInputBorder(),
                          ),
                          items: [
                            for (final entry in _shapes.entries)
                              DropdownMenuItem(
                                value: entry.key,
                                child: Text(entry.value.tr),
                              ),
                          ],
                          onChanged: (v) {
                            if (v != null) setState(() => _shape = v);
                          },
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          controller: _notesCtrl,
                          maxLength: 200,
                          maxLines: 2,
                          decoration: InputDecoration(
                            labelText: 'Notas (opcional)'.tr,
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ],
                    ),
                  ),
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
                      : Icon(widget.isEdit ? Icons.save : Icons.add),
                  label: Text(
                    widget.isEdit ? 'Guardar'.tr : 'Adicionar mesa'.tr,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
