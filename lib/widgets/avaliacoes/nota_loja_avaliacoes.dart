import 'package:flutter/material.dart';

import '../../config/app_colors.dart';
import '../../config/app_spacing.dart';
import '../../l10n/tr.dart';
import '../../screens/avaliacoes_loja_screen.dart';
import '../../services/interruptores_app.dart';

/// A nota de uma loja (estrela + média + quantas avaliações) que, tocada, abre
/// a página de avaliações para o cliente (nota-90 · B6).
///
/// Com o interruptor `feature_avaliacoes_cliente` desligado fica só a nota,
/// sem toque nem seta — igual ao que havia. Sem nota não desenha nada.
class NotaLojaAvaliacoes extends StatefulWidget {
  const NotaLojaAvaliacoes({
    super.key,
    required this.restaurantId,
    required this.restaurantName,
    required this.media,
    this.total = 0,
  });

  final String restaurantId;
  final String restaurantName;
  final double? media;
  final int total;

  @override
  State<NotaLojaAvaliacoes> createState() => _NotaLojaAvaliacoesState();
}

class _NotaLojaAvaliacoesState extends State<NotaLojaAvaliacoes> {
  bool _ligado = false;

  @override
  void initState() {
    super.initState();
    InterruptoresApp.instance
        .ligado(InterruptoresApp.avaliacoesCliente)
        .then((v) {
      if (mounted && v != _ligado) setState(() => _ligado = v);
    });
  }

  void _abrir() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => AvaliacoesLojaScreen(
          restaurantId: widget.restaurantId,
          restaurantName: widget.restaurantName,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final media = widget.media;
    if (media == null) return const SizedBox.shrink();
    final nota = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.star_rounded, size: 13, color: Colors.amber.shade700),
        const SizedBox(width: 3),
        Text(
          widget.total > 0
              ? '${notaComUmaCasa(media)} (${widget.total})'
              : notaComUmaCasa(media),
          style: const TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: AppColors.textPrimary,
          ),
        ),
        if (_ligado)
          const Icon(Icons.chevron_right_rounded,
              size: 16, color: AppColors.textSecondary),
      ],
    );
    if (!_ligado) return nota;
    return Semantics(
      button: true,
      label: 'Ver as avaliações de {0}'.trArgs([widget.restaurantName]),
      child: InkWell(
        key: Key('nota_loja_${widget.restaurantId}'),
        borderRadius: BorderRadius.circular(Radii.sm),
        onTap: _abrir,
        child: Padding(
          // Zona de toque maior do que o texto, sem mexer na altura da linha.
          padding: const EdgeInsets.symmetric(
              horizontal: Spacing.xs, vertical: Spacing.sm),
          child: ExcludeSemantics(child: nota),
        ),
      ),
    );
  }
}

/// Ligação "Ver avaliações da loja" para os detalhes de um pedido. Só aparece
/// com o interruptor ligado, quando o pedido tem loja e a loja é parceira (só
/// as parceiras são avaliadas: numa loja não parceira a página nunca teria
/// avaliações).
class LigacaoAvaliacoesLoja extends StatefulWidget {
  const LigacaoAvaliacoesLoja({
    super.key,
    required this.restaurantId,
    required this.restaurantName,
    required this.lojaParceira,
  });

  final String? restaurantId;
  final String? restaurantName;

  /// `order.isPartnerStore`.
  final bool lojaParceira;

  @override
  State<LigacaoAvaliacoesLoja> createState() => _LigacaoAvaliacoesLojaState();
}

class _LigacaoAvaliacoesLojaState extends State<LigacaoAvaliacoesLoja> {
  bool _ligado = false;

  @override
  void initState() {
    super.initState();
    InterruptoresApp.instance
        .ligado(InterruptoresApp.avaliacoesCliente)
        .then((v) {
      if (mounted && v != _ligado) setState(() => _ligado = v);
    });
  }

  @override
  Widget build(BuildContext context) {
    final id = (widget.restaurantId ?? '').trim();
    if (!_ligado || !widget.lojaParceira || id.isEmpty) {
      return const SizedBox.shrink();
    }
    return Align(
      alignment: Alignment.centerRight,
      child: TextButton.icon(
        key: const Key('ligacao_avaliacoes_loja'),
        style: TextButton.styleFrom(
          foregroundColor: AppColors.primary,
          minimumSize: const Size(48, 48),
        ),
        onPressed: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => AvaliacoesLojaScreen(
              restaurantId: id,
              restaurantName: (widget.restaurantName ?? '').trim(),
            ),
          ),
        ),
        icon: const Icon(Icons.star_outline_rounded, size: 18),
        label: Text('Ver avaliações da loja'.tr),
      ),
    );
  }
}
