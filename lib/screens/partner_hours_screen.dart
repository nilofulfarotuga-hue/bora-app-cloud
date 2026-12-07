import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../config/bora_tema.dart';
import '../config/app_spacing.dart';
import '../models/restaurant_model.dart';
import '../stores/restaurant_store.dart';
import '../utils/hora_lisboa.dart';
import '../widgets/bora/bora_primary_button.dart';
import '../widgets/bora/bora_screen_app_bar.dart';
import '../widgets/pausa_do_dia_editor.dart';
import '../services/interruptores_app.dart';
import '../widgets/partner/horarios_especiais_parceiro.dart';

import '../l10n/tr.dart';
class PartnerHoursScreen extends StatefulWidget {
  const PartnerHoursScreen({super.key, required this.restaurant});

  final RestaurantModel restaurant;

  @override
  State<PartnerHoursScreen> createState() => _PartnerHoursScreenState();
}

class _PartnerHoursScreenState extends State<PartnerHoursScreen> {
  late BusinessHours _hours;
  bool _saving = false;

  // Dias fechados (feriados/férias) — business_hours.special_dates.
  List<DateTime> _diasFechados = const [];
  bool _diasCarregados = false;
  bool _aGuardarDias = false;

  // nota-90 B21 (06/12/2026): com o interruptor ligado, a secção dos dias
  // fechados dá lugar a "Horários especiais e feriados" (fechado ou horário
  // diferente, com nome). Desligado, fica tudo como era.
  bool _especiais = InterruptoresApp.instance
      .ligadoAgora(InterruptoresApp.horariosEspeciais);

  static List<({int weekday, String label})> get _days => [
    (weekday: DateTime.monday, label: 'Segunda-feira'.tr),
    (weekday: DateTime.tuesday, label: 'Terça-feira'.tr),
    (weekday: DateTime.wednesday, label: 'Quarta-feira'.tr),
    (weekday: DateTime.thursday, label: 'Quinta-feira'.tr),
    (weekday: DateTime.friday, label: 'Sexta-feira'.tr),
    (weekday: DateTime.saturday, label: 'Sábado'.tr),
    (weekday: DateTime.sunday, label: 'Domingo'.tr),
  ];

  @override
  void initState() {
    super.initState();
    _hours = widget.restaurant.businessHours;
    _carregarDiasFechados();
    InterruptoresApp.instance
        .ligado(InterruptoresApp.horariosEspeciais)
        .then((v) {
      if (mounted && v != _especiais) setState(() => _especiais = v);
    });
  }

  Future<void> _carregarDiasFechados() async {
    final dias = await context
        .read<RestaurantStore>()
        .fetchDiasFechados(widget.restaurant.id);
    if (!mounted) return;
    // "Hoje" é o dia de Lisboa — o servidor lê os dias fechados por Lisboa.
    final hoje = horaLisboa(DateTime.now());
    final hojeSo = DateTime(hoje.year, hoje.month, hoje.day);
    setState(() {
      _diasFechados = dias.where((d) => !d.isBefore(hojeSo)).toList();
      _diasCarregados = true;
    });
  }

  Future<void> _guardarDias(List<DateTime> novos) async {
    if (_aGuardarDias) return;
    setState(() => _aGuardarDias = true);
    final ok = await context
        .read<RestaurantStore>()
        .guardarDiasFechados(widget.restaurant.id, novos);
    if (!mounted) return;
    setState(() {
      _aGuardarDias = false;
      if (ok) _diasFechados = (List<DateTime>.of(novos)..sort());
    });
    if (!ok) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(
              'Não foi possível guardar os dias fechados. Tenta de novo.'.tr)));
    }
  }

  Future<void> _adicionarDiaFechado() async {
    final hoje = horaLisboa(DateTime.now());
    final escolhido = await showDatePicker(
      context: context,
      initialDate: hoje,
      firstDate: DateTime(hoje.year, hoje.month, hoje.day),
      lastDate: hoje.add(const Duration(days: 365)),
      helpText: 'Dia em que a loja está fechada'.tr,
    );
    if (escolhido == null || !mounted) return;
    final d = DateTime(escolhido.year, escolhido.month, escolhido.day);
    if (_diasFechados.contains(d)) return;
    await _guardarDias([..._diasFechados, d]);
  }

  static String _dataPt(DateTime d) {
    const dias = ['seg', 'ter', 'qua', 'qui', 'sex', 'sáb', 'dom'];
    String dd(int n) => n.toString().padLeft(2, '0');
    return '${dias[d.weekday - 1]}, ${dd(d.day)}/${dd(d.month)}/${d.year}';
  }

  void _updateDay(int weekday, DayHours day) {
    setState(() => _hours = _hours.copyWithDay(weekday, day));
  }

  Future<void> _pickTime(
    BuildContext context,
    int weekday,
    bool isOpen,
  ) async {
    final current = _hours.dayFor(weekday);
    final initial = _parseTimeOfDay(isOpen ? current.open : current.close) ??
        const TimeOfDay(hour: 9, minute: 0);
    final picked = await showTimePicker(
      context: context,
      initialTime: initial,
      builder: (ctx, child) => MediaQuery(
        data: MediaQuery.of(ctx).copyWith(alwaysUse24HourFormat: true),
        child: child ?? const SizedBox.shrink(),
      ),
    );
    if (picked == null) return;
    final formatted = _formatTimeOfDay(picked);
    _updateDay(
      weekday,
      isOpen ? current.copyWith(open: formatted) : current.copyWith(close: formatted),
    );
  }

  void _copyMondayToWeekdays() {
    final mon = _hours.mon;
    setState(() {
      _hours = BusinessHours(
        mon: mon,
        tue: mon,
        wed: mon,
        thu: mon,
        fri: mon,
        sat: _hours.sat,
        sun: _hours.sun,
      );
    });
  }

  Future<void> _save() async {
    if (_saving) return;
    // Pausa fora do horário ou ao contrário não se grava (27/10/2026).
    for (final d in _days) {
      final erro = _hours.dayFor(d.weekday).erroPausa();
      if (erro != null) {
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('${d.label}: $erro')));
        return;
      }
    }
    setState(() => _saving = true);
    var ok = false;
    try {
      ok = await context
          .read<RestaurantStore>()
          .updateBusinessHours(widget.restaurant.id, _hours);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
    if (!mounted) return;
    if (!ok) {
      // 2026-10-03: antes dizia "guardados" mesmo quando falhava.
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text(
                'Não foi possível guardar os horários. Verifica a ligação e tenta de novo.'.tr)),
      );
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Horários guardados.'.tr)),
    );
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.tema.fundo,
      appBar: BoraScreenAppBar(title: 'Horários de funcionamento'.tr),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(Spacing.lg),
          children: [
            Text(
              'Define as horas de abertura e fecho. Os clientes só conseguem fazer pedidos dentro destas janelas.'.tr,
              style: TextStyle(color: context.tema.textoSecundario, fontSize: 13),
            ),
            const SizedBox(height: Spacing.lg),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: _copyMondayToWeekdays,
                icon: const Icon(Icons.copy_all_outlined, size: 18),
                label: Text('Copiar Seg para dias úteis'.tr),
              ),
            ),
            const SizedBox(height: Spacing.sm),
            for (final d in _days)
              _DayRow(
                label: d.label,
                hours: _hours.dayFor(d.weekday),
                onToggleClosed: (closed) => _updateDay(
                  d.weekday,
                  _hours.dayFor(d.weekday).copyWith(closed: closed),
                ),
                onTapOpen: () => _pickTime(context, d.weekday, true),
                onTapClose: () => _pickTime(context, d.weekday, false),
                onPausaChanged: (v) => _updateDay(d.weekday, v),
              ),
            const SizedBox(height: Spacing.xl),
            BoraPrimaryButton(
              label: 'Guardar'.tr,
              loading: _saving,
              onPressed: _saving ? null : _save,
            ),
            const SizedBox(height: Spacing.xl),
            if (_especiais)
              SeccaoHorariosEspeciais(
                restaurantId: widget.restaurant.id,
                horasIniciais: widget.restaurant.businessHours,
              )
            else ...[
            Text(
              'Dias fechados (feriados, férias)'.tr,
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 4),
            Text(
              'Nestes dias a loja aparece fechada o dia todo. Fica guardado logo.'.tr,
              style: TextStyle(color: context.tema.textoSecundario, fontSize: 13),
            ),
            const SizedBox(height: Spacing.sm),
            if (!_diasCarregados)
              const Padding(
                padding: EdgeInsets.all(8),
                child: LinearProgressIndicator(),
              )
            else
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final d in _diasFechados)
                    InputChip(
                      label: Text(_dataPt(d)),
                      onDeleted: _aGuardarDias
                          ? null
                          : () => _guardarDias(
                              _diasFechados.where((x) => x != d).toList()),
                    ),
                  ActionChip(
                    avatar: _aGuardarDias
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.add, size: 18),
                    label: Text('Adicionar dia'.tr),
                    onPressed: _aGuardarDias ? null : _adicionarDiaFechado,
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  static TimeOfDay? _parseTimeOfDay(String hhmm) {
    final parts = hhmm.split(':');
    if (parts.length != 2) return null;
    final h = int.tryParse(parts[0]);
    final m = int.tryParse(parts[1]);
    if (h == null || m == null) return null;
    return TimeOfDay(hour: h, minute: m);
  }

  static String _formatTimeOfDay(TimeOfDay t) {
    final h = t.hour.toString().padLeft(2, '0');
    final m = t.minute.toString().padLeft(2, '0');
    return '$h:$m';
  }
}

class _DayRow extends StatelessWidget {
  const _DayRow({
    required this.label,
    required this.hours,
    required this.onToggleClosed,
    required this.onTapOpen,
    required this.onTapClose,
    required this.onPausaChanged,
  });

  final String label;
  final DayHours hours;
  final ValueChanged<bool> onToggleClosed;
  final VoidCallback onTapOpen;
  final VoidCallback onTapClose;
  final ValueChanged<DayHours> onPausaChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: context.tema.superficie,
        borderRadius: BorderRadius.circular(context.tema.raioMd),
        border: Border.all(color: context.tema.divisor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                flex: 3,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: context.tema.texto,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      hours.closed ? 'Fechado'.tr : '${hours.open} – ${hours.close}',
                      style: TextStyle(
                        fontSize: 12,
                        color: hours.closed
                            ? Colors.red.shade400
                            : context.tema.textoSecundario,
                      ),
                    ),
                  ],
                ),
              ),
              if (!hours.closed) ...[
                _TimePill(value: hours.open, onTap: onTapOpen),
                const SizedBox(width: 6),
                Text('–', style: TextStyle(color: context.tema.textoSecundario)),
                const SizedBox(width: 6),
                _TimePill(value: hours.close, onTap: onTapClose),
                const SizedBox(width: 10),
              ],
              Switch(
                value: !hours.closed,
                onChanged: (open) => onToggleClosed(!open),
                activeColor: context.tema.acao,
              ),
            ],
          ),
          if (!hours.closed)
            PausaDoDiaEditor(day: hours, onChanged: onPausaChanged),
        ],
      ),
    );
  }
}

class _TimePill extends StatelessWidget {
  const _TimePill({required this.value, required this.onTap});

  final String value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(context.tema.raioSm),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: context.tema.marca.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(context.tema.raioSm),
          border: Border.all(color: context.tema.marca.withValues(alpha: 0.25)),
        ),
        child: Text(
          value,
          style: TextStyle(
            fontWeight: FontWeight.w700,
            color: context.tema.marcaTexto,
          ),
        ),
      ),
    );
  }
}
