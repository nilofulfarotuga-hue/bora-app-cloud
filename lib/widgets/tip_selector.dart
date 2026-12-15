import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../l10n/tr.dart';
import '../services/tip_service.dart';
import '../utils/euros.dart';

/// Reusable tip selector used at checkout (BR §4.5) and at the rating screen.
///
/// Presets: 1€, 2€, 3€, 5€, plus a free-text field.
/// Emits the selected amount in EUR cents via [onChanged].
///
/// Limite (missão erros-visitante-2026-12-15): o campo aceitava 999999 € e
/// mostrava "Total a pagar 1000009,67 €"; o servidor trava em
/// `tip_max_cents` (50 €). Agora o ecrã trava no MESMO valor, lido da mesma
/// chave ([TipService.maximoCents]), e diz qual é o máximo.
class TipSelector extends StatefulWidget {
  const TipSelector({
    super.key,
    required this.onChanged,
    this.initialCents = 0,
    this.enabled = true,
    this.lerMaximo,
  });

  final void Function(int cents) onChanged;
  final int initialCents;
  final bool enabled;

  /// De onde vem o máximo. Só os testes o trocam; em produção é
  /// [TipService.maximoCents] (a chave que o servidor lê).
  final Future<int> Function()? lerMaximo;

  @override
  State<TipSelector> createState() => _TipSelectorState();
}

class _TipSelectorState extends State<TipSelector> {
  static const _presets = <int>[100, 200, 300, 500]; // cents

  late int _selectedCents;
  late TextEditingController _customController;

  /// Máximo em cêntimos. Até o servidor responder, o valor por defeito dele.
  int _maxCents = TipService.maximoPorDefeitoCents;

  /// O cliente escreveu mais do que o máximo (o valor ficou no máximo).
  bool _acimaDoMaximo = false;

  @override
  void initState() {
    super.initState();
    _selectedCents = widget.initialCents;
    (widget.lerMaximo ?? TipService.maximoCents)().then((max) {
      if (!mounted || max <= 0) return;
      setState(() => _maxCents = max);
      // Uma gorjeta que já vinha acima do máximo desce ao máximo.
      if (_selectedCents > max) {
        _selectedCents = max;
        widget.onChanged(max);
      }
    });
    _customController = TextEditingController(
      text: _presets.contains(widget.initialCents) || widget.initialCents == 0
          ? ''
          : (widget.initialCents / 100).toStringAsFixed(2),
    );
  }

  @override
  void dispose() {
    _customController.dispose();
    super.dispose();
  }

  void _pickPreset(int cents) {
    setState(() {
      _selectedCents = cents;
      _acimaDoMaximo = false;
      _customController.clear();
    });
    widget.onChanged(cents);
  }

  void _onCustomChanged(String raw) {
    final normalized = raw.replaceAll(',', '.').trim();
    final parsed = double.tryParse(normalized);
    var cents = (parsed != null && parsed > 0) ? (parsed * 100).round() : 0;
    final acima = cents > _maxCents;
    if (acima) cents = _maxCents;
    setState(() {
      _selectedCents = cents;
      _acimaDoMaximo = acima;
    });
    widget.onChanged(cents);
  }

  String get _maximoTexto => eurCents(_maxCents).replaceAll(',00', '');

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Gorjeta (opcional)'.tr,
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final cents in _presets.where((c) => c <= _maxCents))
              ChoiceChip(
                label: Text('€${(cents / 100).toStringAsFixed(0)}'),
                selected: _selectedCents == cents,
                onSelected:
                    widget.enabled ? (_) => _pickPreset(cents) : null,
              ),
            ChoiceChip(
              label: Text('Sem gorjeta'.tr),
              selected: _selectedCents == 0,
              onSelected: widget.enabled ? (_) => _pickPreset(0) : null,
            ),
          ],
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _customController,
          enabled: widget.enabled,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [
            FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
          ],
          decoration: InputDecoration(
            labelText: 'Outro valor (€)'.tr,
            border: const OutlineInputBorder(),
            helperText: _acimaDoMaximo
                ? null
                : 'Máximo {0}'.trArgs([_maximoTexto]),
            errorText: _acimaDoMaximo
                ? 'A gorjeta máxima é {0}. Fica {0}.'.trArgs([_maximoTexto])
                : null,
            errorMaxLines: 2,
          ),
          onChanged: _onCustomChanged,
        ),
      ],
    );
  }
}
