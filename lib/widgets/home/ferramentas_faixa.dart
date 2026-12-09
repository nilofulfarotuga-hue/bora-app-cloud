// lib/widgets/home/ferramentas_faixa.dart
//
// Cartão "Ferramentas" da página inicial do cliente (missão ferramentas-bora-2026-12-08): Professora
// Bora, Tradutor Bora e Em Dia. Abre o ecrã Ferramentas. Some sozinho quando as três estão desligadas
// no painel. Sem laranja: a página inicial já tem o seu elemento laranja.
import 'dart:async';

import 'package:flutter/material.dart';

import '../../config/app_colors.dart';
import '../../config/app_spacing.dart';
import '../../l10n/tr.dart';
import '../../screens/ferramentas_screen.dart';
import '../../services/ferramentas_service.dart';

class FerramentasFaixa extends StatefulWidget {
  const FerramentasFaixa({super.key, this.servico});

  final FerramentasService? servico;

  @override
  State<FerramentasFaixa> createState() => _FerramentasFaixaState();
}

class _FerramentasFaixaState extends State<FerramentasFaixa> {
  bool _mostrar = false;

  @override
  void initState() {
    super.initState();
    unawaited(_carregar());
  }

  Future<void> _carregar() async {
    final e = await (widget.servico ?? FerramentasService()).estado();
    if (mounted && e.algumaLigada) setState(() => _mostrar = true);
  }

  @override
  Widget build(BuildContext context) {
    if (!_mostrar) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(Spacing.lg, 0, Spacing.lg, Spacing.lg),
      child: Material(
        color: AppColors.primaryWash,
        borderRadius: BorderRadius.circular(Radii.lg),
        child: InkWell(
          key: const ValueKey('ferramentas-faixa'),
          borderRadius: BorderRadius.circular(Radii.lg),
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => FerramentasScreen(servico: widget.servico)),
          ),
          child: Padding(
            padding: const EdgeInsets.all(Spacing.md),
            child: Row(
              children: [
                const _Icones(),
                const SizedBox(width: Spacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Ferramentas'.tr,
                          style: const TextStyle(
                              fontSize: 15, fontWeight: FontWeight.w700, color: AppColors.textPrimary)),
                      const SizedBox(height: 2),
                      Text(
                        'Professora de línguas, tradutor de voz e Em Dia. Grátis com a tua conta.'.tr,
                        style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                      ),
                    ],
                  ),
                ),
                const Icon(Icons.chevron_right, color: AppColors.textSecondary),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Icones extends StatelessWidget {
  const _Icones();

  @override
  Widget build(BuildContext context) {
    Widget bola(IconData i, Color c) => Container(
          width: 30,
          height: 30,
          decoration: BoxDecoration(color: c, shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 2)),
          child: Icon(i, size: 16, color: Colors.white),
        );
    return SizedBox(
      width: 58,
      height: 40,
      child: Stack(
        children: [
          Positioned(left: 0, top: 5, child: bola(Icons.record_voice_over_rounded, AppColors.primary)),
          Positioned(left: 14, top: 5, child: bola(Icons.translate_rounded, const Color(0xFF0F766E))),
          Positioned(left: 28, top: 5, child: bola(Icons.event_available_rounded, const Color(0xFF1E40AF))),
        ],
      ),
    );
  }
}
