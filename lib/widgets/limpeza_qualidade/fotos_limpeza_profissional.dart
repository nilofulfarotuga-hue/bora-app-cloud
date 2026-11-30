import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../config/app_colors.dart';
import '../../config/app_spacing.dart';
import '../../models/cleaning_qualidade_models.dart';
import '../../services/limpeza_qualidade_service.dart';
import '../../utils/safe_image_picker.dart';

/// App da PROFISSIONAL — fotos ANTES (ao chegar) e DEPOIS (ao acabar) da limpeza.
/// Missão limpeza-extras-2026-11-30. Só aparece quando o servidor já tem as fotos
/// ([QualidadeDefs.disponivel]); com «fotos obrigatórias» ligado no painel, diz o que falta
/// para conseguir concluir (o servidor também o recusa).
class FotosLimpezaProfissional extends StatefulWidget {
  const FotosLimpezaProfissional({
    super.key,
    required this.bookingId,
    required this.podeAntes,
    required this.podeDepois,
    this.api,
    this.escolherFoto,
  });

  final String bookingId;

  /// A caminho / em curso: pode tirar fotos «antes».
  final bool podeAntes;

  /// Em curso: pode tirar fotos «depois».
  final bool podeDepois;

  final LimpezaQualidadeApi? api;

  /// Para os testes: devolve os bytes e a extensão da foto (por omissão abre a câmara).
  final Future<({Uint8List bytes, String ext})?> Function()? escolherFoto;

  @override
  State<FotosLimpezaProfissional> createState() => _FotosLimpezaProfissionalState();
}

class _FotosLimpezaProfissionalState extends State<FotosLimpezaProfissional> {
  late final LimpezaQualidadeApi _api = widget.api ?? LimpezaQualidadeService();
  QualidadeDefs _defs = QualidadeDefs.desligado;
  List<CleaningPhoto> _fotos = const [];
  String? _aEnviar; // 'antes' | 'depois'

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  Future<void> _carregar() async {
    final defs = await _api.definicoes();
    final fotos = defs.disponivel ? await _api.fotos(widget.bookingId) : const <CleaningPhoto>[];
    if (!mounted) return;
    setState(() {
      _defs = defs;
      _fotos = fotos;
    });
  }

  int _conta(String kind) => _fotos.where((f) => f.kind == kind && f.bookingId == widget.bookingId).length;

  Future<({Uint8List bytes, String ext})?> _camara() async {
    final f = await SafeImagePicker.pickImage(
        source: ImageSource.camera, maxWidth: 1600, maxHeight: 1600, imageQuality: 75);
    if (f == null) return null;
    final ext = f.name.contains('.') ? f.name.split('.').last : 'jpg';
    return (bytes: await f.readAsBytes(), ext: ext);
  }

  Future<void> _tirar(String kind) async {
    if (_aEnviar != null) return;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _aEnviar = kind);
    try {
      final foto = await (widget.escolherFoto ?? _camara)();
      if (foto == null) return;
      await _api.enviarFoto(widget.bookingId, kind, foto.bytes, extensao: foto.ext);
      final fotos = await _api.fotos(widget.bookingId);
      if (mounted) setState(() => _fotos = fotos);
      messenger.showSnackBar(const SnackBar(content: Text('Foto guardada ✅')));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(mensagemQualidade(e))));
    } finally {
      if (mounted) setState(() => _aEnviar = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_defs.disponivel || (!widget.podeAntes && !widget.podeDepois)) return const SizedBox.shrink();
    final antes = _conta('antes'), depois = _conta('depois');
    final falta = _defs.fotosEmFalta(antes: antes, depois: depois);
    final max = _defs.fotosMaxPorTipo;
    return Container(
      key: const Key('limpeza_fotos_profissional'),
      margin: const EdgeInsets.only(bottom: Spacing.sm),
      padding: const EdgeInsets.all(Spacing.md),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.divider),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(children: [
            const Icon(Icons.photo_camera_outlined, size: 18, color: AppColors.primary),
            const SizedBox(width: Spacing.xs),
            Expanded(
              child: Text(_defs.fotosObrigatorias ? 'Fotos antes e depois (obrigatórias)' : 'Fotos antes e depois',
                  style: const TextStyle(fontWeight: FontWeight.w600)),
            ),
          ]),
          const SizedBox(height: Spacing.xs),
          Text('Antes: $antes · Depois: $depois',
              key: const Key('limpeza_fotos_contagem'),
              style: const TextStyle(color: AppColors.textSecondary, fontSize: 12)),
          if (falta.antes > 0 || falta.depois > 0)
            Padding(
              padding: const EdgeInsets.only(top: Spacing.xs),
              child: Text(
                'Para concluir faltam: '
                '${falta.antes > 0 ? '${falta.antes} antes' : ''}'
                '${falta.antes > 0 && falta.depois > 0 ? ' e ' : ''}'
                '${falta.depois > 0 ? '${falta.depois} depois' : ''}.',
                key: const Key('limpeza_fotos_em_falta'),
                style: const TextStyle(color: AppColors.error, fontSize: 12, fontWeight: FontWeight.w600),
              ),
            ),
          const SizedBox(height: Spacing.sm),
          Row(children: [
            if (widget.podeAntes)
              Expanded(
                child: OutlinedButton.icon(
                  key: const Key('limpeza_foto_antes'),
                  onPressed: _aEnviar != null || antes >= max ? null : () => _tirar('antes'),
                  icon: _aEnviar == 'antes'
                      ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.add_a_photo_outlined, size: 18),
                  label: const Text('Foto antes'),
                ),
              ),
            if (widget.podeAntes && widget.podeDepois) const SizedBox(width: Spacing.sm),
            if (widget.podeDepois)
              Expanded(
                child: OutlinedButton.icon(
                  key: const Key('limpeza_foto_depois'),
                  onPressed: _aEnviar != null || depois >= max ? null : () => _tirar('depois'),
                  icon: _aEnviar == 'depois'
                      ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.add_a_photo, size: 18),
                  label: const Text('Foto depois'),
                ),
              ),
          ]),
        ],
      ),
    );
  }
}
