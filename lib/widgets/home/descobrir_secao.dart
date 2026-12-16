// lib/widgets/home/descobrir_secao.dart
//
// Secção "Descobrir" da página inicial do cliente (nota-90 B9, 05/12/2026):
// uma fila de coleções de lojas que mudam sozinhas ("A bombar hoje", "Bem
// avaliados"…) e uma fila de listas prontas de mercado ("Pequeno-almoço"…).
// Um toque numa coleção abre as lojas; um toque numa lista abre a lista.
//
// Some sozinha: com `feature_descobrir` desligado, sem sessão, sem rede, ou
// quando não há nada para mostrar (uma coleção só aparece com 3 lojas).
// Nunca mostra contagens de pedidos. Sem laranja: a home já tem o seu.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/app_colors.dart';
import '../../config/app_spacing.dart';
import '../../config/bora_tema.dart';
import '../../l10n/tr.dart';
import '../../models/descobrir.dart';
import '../../models/restaurant_model.dart';
import '../../screens/client/descobrir/colecao_lojas_screen.dart';
import '../../screens/client/descobrir/descobrir_textos.dart';
import '../../screens/client/descobrir/lista_pronta_screen.dart';
import '../../services/descobrir_service.dart';
import '../../stores/descobrir_store.dart';
import '../../stores/restaurant_store.dart';

class DescobrirSecao extends StatefulWidget {
  const DescobrirSecao({
    super.key,
    this.fonte,
    this.lojas,
    this.aoAbrirColecao,
    this.aoAbrirLista,
  });

  /// De onde se lê. Por omissão, o servidor.
  final DescobrirFonte? fonte;

  /// As lojas que o cliente vê. Por omissão, as do `RestaurantStore`.
  final List<RestaurantModel>? lojas;

  /// Para testes: o que fazer ao tocar numa coleção / numa lista. Por
  /// omissão abre o ecrã respetivo.
  final void Function(ColecaoComLojas colecao)? aoAbrirColecao;
  final void Function(ListaPronta lista)? aoAbrirLista;

  @override
  State<DescobrirSecao> createState() => _DescobrirSecaoState();
}

class _DescobrirSecaoState extends State<DescobrirSecao> {
  late final DescobrirStore _store = DescobrirStore(fonte: widget.fonte);

  @override
  void initState() {
    super.initState();
    _store.addListener(_mudou);
    unawaited(_store.carregar());
    if (widget.lojas == null) {
      // As coleções precisam da lista de lojas para terem nome e foto.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final lojas = context.read<RestaurantStore>();
        if (!lojas.restaurantsLoadedOnce) {
          unawaited(lojas.loadRestaurantsFromSupabase());
        }
      });
    }
  }

  void _mudou() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _store.removeListener(_mudou);
    _store.dispose();
    super.dispose();
  }

  void _abrirColecao(ColecaoComLojas c) {
    final teste = widget.aoAbrirColecao;
    if (teste != null) return teste(c);
    Navigator.of(context).push<void>(MaterialPageRoute(
      builder: (_) => ColecaoLojasScreen(colecao: c.colecao, lojas: c.lojas),
    ));
  }

  void _abrirLista(ListaPronta l) {
    final teste = widget.aoAbrirLista;
    if (teste != null) return teste(l);
    Navigator.of(context).push<void>(MaterialPageRoute(
      builder: (_) => ListaProntaScreen(lista: l, fonte: widget.fonte),
    ));
  }

  @override
  Widget build(BuildContext context) {
    if (_store.vazio) return const SizedBox.shrink();
    final lojas = widget.lojas ?? context.watch<RestaurantStore>().restaurants;
    final colecoes = colecoesParaMostrar(_store.colecoes, lojas);
    final listas = _store.listas;
    if (colecoes.isEmpty && listas.isEmpty) return const SizedBox.shrink();

    // A altura acompanha o tamanho de letra do telemóvel (acessibilidade)
    // para nunca cortar texto: título + 2 linhas de legenda + margens.
    final altura = MediaQuery.textScalerOf(context).scale(58) + 2 * Spacing.md;

    return Padding(
      key: const Key('descobrir_secao'),
      padding: const EdgeInsets.only(bottom: Spacing.xl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Descobrir'.tr,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
          ),
          if (colecoes.isNotEmpty) ...[
            const SizedBox(height: Spacing.sm),
            SizedBox(
              height: altura,
              child: ListView.separated(
                key: const Key('descobrir_colecoes'),
                scrollDirection: Axis.horizontal,
                itemCount: colecoes.length,
                separatorBuilder: (_, __) => const SizedBox(width: Spacing.sm),
                itemBuilder: (context, i) {
                  final c = colecoes[i];
                  return _Ladrilho(
                    key: Key('descobrir_colecao_${c.colecao.colecao.chave}'),
                    icone: iconeDaColecao(c.colecao.colecao),
                    titulo: tituloDaColecao(c.colecao),
                    // Os nomes das primeiras lojas; nunca quantos pedidos.
                    legenda: c.lojas.take(3).map((l) => l.name).join(', '),
                    onTap: () => _abrirColecao(c),
                  );
                },
              ),
            ),
          ],
          if (listas.isNotEmpty) ...[
            const SizedBox(height: Spacing.md),
            Text(
              'Listas prontas de mercado'.tr,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                // 16/12/2026 (titulos-escuro): direto sobre o fundo da página.
                color: context.tema.ehCaraNova
                    ? context.tema.textoSecundario
                    : AppColors.textSecondary,
              ),
            ),
            const SizedBox(height: Spacing.sm),
            SizedBox(
              height: altura,
              child: ListView.separated(
                key: const Key('descobrir_listas'),
                scrollDirection: Axis.horizontal,
                itemCount: listas.length,
                separatorBuilder: (_, __) => const SizedBox(width: Spacing.sm),
                itemBuilder: (context, i) {
                  final l = listas[i];
                  return _Ladrilho(
                    key: Key('descobrir_lista_${l.slug}'),
                    icone: iconeDaLista(l.icone),
                    titulo: l.titulo.tr,
                    legenda: l.itens.length == 1
                        ? '1 produto · enche o carrinho num toque'.tr
                        : '{0} produtos · enche o carrinho num toque'
                            .trArgs([l.itens.length]),
                    onTap: () => _abrirLista(l),
                  );
                },
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Cartão compacto: desenho verde à esquerda, título e duas linhas de legenda.
class _Ladrilho extends StatelessWidget {
  const _Ladrilho({
    super.key,
    required this.icone,
    required this.titulo,
    required this.legenda,
    required this.onTap,
  });

  final IconData icone;
  final String titulo;
  final String legenda;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 260,
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(Radii.lg),
        child: InkWell(
          borderRadius: BorderRadius.circular(Radii.lg),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.all(Spacing.md),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(Radii.lg),
              border: Border.all(color: AppColors.divider),
            ),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: const BoxDecoration(
                    color: AppColors.primaryWash,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(icone, color: AppColors.primary, size: 22),
                ),
                const SizedBox(width: Spacing.md),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        titulo,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: Spacing.xxs),
                      Text(
                        legenda,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12,
                          height: 1.25,
                          color: AppColors.textSecondary,
                        ),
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
