import 'package:flutter/material.dart';

import '../../config/bora_tema.dart';
import '../../l10n/tr.dart';
import 'skeleton_lista.dart';

/// Estados de uma lista do cliente (04/10/2026): enquanto carrega e quando
/// falha não se mostra "vazio" — mostra-se o que está a acontecer, com
/// "Tentar outra vez" (padrão Glovo/Uber Eats).
class ListaACarregar extends StatelessWidget {
  const ListaACarregar({super.key});

  /// 29/10/2026 (adendo 4 · item 9): esqueleto a pulsar em vez de um círculo
  /// no meio do ecrã. Todas as listas que já usavam este widget ganham-no.
  @override
  Widget build(BuildContext context) => const SkeletonLista();
}

class ListaComErro extends StatelessWidget {
  const ListaComErro({super.key, required this.onRetry, this.message});

  final VoidCallback onRetry;

  /// Texto simples em PT-PT. Por omissão, a frase genérica.
  final String? message;

  @override
  Widget build(BuildContext context) {
    final t = context.tema;
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.wifi_off_rounded,
                size: 56,
                color: t.textoSecundario.withValues(alpha: 0.5)),
            const SizedBox(height: 12),
            Text(
              message ?? 'Não foi possível carregar. Verifica a ligação.'.tr,
              textAlign: TextAlign.center,
              style:
                  TextStyle(fontSize: 14, color: t.textoSecundario),
            ),
            const SizedBox(height: 16),
            OutlinedButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh),
              label: Text('Tentar outra vez'.tr),
            ),
          ],
        ),
      ),
    );
  }
}
