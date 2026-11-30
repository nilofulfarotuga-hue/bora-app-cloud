import 'package:flutter/material.dart';

import '../../config/app_colors.dart';
import '../../config/app_spacing.dart';
import '../../l10n/tr.dart';
import '../../models/cleaning_qualidade_models.dart';
import '../../services/limpeza_qualidade_service.dart';
import '../../utils/hora_lisboa.dart';

/// App do CLIENTE — no recibo da limpeza acabada: as fotos ANTES e DEPOIS tiradas pela
/// profissional e a garantia «Não ficou bem? Voltamos em 48 h sem custo».
/// Missão limpeza-extras-2026-11-30. Sem as RPCs no servidor (ou desligado no painel) não aparece.
class FotosEGarantiaCliente extends StatefulWidget {
  const FotosEGarantiaCliente({super.key, required this.bookingId, this.api, this.mostrarImagens = true});

  final String bookingId;
  final LimpezaQualidadeApi? api;

  /// Os testes não carregam imagens da rede.
  final bool mostrarImagens;

  @override
  State<FotosEGarantiaCliente> createState() => _FotosEGarantiaClienteState();
}

class _FotosEGarantiaClienteState extends State<FotosEGarantiaCliente> {
  late final LimpezaQualidadeApi _api = widget.api ?? LimpezaQualidadeService();
  List<CleaningPhoto> _fotos = const [];
  final Map<String, String> _urls = {};
  GarantiaEstado _garantia = GarantiaEstado.nada;
  bool _aPedir = false;

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  Future<void> _carregar() async {
    final defs = await _api.definicoes();
    if (!defs.disponivel) return;
    final fotos = await _api.fotos(widget.bookingId);
    final g = await _api.garantia(widget.bookingId);
    if (!mounted) return;
    setState(() {
      _fotos = fotos.where((f) => f.kind != 'garantia').toList();
      _garantia = g;
    });
    if (!widget.mostrarImagens) return;
    for (final f in _fotos) {
      final u = await _api.urlFoto(f.path);
      if (!mounted) return;
      if (u != null) setState(() => _urls[f.path] = u);
    }
  }

  Future<void> _pedirGarantia() async {
    final r = await showModalBottomSheet<({String motivo, DateTime quando})>(
      context: context,
      isScrollControlled: true,
      builder: (_) => const PedidoGarantia(),
    );
    if (r == null || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _aPedir = true);
    try {
      await _api.pedirGarantia(widget.bookingId, r.motivo, r.quando);
      messenger.showSnackBar(SnackBar(content: Text('Garantia pedida. Voltamos sem custo.'.tr)));
      final g = await _api.garantia(widget.bookingId);
      if (mounted) setState(() => _garantia = g);
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(mensagemQualidade(e).tr)));
    } finally {
      if (mounted) setState(() => _aPedir = false);
    }
  }

  Widget _grelha(String titulo, String kind) {
    final lista = _fotos.where((f) => f.kind == kind).toList();
    if (lista.isEmpty) return const SizedBox.shrink();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(titulo, style: const TextStyle(fontWeight: FontWeight.w600)),
      const SizedBox(height: Spacing.xs),
      SizedBox(
        height: 84,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          itemCount: lista.length,
          separatorBuilder: (_, __) => const SizedBox(width: Spacing.xs),
          itemBuilder: (_, i) {
            final u = _urls[lista[i].path];
            return ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: Container(
                width: 84,
                color: AppColors.surface2,
                child: u == null
                    ? const Icon(Icons.image_outlined, color: AppColors.textSubtle)
                    : GestureDetector(
                        onTap: () => showDialog<void>(
                            context: context,
                            builder: (_) => Dialog(child: InteractiveViewer(child: Image.network(u)))),
                        child: Image.network(u, fit: BoxFit.cover),
                      ),
              ),
            );
          },
        ),
      ),
      const SizedBox(height: Spacing.sm),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final temFotos = _fotos.isNotEmpty;
    final g = _garantia;
    if (!temFotos && !g.ligada) return const SizedBox.shrink();
    return Column(
      key: const Key('limpeza_fotos_garantia_cliente'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (temFotos) ...[
          _grelha('Antes'.tr, 'antes'),
          _grelha('Depois'.tr, 'depois'),
        ],
        if (g.frase != null)
          Padding(
            padding: const EdgeInsets.only(bottom: Spacing.sm),
            child: Text(g.frase!.tr,
                key: const Key('limpeza_garantia_estado'),
                style: const TextStyle(color: AppColors.primary, fontWeight: FontWeight.w600)),
          )
        else if (g.podePedir) ...[
          OutlinedButton.icon(
            key: const Key('limpeza_garantia_botao'),
            onPressed: _aPedir ? null : _pedirGarantia,
            icon: const Icon(Icons.verified_outlined),
            label: Text('Não ficou bem? Voltamos em 48 h sem custo'.tr),
          ),
          if (g.ate != null)
            Padding(
              padding: const EdgeInsets.only(top: Spacing.xs),
              child: Text('Podes pedir até {0}.'.trArgs([dataHoraLisboa(g.ate!.toIso8601String())]),
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: AppColors.textSubtle, fontSize: 12)),
            ),
        ],
        const SizedBox(height: Spacing.lg),
      ],
    );
  }
}

/// Folha do pedido de garantia: o que ficou mal e quando pode voltar.
class PedidoGarantia extends StatefulWidget {
  const PedidoGarantia({super.key});

  @override
  State<PedidoGarantia> createState() => _PedidoGarantiaState();
}

class _PedidoGarantiaState extends State<PedidoGarantia> {
  final _motivo = TextEditingController();
  DateTime? _quando;

  @override
  void dispose() {
    _motivo.dispose();
    super.dispose();
  }

  Future<void> _escolherHora() async {
    final hoje = DateTime.now();
    final d = await showDatePicker(
      context: context,
      initialDate: hoje.add(const Duration(days: 1)),
      firstDate: hoje,
      lastDate: hoje.add(const Duration(days: 7)),
    );
    if (d == null || !mounted) return;
    final t = await showTimePicker(context: context, initialTime: const TimeOfDay(hour: 10, minute: 0));
    if (t == null || !mounted) return;
    setState(() => _quando = DateTime(d.year, d.month, d.day, t.hour, t.minute));
  }

  @override
  Widget build(BuildContext context) {
    final ok = _motivo.text.trim().length >= 5 && _quando != null;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
            Spacing.lg, Spacing.lg, Spacing.lg, Spacing.lg + MediaQuery.of(context).viewInsets.bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Não ficou bem?'.tr, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
            const SizedBox(height: Spacing.xs),
            Text('Voltamos sem custo para corrigir. Diz-nos o que ficou mal.'.tr,
                style: const TextStyle(color: AppColors.textSecondary)),
            const SizedBox(height: Spacing.md),
            TextField(
              key: const Key('limpeza_garantia_motivo'),
              controller: _motivo,
              maxLines: 3,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(hintText: 'Ex.: a casa de banho ficou com manchas'.tr),
            ),
            const SizedBox(height: Spacing.sm),
            OutlinedButton.icon(
              key: const Key('limpeza_garantia_quando'),
              onPressed: _escolherHora,
              icon: const Icon(Icons.event),
              label: Text(_quando == null
                  ? 'Escolher dia e hora'.tr
                  : _paredeCurta(_quando!)),
            ),
            const SizedBox(height: Spacing.md),
            FilledButton(
              key: const Key('limpeza_garantia_pedir'),
              style: FilledButton.styleFrom(backgroundColor: AppColors.primary, minimumSize: const Size.fromHeight(48)),
              onPressed: ok
                  ? () => Navigator.pop(context, (motivo: _motivo.text.trim(), quando: instanteDeLisboa(_quando!)))
                  : null,
              child: Text('Pedir a garantia'.tr),
            ),
          ],
        ),
      ),
    );
  }
}

/// "02/12 10:00" de uma hora escolhida no relógio de Lisboa (sem fuso).
String _paredeCurta(DateTime p) {
  String dd(int n) => n.toString().padLeft(2, '0');
  return '${dd(p.day)}/${dd(p.month)} ${dd(p.hour)}:${dd(p.minute)}';
}
