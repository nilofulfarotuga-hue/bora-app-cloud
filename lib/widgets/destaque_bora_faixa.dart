// Destaque Bora (nota-90 B18, 06/12/2026): a faixa de lojas patrocinadas que o
// cliente vê no topo de uma categoria, na página inicial ou no topo da pesquisa.
//
// - Some sozinha (SizedBox.shrink) com `feature_destaque_bora` desligado (o
//   estado de fábrica), sem destaques a correr ou sem resposta do servidor.
// - Cada cartão leva SEMPRE a etiqueta "Patrocinado" e a foto real da loja
//   (o servidor só aceita fotos que a loja já tem; o admin aprova).
// - Conta uma vista por destaque quando a faixa aparece e um clique ao tocar
//   (o servidor guarda no máximo um de cada por cliente e por dia).
// - Sem laranja: o laranja de cada ecrã fica para o que já lá está.
import 'dart:async';

import 'package:flutter/material.dart';

import '../config/app_colors.dart';
import '../config/app_spacing.dart';
import '../l10n/tr.dart';
import '../models/destaque_bora.dart';
import '../services/destaque_bora_service.dart';
import '../services/interruptores_app.dart';
import '../utils/home_destino.dart';

class DestaqueBoraFaixa extends StatefulWidget {
  const DestaqueBoraFaixa({
    super.key,
    required this.lugar,
    this.categoria,
    this.fonte,
    this.aoAbrir,
    this.ligadoParaTeste,
  });

  final DestaqueLugar lugar;

  /// Só para [DestaqueLugar.categoria]: 'restaurantes', 'supermercados'…
  final String? categoria;

  /// De onde se lê. Por omissão, o servidor.
  final DestaquesAtivosFonte? fonte;

  /// Para testes: o que fazer ao tocar. Por omissão abre a loja.
  final void Function(DestaqueAtivo destaque)? aoAbrir;

  /// Para testes: força o interruptor sem ir ao servidor.
  final bool? ligadoParaTeste;

  @override
  State<DestaqueBoraFaixa> createState() => _DestaqueBoraFaixaState();
}

class _DestaqueBoraFaixaState extends State<DestaqueBoraFaixa> {
  List<DestaqueAtivo> _itens = const [];
  final Set<String> _vistos = <String>{};

  DestaquesAtivosFonte get _fonte => widget.fonte ?? DestaqueBoraService.instance;

  @override
  void initState() {
    super.initState();
    unawaited(_carregar());
  }

  Future<void> _carregar() async {
    final ligado = widget.ligadoParaTeste ??
        await InterruptoresApp.instance.ligado(InterruptoresApp.destaqueBora);
    if (!ligado || !mounted) return;
    final itens = await _fonte.ativos(widget.lugar, categoria: widget.categoria);
    if (!mounted) return;
    setState(() => _itens = itens);
    for (final d in itens) {
      if (_vistos.add(d.id)) unawaited(_fonte.registar(d.id, 'vista'));
    }
  }

  void _tocar(DestaqueAtivo d) {
    unawaited(_fonte.registar(d.id, 'clique'));
    final teste = widget.aoAbrir;
    if (teste != null) return teste(d);
    unawaited(abrirLojaPorId(context, d.restaurantId));
  }

  @override
  Widget build(BuildContext context) {
    if (_itens.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: Spacing.sm, bottom: Spacing.sm),
      child: SizedBox(
        height: 150,
        child: ListView.separated(
          key: const Key('destaque_bora_faixa'),
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: Spacing.lg),
          itemCount: _itens.length,
          separatorBuilder: (_, __) => const SizedBox(width: Spacing.md),
          itemBuilder: (context, i) => _CartaoDestaque(
            destaque: _itens[i],
            largura: _itens.length == 1
                ? MediaQuery.of(context).size.width - Spacing.lg * 2
                : 260,
            aoTocar: () => _tocar(_itens[i]),
          ),
        ),
      ),
    );
  }
}

class _CartaoDestaque extends StatelessWidget {
  const _CartaoDestaque({
    required this.destaque,
    required this.largura,
    required this.aoTocar,
  });

  final DestaqueAtivo destaque;
  final double largura;
  final VoidCallback aoTocar;

  @override
  Widget build(BuildContext context) {
    final titulo = destaque.titulo;
    return Semantics(
      button: true,
      label: '${'Patrocinado'.tr}: ${destaque.nome}',
      child: InkWell(
        onTap: aoTocar,
        borderRadius: BorderRadius.circular(Radii.md),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(Radii.md),
          child: SizedBox(
            width: largura,
            child: Stack(
              fit: StackFit.expand,
              children: [
                // Foto real da loja, como está (sem filtros nem recortes de IA).
                Image.network(
                  destaque.fotoUrl,
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => Container(color: AppColors.surface2),
                ),
                // Só um véu no fundo para o nome se ler.
                const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Colors.transparent, Color(0xB3000000)],
                      stops: [0.45, 1],
                    ),
                  ),
                ),
                const Positioned(top: 8, left: 8, child: EtiquetaPatrocinado()),
                Positioned(
                  left: 12,
                  right: 12,
                  bottom: 10,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        destaque.nome,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w700,
                          fontSize: 16,
                        ),
                      ),
                      if (titulo != null && titulo.isNotEmpty)
                        Text(
                          titulo,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: Colors.white, fontSize: 13),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A etiqueta "Patrocinado" (sempre visível em todo o destaque).
class EtiquetaPatrocinado extends StatelessWidget {
  const EtiquetaPatrocinado({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const Key('etiqueta_patrocinado'),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.92),
        borderRadius: BorderRadius.circular(Radii.pill),
      ),
      child: Text(
        'Patrocinado'.tr,
        style: const TextStyle(
          color: AppColors.textPrimary,
          fontSize: 11,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
