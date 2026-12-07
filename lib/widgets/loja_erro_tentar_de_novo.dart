import 'package:flutter/material.dart';

import '../l10n/tr.dart';

/// Estado de erro de uma loja que não conseguiu abrir (loja_secoes falhou
/// depois das repetições). Em vez de descarregar a loja inteira como plano B,
/// mostra isto com o botão "Tentar de novo".
class LojaErroTentarDeNovo extends StatelessWidget {
  const LojaErroTentarDeNovo({super.key, required this.aoTentar});

  final VoidCallback aoTentar;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.cloud_off_rounded, size: 64),
            const SizedBox(height: 16),
            Text(
              'Não foi possível abrir a loja.'.tr,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            Text(
              'Verifica a ligação e tenta de novo.'.tr,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            ElevatedButton(
              onPressed: aoTentar,
              child: Text('Tentar de novo'.tr),
            ),
          ],
        ),
      ),
    );
  }
}
