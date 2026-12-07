import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:latlong2/latlong.dart';

import '../config/app_colors.dart';
import '../config/app_spacing.dart';
import '../l10n/tr.dart';
import '../models/order_model.dart';
import '../services/location_service.dart';
import '../services/navigation_service.dart';
import '../services/porta_certa_service.dart';
import '../utils/safe_image_picker.dart';
import 'private_bucket_image.dart';

/// nota-90 B29 (06/12/2026) — Porta certa, no cartão do pedido do estafeta.
///
/// - Se um estafeta já guardou a porta desta morada, mostra a foto da entrada,
///   a nota e o botão "Ir para o pino" (abre a navegação no ponto exato).
/// - Durante a entrega ("a caminho"), o estafeta pode guardar a porta: o pino é
///   o sítio onde está agora; a foto da entrada e a nota são opcionais.
///
/// Só aparece com o interruptor `feature_porta_certa` ligado (o servidor
/// responde "ligado:false" e não se desenha nada). O cliente nunca vê isto.
class PortaCertaEstafeta extends StatefulWidget {
  const PortaCertaEstafeta({
    super.key,
    required this.order,
    this.servico,
    this.obterPosicao,
    this.tirarFoto,
    this.fotoBuilder,
    this.abrirPino,
  });

  final OrderModel order;

  /// Só para testes: serviço sem servidor.
  final PortaCertaService? servico;

  /// Só para testes: posição atual sem GPS.
  final Future<LatLng?> Function()? obterPosicao;

  /// Só para testes: foto sem câmara.
  final Future<Uint8List?> Function()? tirarFoto;

  /// Só para testes: desenho da foto sem assinar o link no balde.
  final Widget Function(String url)? fotoBuilder;

  /// Só para testes: em vez de abrir a navegação.
  final void Function(LatLng pino)? abrirPino;

  /// Estados em que o cartão aparece (pedido do estafeta em curso).
  static bool mostraNoEstado(OrderStatus s) =>
      s == OrderStatus.driverAccepted ||
      s == OrderStatus.pickedUp ||
      s == OrderStatus.onTheWay;

  /// Só se guarda a porta já na entrega (à porta do cliente).
  static bool podeGuardarNoEstado(OrderStatus s) => s == OrderStatus.onTheWay;

  @override
  State<PortaCertaEstafeta> createState() => _PortaCertaEstafetaState();
}

class _PortaCertaEstafetaState extends State<PortaCertaEstafeta> {
  LeituraPortaCerta _leitura = LeituraPortaCerta.desligado;
  bool _aGuardar = false;

  PortaCertaService get _servico =>
      widget.servico ?? PortaCertaService.instance;

  @override
  void initState() {
    super.initState();
    _ler();
  }

  @override
  void didUpdateWidget(covariant PortaCertaEstafeta old) {
    super.didUpdateWidget(old);
    if (old.order.id != widget.order.id) {
      // Outro pedido no mesmo sítio da árvore: a porta do anterior não pode
      // ficar à vista enquanto a nova leitura não chega.
      _leitura = LeituraPortaCerta.desligado;
      _ler();
    } else if (old.order.status != widget.order.status) {
      _ler();
    }
  }

  /// Conta as leituras: só a mais recente pode mudar o cartão (uma resposta
  /// antiga que chegue depois é ignorada).
  int _leituraAtual = 0;

  Future<void> _ler() async {
    final n = ++_leituraAtual;
    if (!PortaCertaEstafeta.mostraNoEstado(widget.order.status)) return;
    final id = widget.order.id;
    final l = await _servico.ler(id);
    if (!mounted || n != _leituraAtual || id != widget.order.id) return;
    setState(() => _leitura = l);
  }

  Future<Uint8List?> _tirarFotoReal() async {
    try {
      final f = await SafeImagePicker.pickImage(
        source: ImageSource.camera,
        preferredCameraDevice: CameraDevice.rear,
        imageQuality: 70,
        maxWidth: 1600,
      );
      return f == null ? null : await f.readAsBytes();
    } catch (e) {
      debugPrint('[porta-certa] câmara: $e');
      return null;
    }
  }

  Future<void> _guardar() async {
    final pedido = await showModalBottomSheet<_PedidoGuardar>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => _FolhaGuardarPorta(
        jaHaPorta: _leitura.porta != null,
        tirarFoto: widget.tirarFoto ?? _tirarFotoReal,
      ),
    );
    if (pedido == null || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _aGuardar = true);
    try {
      final pos = await (widget.obterPosicao ?? LocationService.getCurrentLocation)();
      final erro = pos == null
          ? 'sem_posicao'
          : await _servico.guardar(
              orderId: widget.order.id,
              lat: pos.latitude,
              lng: pos.longitude,
              foto: pedido.foto,
              nota: pedido.nota,
            );
      messenger.showSnackBar(SnackBar(
        key: const Key('porta_certa_resultado'),
        content: Text(erro == null
            ? 'Porta guardada. A próxima entrega nesta morada já a mostra.'.tr
            : PortaCertaService.mensagemDoErro(erro)),
      ));
      if (erro == null) await _ler();
    } finally {
      if (mounted) setState(() => _aGuardar = false);
    }
  }

  void _irParaPino(PortaCerta p) {
    final pino = LatLng(p.lat, p.lng);
    if (widget.abrirPino != null) return widget.abrirPino!(pino);
    NavigationService.openNavigationOptions(context, pino);
  }

  @override
  Widget build(BuildContext context) {
    if (!_leitura.ligado ||
        !PortaCertaEstafeta.mostraNoEstado(widget.order.status)) {
      return const SizedBox.shrink();
    }
    final porta = _leitura.porta;
    final podeGuardar =
        PortaCertaEstafeta.podeGuardarNoEstado(widget.order.status);
    if (porta == null && !podeGuardar) return const SizedBox.shrink();

    final foto = porta?.fotoUrl;
    return Container(
      key: const Key('porta_certa_cartao'),
      width: double.infinity,
      margin: const EdgeInsets.only(top: Spacing.md),
      padding: const EdgeInsets.all(Spacing.md),
      decoration: BoxDecoration(
        color: AppColors.primary.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(Radii.md),
        border: Border.all(color: AppColors.primary.withValues(alpha: 0.25)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.door_front_door_outlined,
                  color: AppColors.primary, size: 22),
              const SizedBox(width: Spacing.sm),
              Expanded(
                child: Text(
                  'Porta certa'.tr,
                  style: const TextStyle(
                      fontSize: 16, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
          const SizedBox(height: Spacing.xs),
          Text(
            porta == null
                ? 'Ainda ninguém guardou a porta desta morada. À porta, guarda o pino e uma foto da entrada para a próxima entrega.'
                    .tr
                : porta.destePedido
                    ? 'Guardaste a porta desta morada.'.tr
                    : 'Um estafeta já entregou aqui e guardou a porta.'.tr,
            style: const TextStyle(fontSize: 14, color: AppColors.textSecondary),
          ),
          if (foto != null) ...[
            const SizedBox(height: Spacing.sm),
            ClipRRect(
              key: const Key('porta_certa_foto'),
              borderRadius: BorderRadius.circular(Radii.sm),
              child: widget.fotoBuilder != null
                  ? widget.fotoBuilder!(foto)
                  : PrivateBucketImage(
                      urlOrPath: foto,
                      height: 180,
                      width: double.infinity,
                      tituloAmpliada: 'Entrada da morada'.tr,
                    ),
            ),
          ],
          if (porta?.nota != null) ...[
            const SizedBox(height: Spacing.sm),
            Text(
              '“${porta!.nota}”',
              key: const Key('porta_certa_nota'),
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
            ),
          ],
          const SizedBox(height: Spacing.sm),
          Wrap(
            spacing: Spacing.sm,
            runSpacing: Spacing.xs,
            children: [
              if (porta != null)
                OutlinedButton.icon(
                  key: const Key('porta_certa_ir_pino'),
                  onPressed: () => _irParaPino(porta),
                  icon: const Icon(Icons.place_outlined),
                  label: Text('Ir para o pino'.tr),
                ),
              if (podeGuardar)
                TextButton.icon(
                  key: const Key('porta_certa_guardar'),
                  onPressed: _aGuardar ? null : _guardar,
                  icon: _aGuardar
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.push_pin_outlined),
                  label: Text(porta == null
                      ? 'Guardar a porta'.tr
                      : 'Atualizar a porta'.tr),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _PedidoGuardar {
  const _PedidoGuardar({this.foto, this.nota});
  final Uint8List? foto;
  final String? nota;
}

/// Folha "Guardar a porta": foto da entrada (opcional) e nota (opcional). O
/// pino é o sítio onde o estafeta está quando carrega em "Guardar".
class _FolhaGuardarPorta extends StatefulWidget {
  const _FolhaGuardarPorta({required this.jaHaPorta, required this.tirarFoto});

  final bool jaHaPorta;
  final Future<Uint8List?> Function() tirarFoto;

  @override
  State<_FolhaGuardarPorta> createState() => _FolhaGuardarPortaState();
}

class _FolhaGuardarPortaState extends State<_FolhaGuardarPorta> {
  final _nota = TextEditingController();
  Uint8List? _foto;

  @override
  void dispose() {
    _nota.dispose();
    super.dispose();
  }

  Future<void> _tirar() async {
    final f = await widget.tirarFoto();
    if (f != null && mounted) setState(() => _foto = f);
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
          Text(
            widget.jaHaPorta ? 'Atualizar a porta'.tr : 'Guardar a porta'.tr,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: Spacing.xs),
          Text(
            'O pino fica no sítio onde estás agora. Só os estafetas veem isto, na próxima entrega nesta morada.'
                .tr,
            style: const TextStyle(fontSize: 14, color: AppColors.textSecondary),
          ),
          const SizedBox(height: Spacing.md),
          OutlinedButton.icon(
            key: const Key('porta_certa_tirar_foto'),
            onPressed: _tirar,
            icon: Icon(_foto == null
                ? Icons.photo_camera_outlined
                : Icons.check_circle_outline),
            label: Text(_foto == null
                ? 'Tirar foto da entrada (opcional)'.tr
                : 'Foto pronta · tirar outra'.tr),
          ),
          const SizedBox(height: Spacing.sm),
          TextField(
            key: const Key('porta_certa_nota_campo'),
            controller: _nota,
            maxLength: PortaCertaService.notaMax,
            decoration: InputDecoration(
              labelText: 'Nota (opcional)'.tr,
              hintText: 'Ex.: portão verde, tocar no 2.º Esq.'.tr,
            ),
          ),
          const SizedBox(height: Spacing.sm),
          FilledButton(
            key: const Key('porta_certa_confirmar'),
            onPressed: () => Navigator.of(context).pop(
                _PedidoGuardar(foto: _foto, nota: _nota.text)),
            child: Text('Guardar aqui'.tr),
          ),
        ],
      ),
    );
  }
}
