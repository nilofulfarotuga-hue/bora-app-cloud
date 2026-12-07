// Uma coleção da secção "Descobrir" (nota-90 B9, 05/12/2026): as lojas pela
// ordem que o servidor deu. Só a ordem: nunca mostra quantos pedidos cada
// loja teve nem nada de clientes. Sem laranja (não há ação principal aqui).
import 'package:flutter/material.dart';

import '../../../config/bora_tema.dart';
import '../../../config/app_spacing.dart';
import '../../../l10n/tr.dart';
import '../../../models/descobrir.dart';
import '../../../models/restaurant_model.dart';
import '../../../utils/home_destino.dart';
import '../../../widgets/bora/bora_screen_app_bar.dart';
import '../../../widgets/bora/foto_rede.dart';
import 'descobrir_textos.dart';

class ColecaoLojasScreen extends StatelessWidget {
  const ColecaoLojasScreen({
    super.key,
    required this.colecao,
    required this.lojas,
    this.aoAbrirLoja,
  });

  final ColecaoLojas colecao;

  /// As lojas, já pela ordem da coleção.
  final List<RestaurantModel> lojas;

  /// Para testes: o que fazer ao tocar numa loja. Por omissão abre a loja
  /// pelo caminho de sempre (`abrirLoja`).
  final void Function(RestaurantModel loja)? aoAbrirLoja;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.tema.fundo,
      appBar: BoraScreenAppBar(title: tituloDaColecao(colecao)),
      body: ListView.separated(
        padding: const EdgeInsets.fromLTRB(
            Spacing.lg, Spacing.lg, Spacing.lg, Spacing.xxxl),
        itemCount: lojas.length + 1,
        separatorBuilder: (_, __) => const SizedBox(height: Spacing.sm),
        itemBuilder: (context, i) {
          if (i == 0) {
            return Padding(
              padding: const EdgeInsets.only(bottom: Spacing.xs),
              child: Text(
                legendaDaColecao(colecao),
                style: TextStyle(
                    fontSize: 14, color: context.tema.textoSecundario),
              ),
            );
          }
          final loja = lojas[i - 1];
          return CartaoLojaDescobrir(
            key: Key('colecao_loja_${loja.id}'),
            loja: loja,
            onTap: () => aoAbrirLoja != null
                ? aoAbrirLoja!(loja)
                : abrirLoja(context, loja),
          );
        },
      ),
    );
  }
}

/// Cartão de loja das coleções: foto, nome, o que vende e a nota. Não depende
/// de nenhum Provider.
class CartaoLojaDescobrir extends StatelessWidget {
  const CartaoLojaDescobrir(
      {super.key, required this.loja, required this.onTap});

  final RestaurantModel loja;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final nota = loja.avgRating;
    final aberta = loja.isOpenNow();
    final detalhe = [
      if (loja.cuisineType.trim().isNotEmpty) loja.cuisineType.trim(),
      if (!aberta) 'Fechada agora'.tr,
    ].join(' · ');
    // A sombra fica por fora do cartão branco (por dentro escurecia-o).
    return DecoratedBox(
      decoration: BoxDecoration(
        color: context.tema.superficie,
        borderRadius: BorderRadius.circular(context.tema.raioLg),
        boxShadow: context.tema.sombraCartao,
      ),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: BorderRadius.circular(context.tema.raioLg),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(Spacing.md),
            child: Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(context.tema.raioMd),
                  child: SizedBox(
                    width: 56,
                    height: 56,
                    child: loja.photoUrl.trim().isEmpty
                        ? _Inicial(nome: loja.name)
                        : FotoRede(
                            loja.photoUrl,
                            largura: 56,
                            altura: 56,
                            erro: _Inicial(nome: loja.name),
                          ),
                  ),
                ),
                const SizedBox(width: Spacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        loja.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: context.tema.texto,
                        ),
                      ),
                      if (detalhe.isNotEmpty) ...[
                        const SizedBox(height: Spacing.xxs),
                        Text(
                          detalhe,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: 13, color: context.tema.textoSecundario),
                        ),
                      ],
                    ],
                  ),
                ),
                if (nota != null) ...[
                  const SizedBox(width: Spacing.sm),
                  Icon(Icons.star_rounded,
                      size: 18, color: context.tema.marcaTexto),
                  const SizedBox(width: Spacing.xxs),
                  Text(
                    nota.toStringAsFixed(1).replaceAll('.', ','),
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: context.tema.texto,
                    ),
                  ),
                ],
                const SizedBox(width: Spacing.xs),
                Icon(Icons.chevron_right, color: context.tema.textoSuave),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Inicial extends StatelessWidget {
  const _Inicial({required this.nome});
  final String nome;

  @override
  Widget build(BuildContext context) {
    final letra = nome.trim().isEmpty ? '?' : nome.trim()[0].toUpperCase();
    return ColoredBox(
      color: context.tema.marcaLavada,
      child: Center(
        child: Text(
          letra,
          style: TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.w800,
            color: context.tema.marcaTexto,
          ),
        ),
      ),
    );
  }
}
