import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/app_colors.dart';
import '../../config/app_spacing.dart';
import '../../l10n/tr.dart';
import '../../models/restaurant_model.dart';
import '../../services/agendar_pedido.dart' show diaComData;
import '../../services/horarios_especiais.dart';
import '../../stores/restaurant_store.dart';
import '../../utils/hora_lisboa.dart';

/// HORÁRIOS ESPECIAIS E FERIADOS (nota-90 B21, 06/12/2026) — a secção do
/// parceiro em "Horários de funcionamento": os dias especiais marcados (com
/// nome e horas), "Adicionar dia" (fechado o dia todo ou horário diferente)
/// e um toque para fechar no próximo feriado (Natal, passagem de ano, Dia da
/// Cidade da Guarda…). Cada dia grava logo no servidor
/// (`partner_dia_especial`). Só aparece com `feature_horarios_especiais`
/// ligado — quem decide é o ecrã que a mostra.
class SeccaoHorariosEspeciais extends StatefulWidget {
  const SeccaoHorariosEspeciais({
    super.key,
    required this.restaurantId,
    this.horasIniciais,
  });

  final String restaurantId;

  /// O horário que já se tem (para o primeiro desenho); depois lê-se do
  /// servidor.
  final BusinessHours? horasIniciais;

  @override
  State<SeccaoHorariosEspeciais> createState() =>
      _SeccaoHorariosEspeciaisState();
}

class _SeccaoHorariosEspeciaisState extends State<SeccaoHorariosEspeciais> {
  BusinessHours? _horas;
  bool _aGuardar = false;

  @override
  void initState() {
    super.initState();
    _horas = widget.horasIniciais;
    _carregar();
  }

  Future<void> _carregar() async {
    final h = await context
        .read<RestaurantStore>()
        .fetchHorarioCompleto(widget.restaurantId);
    if (!mounted || h == null) return;
    setState(() => _horas = h);
  }

  Future<void> _guardar({
    required DateTime data,
    bool fechado = true,
    String? abre,
    String? fecha,
    String? nome,
    bool apagar = false,
  }) async {
    if (_aGuardar) return;
    setState(() => _aGuardar = true);
    final erro = await context.read<RestaurantStore>().guardarDiaEspecial(
          widget.restaurantId,
          data: data,
          fechado: fechado,
          abre: abre,
          fecha: fecha,
          nome: nome,
          apagar: apagar,
        );
    if (!mounted) return;
    setState(() => _aGuardar = false);
    if (erro != null) {
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(erroServidorDiaEspecial(erro))));
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(apagar ? 'Dia especial apagado.'.tr : 'Dia especial guardado.'.tr)));
    await _carregar();
  }

  Future<void> _abrirFolha({DateTime? data, String? nome}) async {
    final r = await showModalBottomSheet<_DiaEscolhido>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _FolhaDiaEspecial(dataInicial: data, nomeInicial: nome),
    );
    if (r == null || !mounted) return;
    await _guardar(
        data: r.data,
        fechado: r.fechado,
        abre: r.abre,
        fecha: r.fecha,
        nome: r.nome);
  }

  @override
  Widget build(BuildContext context) {
    final agora = DateTime.now();
    final horas = _horas;
    final dias = horas == null
        ? const <DiaEspecial>[]
        : diasEspeciaisDesde(horas, agora);
    final marcados = {for (final d in dias) d.chave};
    final sugestoes = feriadosSugeridos(agora)
        .where((f) => !marcados.contains(chaveDia(f.data)))
        .take(4)
        .toList();
    return Column(
      key: const Key('seccao-horarios-especiais'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Horários especiais e feriados'.tr,
          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 4),
        Text(
          'Marca os dias em que fechas ou tens outro horário. Os clientes veem o aviso na loja e no agendamento. Fica guardado logo.'.tr,
          style: const TextStyle(color: AppColors.textSecondary, fontSize: 13),
        ),
        const SizedBox(height: Spacing.sm),
        if (horas == null)
          const Padding(
            padding: EdgeInsets.all(8),
            child: LinearProgressIndicator(),
          ),
        for (final d in dias)
          Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppColors.divider),
            ),
            child: Row(
              children: [
                Icon(d.fechado ? Icons.event_busy : Icons.event_note,
                    color: AppColors.primary, size: 20),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        d.nome == null
                            ? diaComData(d.data)
                            : '${diaComData(d.data)} · ${d.nome!.tr}',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      Text(
                        d.fechado
                            ? 'Fechado o dia todo'.tr
                            : '${d.horas.open} – ${d.horas.close}',
                        style: const TextStyle(
                            fontSize: 12, color: AppColors.textSecondary),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Apagar'.tr,
                  icon: const Icon(Icons.delete_outline),
                  onPressed: _aGuardar
                      ? null
                      : () => _guardar(data: d.data, apagar: true),
                ),
              ],
            ),
          ),
        if (sugestoes.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text('Próximos feriados'.tr,
              style: const TextStyle(
                  fontSize: 12, color: AppColors.textSecondary)),
          const SizedBox(height: 4),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final f in sugestoes)
                ActionChip(
                  avatar: const Icon(Icons.add, size: 16),
                  label: Text('{0} · {1}'.trArgs([f.nome.tr, diaComData(f.data)])),
                  onPressed: _aGuardar
                      ? null
                      : () => _abrirFolha(data: f.data, nome: f.nome),
                ),
            ],
          ),
        ],
        const SizedBox(height: Spacing.sm),
        OutlinedButton.icon(
          key: const Key('adicionar-dia-especial'),
          onPressed: _aGuardar ? null : () => _abrirFolha(),
          icon: const Icon(Icons.add),
          label: Text('Adicionar dia especial'.tr),
        ),
      ],
    );
  }
}

class _DiaEscolhido {
  const _DiaEscolhido(this.data, this.fechado, this.abre, this.fecha, this.nome);
  final DateTime data;
  final bool fechado;
  final String? abre;
  final String? fecha;
  final String? nome;
}

class _FolhaDiaEspecial extends StatefulWidget {
  const _FolhaDiaEspecial({this.dataInicial, this.nomeInicial});
  final DateTime? dataInicial;
  final String? nomeInicial;

  @override
  State<_FolhaDiaEspecial> createState() => _FolhaDiaEspecialState();
}

class _FolhaDiaEspecialState extends State<_FolhaDiaEspecial> {
  late DateTime _data;
  late final TextEditingController _nome;
  bool _fechado = true;
  String _abre = '10:00';
  String _fecha = '16:00';
  String? _erro;

  @override
  void initState() {
    super.initState();
    final hoje = horaLisboa(DateTime.now());
    _data = widget.dataInicial ?? DateTime.utc(hoje.year, hoje.month, hoje.day);
    _nome = TextEditingController(text: widget.nomeInicial?.tr ?? '');
  }

  @override
  void dispose() {
    _nome.dispose();
    super.dispose();
  }

  Future<void> _escolherData() async {
    final hoje = horaLisboa(DateTime.now());
    final d = await showDatePicker(
      context: context,
      initialDate: DateTime(_data.year, _data.month, _data.day),
      firstDate: DateTime(hoje.year, hoje.month, hoje.day),
      lastDate: DateTime(hoje.year, hoje.month, hoje.day).add(const Duration(days: 365)),
      helpText: 'Dia especial'.tr,
    );
    if (d != null) setState(() => _data = DateTime.utc(d.year, d.month, d.day));
  }

  Future<void> _escolherHora(bool abrir) async {
    final atual = (abrir ? _abre : _fecha).split(':');
    final t = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(
          hour: int.tryParse(atual[0]) ?? 10,
          minute: int.tryParse(atual[1]) ?? 0),
      builder: (ctx, child) => MediaQuery(
        data: MediaQuery.of(ctx).copyWith(alwaysUse24HourFormat: true),
        child: child ?? const SizedBox.shrink(),
      ),
    );
    if (t == null) return;
    final s = '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
    setState(() => abrir ? _abre = s : _fecha = s);
  }

  void _confirmar() {
    final erro = erroHorarioEspecial(fechado: _fechado, abre: _abre, fecha: _fecha);
    if (erro != null) {
      setState(() => _erro = erro);
      return;
    }
    final nome = nomeDiaParaGravar(_nome.text,
        sugerido: widget.nomeInicial,
        sugeridoTraduzido: widget.nomeInicial?.tr);
    Navigator.of(context).pop(_DiaEscolhido(
      _data,
      _fechado,
      _fechado ? null : _abre,
      _fechado ? null : _fecha,
      nome,
    ));
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(
        left: Spacing.lg,
        right: Spacing.lg,
        top: Spacing.lg,
        bottom: MediaQuery.of(context).viewInsets.bottom + Spacing.lg,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Dia especial'.tr,
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
          const SizedBox(height: Spacing.md),
          OutlinedButton.icon(
            onPressed: _escolherData,
            icon: const Icon(Icons.calendar_today, size: 18),
            label: Text(diaComData(_data)),
          ),
          const SizedBox(height: Spacing.sm),
          TextField(
            controller: _nome,
            maxLength: 40,
            decoration: InputDecoration(
              labelText: 'Nome (opcional)'.tr,
              hintText: 'Ex.: Natal'.tr,
            ),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text('Fechado o dia todo'.tr),
            value: _fechado,
            activeThumbColor: AppColors.primary,
            onChanged: (v) => setState(() {
              _fechado = v;
              _erro = null;
            }),
          ),
          if (!_fechado)
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => _escolherHora(true),
                    child: Text('Abre {0}'.trArgs([_abre])),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => _escolherHora(false),
                    child: Text('Fecha {0}'.trArgs([_fecha])),
                  ),
                ),
              ],
            ),
          if (_erro != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(_erro!, style: TextStyle(color: Colors.red.shade700)),
            ),
          const SizedBox(height: Spacing.md),
          FilledButton(
            key: const Key('guardar-dia-especial'),
            style: FilledButton.styleFrom(backgroundColor: AppColors.primary),
            onPressed: _confirmar,
            child: Text('Guardar'.tr),
          ),
        ],
      ),
    );
  }
}
