// lib/widgets/home/lista_barata_entrada.dart
//
// Entrada da "Lista mais barata da Guarda" na página inicial do cliente
// (nota-90 B33, 06/12/2026). Um cartão que abre o ecrã da lista.
//
// Some sozinha: com `feature_lista_mais_barata` desligado (nasce assim), sem
// sessão ou sem rede. Sem laranja: a home já tem o seu.
import 'dart:async';

import 'package:flutter/material.dart';

import '../../config/app_colors.dart';
import '../../config/app_spacing.dart';
import '../../l10n/tr.dart';
import '../../screens/client/lista_barata/lista_barata_screen.dart';
import '../../services/lista_barata_service.dart';

class ListaBarataEntrada extends StatefulWidget {
  const ListaBarataEntrada({super.key, this.fonte, this.aoAbrir});

  /// De onde se lê o interruptor. Por omissão, o servidor.
  final ListaBarataFonte? fonte;

  /// Para testes: o que fazer ao tocar. Por omissão abre o ecrã.
  final VoidCallback? aoAbrir;

  @override
  State<ListaBarataEntrada> createState() => _ListaBarataEntradaState();
}

class _ListaBarataEntradaState extends State<ListaBarataEntrada> {
  bool _ligado = false;

  @override
  void initState() {
    super.initState();
    unawaited(_ler());
  }

  Future<void> _ler() async {
    bool ligado;
    try {
      ligado = await (widget.fonte ?? ListaBarataService.instance).ligado();
    } catch (_) {
      ligado = false;
    }
    if (mounted && ligado != _ligado) setState(() => _ligado = ligado);
  }

  void _abrir() {
    final aoAbrir = widget.aoAbrir;
    if (aoAbrir != null) {
      aoAbrir();
      return;
    }
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ListaBarataScreen(fonte: widget.fonte),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!_ligado) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(
          Spacing.lg, Spacing.sm, Spacing.lg, Spacing.sm),
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(Radii.lg),
        child: InkWell(
          key: const Key('lista_barata_entrada'),
          borderRadius: BorderRadius.circular(Radii.lg),
          onTap: _abrir,
          child: Container(
            padding: const EdgeInsets.all(Spacing.lg),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(Radii.lg),
              border: Border.all(color: AppColors.divider),
            ),
            child: Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: AppColors.primaryWash,
                    borderRadius: BorderRadius.circular(Radii.md),
                  ),
                  child: const Icon(Icons.receipt_long_outlined,
                      color: AppColors.primary),
                ),
                const SizedBox(width: Spacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Lista mais barata da Guarda'.tr,
                        style: const TextStyle(
                            fontSize: 15, fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: Spacing.xxs),
                      Text(
                        'Escreve ou fotografa a tua lista e vê em que supermercado fica mais barata.'
                            .tr,
                        style: const TextStyle(
                            fontSize: 13, color: AppColors.textSecondary),
                      ),
                    ],
                  ),
                ),
                const Icon(Icons.chevron_right,
                    color: AppColors.textSecondary),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
