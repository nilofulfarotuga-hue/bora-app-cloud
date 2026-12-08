import 'package:flutter/material.dart';

import '../../config/bora_tema.dart';
import '../../l10n/tr.dart';

/// topo-estafeta-uber (08/12/2026) — um atalho da grelha 2x2 do topo do
/// estafeta: ícone, nome e uma linha a dizer para que serve ("se está confuso
/// para mim, imagina para o estafeta" — Danilo). Os quatro botões
/// (`BotaoMapaProcuraEstafeta`, `BotaoCaminhoCasa`, `BotaoPedidosAEspera`,
/// `BotaoAgendaEstafeta`) desenham-se todos com isto; cada um mantém o seu
/// interruptor, a sua Key e a sua navegação.
class AtalhoEstafetaTile extends StatelessWidget {
  const AtalhoEstafetaTile({
    super.key,
    required this.icone,
    required this.titulo,
    required this.descricao,
    required this.aoTocar,
    this.largura,
  });

  final IconData icone;
  final String titulo;
  final String descricao;
  final VoidCallback aoTocar;

  /// Largura do ladrilho na grelha (metade do cartão). null = largura toda.
  final double? largura;

  @override
  Widget build(BuildContext context) {
    final t = context.tema;
    final ladrilho = Padding(
      padding: const EdgeInsets.all(4),
      child: Material(
        color: t.marca.withValues(alpha: t.escuro ? 0.16 : 0.07),
        borderRadius: BorderRadius.circular(14),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: aoTocar,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 82),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(10, 10, 10, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  // O nome nunca se corta: até duas linhas ao lado do ícone.
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(icone, color: t.marcaTexto, size: 20),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          titulo,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: 14,
                              height: 1.2,
                              fontWeight: FontWeight.w700,
                              color: t.texto),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    descricao,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: 12, height: 1.25, color: t.textoSecundario),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    final l = largura;
    return l == null ? ladrilho : SizedBox(width: l, child: ladrilho);
  }
}

/// A caixa "Como funciona" no topo de "Pedidos livres perto" e "Melhores
/// horas": duas ou três frases, sem jargão, para o estafeta perceber o ecrã
/// sem perguntar a ninguém.
class ComoFuncionaEstafeta extends StatelessWidget {
  const ComoFuncionaEstafeta({super.key, required this.texto});

  final String texto;

  @override
  Widget build(BuildContext context) {
    final t = context.tema;
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
      decoration: BoxDecoration(
        color: t.marca.withValues(alpha: t.escuro ? 0.16 : 0.07),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Icon(Icons.lightbulb_outline, color: t.marcaTexto, size: 20),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Como funciona'.tr,
                    style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: t.texto)),
                const SizedBox(height: 2),
                Text(texto,
                    style:
                        TextStyle(fontSize: 15, height: 1.35, color: t.texto)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
